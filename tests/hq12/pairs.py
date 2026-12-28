"""Clean serialized release pairs. Run from the project root."""
from pathlib import Path
import sys
import fcntl
import json
import statistics
import re
import subprocess
import threading
import time

sys.path.insert(0,str(Path.cwd()/'tests/hq12'))
from control import HQ, old
from summary import write_table
from hq11.queries.profile_a import once
import release_probe

identity=old.load_file(HQ/'tools/probe.py').identity
out=HQ/'pairs'
large=('heavy','mixed')
small=('ordinary','h500')


def edges(folder):
    # Only the small scenes lack a native clock marker in release_probe.
    # This fixture is identical in A and B. No hooks in gameplay or inside either window.
    path=folder/'siege_timing.gd'
    text=path.read_text()
    start='\tvar begin := Time.get_ticks_usec()'
    end='\tvar seconds := (last-begin)*.000001'
    text=once(text,start,'\tif label == "approach":\n\t\t_pair_edge("start")\n'+start)
    text=once(text,end,end+'\n\tif label == "approach":\n\t\t_pair_edge("end")')
    path.write_text(text+'''
func _pair_edge(value: String) -> void:
	var file := FileAccess.open(args[args.find("--pair-edge")+1], FileAccess.WRITE)
	file.store_string(value)
	file.close()
''')


def build(v):
    folder=out/v/'bench'
    release_probe.ROOT=HQ/v/'source'
    release_probe.build(folder,edges)
    name='libaster.template_release.dylib'
    def uuids(filename):
        output=subprocess.check_output(['dwarfdump','--uuid',filename],text=True)
        return sorted(re.findall(r'UUID: (\S+) \(([^)]+)\)',output))
    lib=uuids(folder/'Measure.app/Contents/Frameworks'/name)
    assert len(lib)==2 and lib==uuids(HQ/v/'source/native/bin'/name)
    for path in ('scripts/bug.gd','scripts/red_canyon.gd','native/aster.gdextension'):
        assert (HQ/v/'source'/path).read_bytes()==(folder/'probe'/path).read_bytes()
    with (folder/'identity.json').open('x') as file:
        json.dump(identity(folder/'Measure.app'),file,indent=2)
    (out/v/'results').mkdir()


def load(v,tag,case,seed,seconds):
    import summary
    original=summary.HQ
    summary.HQ=out
    try:
        row=summary.read(v,tag,case,seed,seconds)
    finally:
        summary.HQ=original
    if case in small:
        meta=json.loads((out/v/'results'/f'{tag}-{case}.json').read_text())
        delta=1000*meta['external_seconds']-row['ticks']*row['ms']
        assert abs(delta)<100,delta
        row.update(external=meta['external_seconds'],clock_error_ms=delta,external_step_error=abs(delta)/row['ticks'])
    return row


def measure(v,tag,case,seed,seconds):
    folder=out/v/'bench'
    app=folder/'Measure.app'
    release_probe.OUT=out/v/'results'
    release_probe.ROOT=HQ/v/'source'
    base=release_probe.OUT/f'{tag}-{case}'
    ident=identity(app)
    assert ident==json.loads((folder/'identity.json').read_text())
    subprocess.run(['codesign','--verify','--deep','--strict',app],check=True)
    if base.with_suffix('.log').exists():
        return load(v,tag,case,seed,seconds)
    info=dict(case=case,identity=ident,mode='ref' if v=='A' else 'hq12',pack=v,
              seed=seed if case in large else 723,seconds=seconds)
    with base.with_suffix('.source.json').open('x') as file:
        json.dump(info,file,indent=2)
    args=[]
    print(time.asctime(),tag,case,flush=True)
    if case in small:
        path=base.with_suffix('.edge')
        assert not path.exists()
        stop=threading.Event()
        data={}
        args=['--pair-edge',str(path)]
        watcher=threading.Thread(target=release_probe.clock_edges,args=(path,stop,data),daemon=True)
        watcher.start()
    try:
        assert release_probe.run(folder,case,tag,field_seconds=seconds,field_seed=seed,extra_args=args)==0
    finally:
        if case in small:
            stop.set()
            watcher.join()
    if case in small:
        path=base.with_suffix('.json')
        meta=json.loads(path.read_text())
        meta.update(external_seconds=(data['end']-data['start'])/1e9)
        path.write_text(json.dumps(meta))
    return load(v,tag,case,seed,seconds)


def pairs(label,cases,orders,seed=71,seconds=16,variant='B'):
    assert label.isalnum() and all(case in large+small for case in cases)
    if variant == 'D':
        label = 'd'+label
        orders = [order.replace('B','D') for order in orders]
    rows={c:dict(rows=[],gains=[]) for c in cases}
    for i,order in enumerate(orders):
        for case in (cases if i%2==0 else cases[::-1]):
            results={}
            for v in order:
                row=measure(v,label+str(i+1)+v,case,seed,seconds)
                rows[case]['rows'].append(row)
                results[v]=row
            gain=results['A']['ms']-results[variant]['ms']
            r=rows[case]
            r['gains'].append(gain)
            r['median']=statistics.median(r['gains'])
            r['range']=[min(r['gains']),max(r['gains'])]
            print(case,order,gain,r['median'],flush=True)
            (out/(label+'.json')).write_text(json.dumps(rows,indent=2))
            write_table(rows,out/(label+'.md'))


if __name__=='__main__':
    actions=sys.argv[1:]
    variant='D' if '--bridge' in actions else 'B'
    if variant=='D':
        actions.remove('--bridge')
    area='sand' if variant=='B' else 'bridge'
    assert json.loads((HQ/area/'results/repeat.decision.json').read_text())['eligible']
    with (HQ/'tmp/measurement.lock').open('a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX)
        for action in actions:
            if action=='build':
                for v in ('AB' if variant=='B' else 'D'):
                    build(v)
            elif action=='large':
                pairs('p',large,['AB','BA','AB'],variant=variant)
            elif action=='small':
                pairs('q',small,['AB','BA'],variant=variant)
            elif action=='extended':
                pairs('e',large,['BA','AB'],83,40,variant=variant)
            elif action.startswith('extra'):
                pairs(action,(action[5:],),['BA','AB'],variant=variant)
            else:
                raise ValueError(action)
