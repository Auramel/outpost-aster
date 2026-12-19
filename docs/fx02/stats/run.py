#!/usr/bin/env python3
"""Replay the FX-02 Linux Release headless CPU comparison.

Use Python 3.11+, the Godot 4.7.2 Linux x86_64 Release template and standalone
A.pck and B.pck exports. Each launch patches a temporary PCK copy. Elapsed
times cover whole headless simulation steps. Process CPU is a separate clock
sampled at the window boundaries, and peak RSS includes loading.
"""
import argparse
import csv
import gzip
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import statistics as stats
import subprocess
import sys
import tempfile
import threading
import time

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
TESTS = HERE.parents[2] / "tests"
sys.path.insert(0, str(TESTS))
SCHEDULE = "A1 B1 B2 A2 A3 B3 N_A N_B".split()

def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

def splice(src,left,right,replacement=""):
    assert src.count(left)==1 and src.count(right)==1, (left,right)
    return src[:src.index(left)]+replacement+src[src.index(right):]

def probe(natural, sync_spawns=False):
    src = (TESTS/"render_probe.gd").read_text()
    counters = src[src.index("func _mount_totals()"):src.index("func _state()")]
    if natural:
        # Keep standard timing, weather and all gameplay systems. Use normal
        # game spawn, without teleporting the camera to the front wall.
        src = (TESTS/"siege_probe.gd").read_text().split("\twhile true:\n\t\tawait physics_frame")[0]
        src = splice(src,'\tif "horde" in assault:', '\tif isolated:')
        src = splice(src,'\tgame.player.global_position = Vector3(-14.59697', '\tfor wall: AsterStructure')
        src += '''\tvar fixture := {"mounts":mounts,"t5":game.dreadnoughts.size(),
        "drones":game.ammo_fleet.drones.size(),"engineers":game.engineering.robots.size(),
        "cap":[assault.ground_cap(),assault.flyer_cap()]}
    await _bench_window(fixture,duration,0)
    game.queue_free()
    for _i in 6:
        await process_frame
        OS.delay_msec(20)
    quit()

'''.replace("    ","\t") + counters
    else:
        # Give queued audio voices time to finish after the measurement,
        # as in tests/smoke.gd. A fixed step alone never waits for the mixer.
        src = splice(src, '\t\t\tgame.queue_free()', '\tquit()\n\nfunc _measure()',
                     '\t\t\tgame.queue_free()\n\t\t\tfor _i in 8:\n'
                     '\t\t\t\tawait process_frame\n\t\t\t\tOS.delay_msec(25)\n')
        # Use the stock placement, gear, logistics, HP, seed, camera and weather.
        # Omit the GUI-only await for focus; --target-viewport is omitted below.
        src = splice(src,'\tif "--swarm" in args and not root.has_focus():',
                     '\tif "--no-capture" not in arguments:\n\t\tawait _capture("aster-preparation")')
        src = splice(src,'\tif "--front-matrix" in args:', 'func _first_use()',
                     '\tawait _bench_window(fixture,roundi(seconds),roundi(warmup * 60))\n\n')
    script = (src + "\n" + (HERE / "tick.gd.inc").read_text().replace("    ", "\t")).encode()
    if natural and sync_spawns:
        from sync_spawns import sync_probe
        return sync_probe(script)
    return script

def flags(natural, seconds):
    from profile_r5 import cases

    if natural:
        return ["--automated","--swarm","--seed","723","--seconds",str(seconds)]
    return ["--automated",*[v for v in cases["fixed"] if v!="--target-viewport"],
            "--placement","--stress-count","125","--swarm","--seed","723"]

def execute(folder,exe,args,log):
    cmd=[str(exe),"--headless","--disable-vsync","--fixed-fps","60","--resolution","3440x1440","--",*args]
    env=dict(os.environ, HOME=str(folder), TMPDIR=str(folder), XDG_DATA_HOME=str(folder/"data"),
             XDG_CACHE_HOME=str(folder/"cache"), XDG_CONFIG_HOME=str(folder/"conf"))
    marks=[]
    begin=time.monotonic()
    with log.open("x") as dest, subprocess.Popen(cmd,cwd=folder,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,
                                                text=True,errors="replace") as p:
        guard=threading.Timer(1000, p.kill)
        guard.start()
        try:
            for line in p.stdout:
                if line.startswith("ASTER WINDOW "):
                    cpu=time.clock_gettime_ns((~p.pid<<3)|2) # Linux MAKE_PROCESS_CPUCLOCK(pid, CPUCLOCK_SCHED)
                    wall=time.monotonic_ns()
                    hwm=next(int(s.split()[1]) for s in Path(f"/proc/{p.pid}/status").read_text().splitlines() if s.startswith("VmHWM:"))
                    marks.append((line.strip(),cpu,wall,hwm))
                dest.write(line)
                if line.startswith(("SCRIPT ERROR", "FAIL ", "ASTER WINDOW", "ASTER RELEASE")):
                    dest.flush()
                    print(log.stem,line.strip(),flush=True)
                if line.startswith(("SCRIPT ERROR", "FAIL ")):
                    p.terminate()
            p.wait()
        finally:
            guard.cancel()
    lines=log.read_text().splitlines()
    assert p.returncode==0 and any(x.startswith("ASTER RELEASE ") for x in lines), (log,p.returncode)
    problems=[x for x in lines if x.startswith(("SCRIPT ERROR","FAIL ","ERROR:"))]
    assert not [e for e in problems if 'Parameter "material" is null' not in e], (log,problems[:5])
    assert [m[0] for m in marks]==["ASTER WINDOW START","ASTER WINDOW END"], (log,marks)
    result,=[json.loads(s[13:]) for s in lines if s.startswith("ASTER RESULT ")]
    result.update(process_cpu_ms=(marks[1][1]-marks[0][1])/1e6,
                  observer_wall_ms=(marks[1][2]-marks[0][2])/1e6,
                  rss_peak_mib=marks[-1][-1]/1024,total_s=time.monotonic()-begin,
                  dummy_diagnostics=len(problems))
    return result

def validate(r, natural, seconds):
    from swarm_perf import expected_units

    assert r['headless'] and r['hz']==60 and r['scale']==1 and r['quality']==2 and r['seed']==723 and not r['lost']
    assert len(r['step_us'])==r['steps']==60*(seconds if natural else 16)
    assert abs(r["end"]["time"]-r["start"]["time"]-r['steps']/60)<.01
    assert sum(r['shots'])==sum(r['per_mount'].values())
    assert abs(r['observer_wall_ms']-sum(r['step_us'])/1000)<max(50,.01*r['observer_wall_ms'])
    f=r['fixture']
    if natural:
        assert f["mounts"]==[6,0,1,0] and f["t5"]==0 and r['start']['time']==0 and sum(r['start']['units'])==0
        assert r['warmup_steps']==0 and len(r['per_mount'])==7
    else:
        assert f["mounts"]==[10,4,4,4] and f["t5"]==2 and f['drones']==8 and f['engineers']==5
        assert f['units']==expected_units(125) and f['ground']==125 and f['air']==40
        assert len(r['per_mount'])==24 and min(r['per_mount'].values())>0 and r['warmup_steps']==6

def run(tag, root, packs, seconds, template, sync_spawns):
    from swarm_perf import release_pack

    natural=tag.startswith("N_")
    variant=tag[-1] if natural else tag[0]
    pack=packs/(variant+".pck")
    script = probe(natural, sync_spawns)
    (root/("natural.gd" if natural else "fixed.gd")).write_bytes(script)
    with tempfile.TemporaryDirectory(prefix="launch-", dir=root) as tmp:
        folder=Path(tmp)
        exe=folder/"LinuxBench"
        shutil.copy2(template, exe)
        clone=exe.with_suffix(".pck")
        shutil.copyfile(pack,clone)
        release_pack(clone,script)
        print(tag, "launch", flush=True)
        r=execute(folder,exe,flags(natural,seconds),root/(tag+".log"))
    r.update(id=tag, variant=variant, scenario="natural" if natural else "fixed",
             sha256=digest(pack),probe=hashlib.sha256(script).hexdigest())
    (root/(tag+".json")).write_text(json.dumps(r,ensure_ascii=False)+"\n")
    validate(r,natural,seconds)
    print(tag,row(r),flush=True)

def row(r):
    ms=sorted(t/1000 for t in r['step_us'])
    n=len(ms)
    return dict(id=r['id'],scenario=r['scenario'],variant=r['variant'],steps=n,wall_mean_ms=stats.mean(ms),
                wall_median_ms=stats.median(ms),wall_p95_ms=ms[math.ceil(n*.95)-1],wall_p99_ms=ms[math.ceil(n*.99)-1],
                wall_max_ms=ms[-1],over50=sum(t>50 for t in ms),over100=sum(t>100 for t in ms),
                process_cpu_mean_ms=r['process_cpu_ms']/n,rss_peak_mib=r['rss_peak_mib'],
                T1=r['shots'][0],T2=r['shots'][1],T3=r['shots'][2],T4=r['shots'][3],T5=r['shots'][4],
                kills=r['end']['kills'],peak=r['peak'],dummy_diagnostics=r['dummy_diagnostics'])

def report(root):
    records=[json.loads((root/(tag+".json")).read_text()) for tag in SCHEDULE if (root/(tag+".json")).exists()]
    if not records: return
    rows=[row(r) for r in records]
    mounts=[dict(id=r['id'],mount=m,tier=r['actors'][m],spent=count) for r in records for m,count in r['per_mount'].items()]
    samples=[dict(id=r['id'],second=i,**state) for r in records for i,state in enumerate([r['start'],*r['samples']])]
    for f,items in [('runs',rows),('mounts',mounts),('samples',samples)]:
        with (root/(f+'.csv')).open('w') as stream:
            writer=csv.DictWriter(stream,fieldnames=list(items[0]),lineterminator='\n')
            writer.writeheader()
            writer.writerows(items)
    with gzip.open(root/'ticks.csv.gz','wt') as stream:
        stream.write("id,tick,wall_us\n")
        for r in records:
            for i,us in enumerate(r['step_us'],1): stream.write(f"{r['id']},{i},{us}\n")
    summaries={}
    for scenario in ['fixed','natural']:
        matching=[r for r in records if r['scenario']==scenario]
        if not matching: continue
        summary={"kind_order":matching[0]['kind_order'],"fixture":matching[0]['fixture'],"groups":{}}
        for v in ['A','B']:
            group=[r for r in matching if r['variant']==v]
            if not group: continue
            summary['groups'][v]=g=dict(runs=len(group),sha256=group[0]['sha256'],probe=group[0]['probe'])
            assert all(item['sha256']==g['sha256'] and item['probe']==g['probe'] for item in group)
            sample_rows=[row(r) for r in group]
            g['medians']={k:stats.median(s[k] for s in sample_rows) for k in sample_rows[0] if isinstance(sample_rows[0][k],(int,float))}
            g['ranges']={k:[min(s[k] for s in sample_rows),max(s[k] for s in sample_rows)] for k in ['wall_mean_ms','wall_median_ms','process_cpu_mean_ms']}
            g['start']=group[0]['start']
            g['end']=group[0]['end']
            g['peak_mix']=group[0]['peak_mix']
            g['storm_transitions']=group[0]['storm_transitions']
            g['first_shot_tick']=group[0]['first_shot_tick']
        if len(summary['groups'])==2:
            a,b=(summary['groups'][v]['medians'] for v in ['A','B'])
            summary['delta_B_minus_A']={k:b[k]-a[k] for k in a}
        summary['equal_across_runs']={k:all(r[k]==matching[0][k] for r in matching) for k in ['probe','fixture','start','end','samples','per_mount','shots','storm_transitions','peak_mix']}
        summaries[scenario]=summary
        print(scenario,"endpoints",summary["equal_across_runs"],"delta",summary.get("delta_B_minus_A"))
    (root/'summary.json').write_text(json.dumps(summaries,indent=2,ensure_ascii=False)+"\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tags", nargs="*", help="Run in order, default " + " ".join(SCHEDULE))
    parser.add_argument("--exe", type=Path, help="Executable Linux x86_64 Release template")
    parser.add_argument("--packs", type=Path, help="Directory holding A.pck and B.pck")
    parser.add_argument("--root", type=Path, help="Working and output directory, defaults to a fresh temporary directory")
    parser.add_argument("--seconds", type=int, default=200, help="Natural siege duration in simulated seconds, default 200")
    parser.add_argument("--sync-spawns", action="store_true",
                        help="Diagnostic N_A and N_B only. Assign animation phases, sight delay and turn direction by spawn order.")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--prepare-only", action="store_true", help="Write both probes without launching Godot")
    mode.add_argument("--report-only", action="store_true", help="Regenerate tables from raw run JSON files in --root")
    opts = parser.parse_args()
    if not __debug__:
        parser.error("Run without -O to keep fixture and timing checks enabled")
    if opts.report_only:
        if not opts.root or not any((opts.root / f"{tag}.json").is_file() for tag in SCHEDULE):
            parser.error("--report-only needs --root with raw run JSON files")
        report(opts.root.resolve())
        return

    if not (TESTS / "render_probe.gd").is_file():
        parser.error("Keep run.py and tick.gd.inc together in docs/fx02/stats in the game repository")
    if opts.seconds < 1:
        parser.error("--seconds must be positive")
    tags = opts.tags or (["N_A", "N_B"] if opts.sync_spawns else SCHEDULE)
    if opts.sync_spawns and any(tag not in ("N_A", "N_B") for tag in tags):
        parser.error("--sync-spawns is a separate control for N_A and N_B")
    if not opts.prepare_only:
        if not sys.platform.startswith("linux"):
            parser.error("Measurement uses Linux process clocks and /proc")
        if not opts.exe or not opts.exe.is_file() or not os.access(opts.exe, os.X_OK):
            parser.error("Specify an executable Linux Release template with --exe")
        if not opts.packs:
            parser.error("Specify the directory containing the exported PCK files with --packs")
        for tag in tags:
            if tag not in SCHEDULE:
                parser.error(f"Unknown run {tag}, choose from {' '.join(SCHEDULE)}")
            variant = tag[-1] if tag.startswith("N_") else tag[0]
            pack = opts.packs / f"{variant}.pck"
            if not pack.is_file():
                parser.error(f"Missing pack {pack}")

    if opts.root:
        root = opts.root.resolve()
        root.mkdir(exist_ok=True, parents=True)
    else:
        root = Path(tempfile.mkdtemp(prefix="aster-fx02-")).resolve()
    print("Working directory", root, flush=True)
    if opts.prepare_only:
        for natural, name in [(False, "fixed"), (True, "natural")]:
            (root / f"{name}.gd").write_bytes(probe(natural, opts.sync_spawns))
            print(name, flags(natural, opts.seconds))
        return
    for tag in tags:
        run(tag, root, opts.packs.resolve(), opts.seconds, opts.exe.resolve(), opts.sync_spawns)
        report(root)


if __name__ == "__main__":
    main()
