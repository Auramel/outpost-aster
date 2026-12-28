"""Measure thread CPU and wall phases in a dedicated release with the accepted simulation."""
import fcntl
import json
from pathlib import Path
import shutil
import statistics
import subprocess
import sys
import os

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[2]
sys.path.insert(0,str(PROJECT / "tests"))
from hq12.control import HQ, old
from hq11.queries.profile_a import once
from hq10_report import read_run
import release_probe
import hashlib

BASE = HQ / "phases"
APP = BASE / "bench/Measure.app"
OUT = BASE / "results"


def instrument(project):
    if project.resolve() != BASE / 'bench/probe':
        raise ValueError(project)
    f = project / 'horde_field.gd'
    text = once(f.read_text(), '\t_clock_edge("start")', '\t_h12_start()\n\t_clock_edge("start")')
    text = once(text, '\t\tvar tick := Engine.get_physics_frames()\n\t\tvar ms := (now - last) * .001',
                '\t\t_h12_after_draw()\n\t\tvar tick := Engine.get_physics_frames()\n\t\tvar ms := (now - last) * .001')
    text = once(text, '\t_native_result.frames = rows','\t_native_result.frames = rows\n\t_h12_stop()')
    f.write_text(text+(HERE/'bounds.gd.inc').read_text())


def build():
    source = BASE / 'source'
    old.copy(HQ/'A/source', source)
    # Use the project's unmodified toolchain and pin. Build in a private directory.
    cache = source / '.tools/tmp/hq8'
    cache.mkdir(parents=True)
    for name in ('godot-cpp','venv','cpp.tar.gz','.sconsign.dblite'):
        old.copy(PROJECT/'.tools/tmp/hq8'/name, cache/name)
    f = source/'native/src/ground_spacing.cpp'
    code = '#include <time.h>\n#include <pthread.h>\n' + f.read_text()
    code = once(code, 'static void _bind_methods() {', 'static void _bind_methods() {\n\t\tClassDB::bind_method(D_METHOD("hq12_clock"), &AsterGroundSpacing::hq12_clock);')
    code = once(code, '\tDictionary counters() const {', (HERE/'clock.inc').read_text() + '\n\tDictionary counters() const {')
    f.write_text(code)
    with (BASE/'compile.log').open('x') as log:
        subprocess.run(['bash','native/build_macos.sh'], cwd=source, stdout=log, stderr=subprocess.STDOUT,check=True)
    release_probe.ROOT = source
    release_probe.build(APP.parent, instrument)
    (BASE/'identity.json').write_text(json.dumps(identity(), indent=2))


def identity():
    files = [p for p in APP.rglob('*') if p.is_file() and (p.suffix in ('.pck','.dylib') or p.parent.name=='MacOS')]
    if len(files)!=3:
        raise ValueError(files)
    result = {}
    for p in files:
        with p.open('rb') as f:
            result[p.name]=hashlib.file_digest(f,'sha256').hexdigest()
    return result


def analyze(log):
    ref = read_run(log, 'phases')
    record = json.loads(log.with_name(log.stem+'-field.json.phases').read_text())
    marks = record['stamps']
    ticks = ref['ticks']
    assert len(record['frames'])==ref['frames']
    names = ['window_start','physics_nodes','after_physics','idle_nodes','after_idle','draw','between_frames']
    parts = {k:[0,0,0] for k in names}
    counts = [0]*7
    assert marks[0][0]==0 and marks[-1][0]==6 and all(item[4]==1 for item in marks)
    for a,b in zip(marks,marks[1:]):
        assert b[0] in [[1,3],[2],[1,3],[4],[5],[6],[1,3]][a[0]],(a,b)
        counts[b[0]]+=1
        for i in range(3):
            duration=b[i+1]-a[i+1]
            assert duration>=0
            parts[names[a[0]]][i]+=duration
    assert counts[1:3]==[ticks]*2 and counts[3:]==[ref['frames']]*4
    parts['cycle']=[marks[-1][i]-marks[0][i] for i in (1,2,3)]
    assert parts['cycle']==[sum(v[i] for k,v in parts.items() if k!='cycle') for i in range(3)]
    assert abs(parts['cycle'][0]/1e9-ref['wall'])<.03
    ms={key:[round(v/1e6/ticks,6) for v in values] for key,values in parts.items()}
    stamps={}
    for frame,label,stamp in record['gpu']:
        _,edge,serial=label.split('_')
        stamps.setdefault(serial,{})[edge]=stamp
    gpu=[(v['end']-v['start'])/1e6 for v in stamps.values() if 0<v.get('start',0)<v.get('end',0)]
    metrics={'elapsed':ref['wall'],'steps':ticks,'draws':ref['frames'],'external_ms':ref['clock_error_ms'],
             'wall_main_process':ms,'rd':record['rd'],'gpu_marker_pairs':len(gpu),
             'gpu_marker_med_ms':statistics.median(gpu) if gpu else None}
    for i,k in enumerate(['viewport_cpu_ms','viewport_gpu_ms','perf_physics_s','perf_process_s']):
        v=[row[i] for row in record['frames'] if row[i]>0]
        metrics[k]=statistics.median(v) if v else None
    (log.with_suffix('.stats.json')).write_text(json.dumps(metrics,indent=2))
    print(log.stem,metrics,flush=True)


def main(args):
    OUT.mkdir(parents=True,exist_ok=True)
    release_probe.OUT = OUT
    with (HQ/'tmp/measurement.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if '--build' in args:
            build()
        for case in [arg for arg in args if arg in ('heavy','mixed')]:
            log = OUT/f'phase-{case}.log'
            if '--report' not in args:
                manifest=json.loads((BASE/'identity.json').read_text())
                assert identity()==manifest
                subprocess.run(['codesign','--verify','--deep','--strict',APP],check=True)
                meta=dict(case=case, identity=manifest, pack='hq12-phase',mode='phases',seed=71,seconds=16)
                with log.with_suffix('.source.json').open('x') as f:
                    json.dump(meta,f)
                assert release_probe.run(APP.parent,case,'phase')==0
            analyze(log)


if __name__=='__main__':
    main(sys.argv[1:])
