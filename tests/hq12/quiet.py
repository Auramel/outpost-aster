"""Recheck A/A and run the extra D pairs only in uncontested time.
No other process is signaled. The monitor records only anonymous counts.
"""
import json
import fcntl
import time
import subprocess
import threading
from pathlib import Path
import sys
import pairs

out = pairs.out
log = out/'quiet.jsonl'
rejected = out/'rejected'
original = pairs.measure


def busy():
    tasks = subprocess.check_output(['ps','-axo','pcpu=,comm='], text=True)
    competing = 0
    spike = False
    for line in tasks.splitlines():
        row = line.split(None,1)
        if len(row) != 2 or str(out) + '/' in row[1]:
            continue
        name = Path(row[1]).name.lower()
        if name in ('godot','blender','форпост астер','outpost aster','scons','xctrace'):
            competing += 1
        elif name not in ('kernel_task','windowserver') and float(row[0].replace(',','.')) >= 95:
            spike = True
    if spike and not competing:
        # Distinguish a momentary UI spike from a competing workload.
        time.sleep(1)
        for line in subprocess.check_output(['ps','-axo','pcpu=,comm='], text=True).splitlines():
            row = line.split(None,1)
            if len(row) == 2 and str(out)+'/' not in row[1]:
                name = Path(row[1]).name.lower()
                if name in ('godot','blender','форпост астер','outpost aster','scons','xctrace') or (
                    name not in ('kernel_task','windowserver') and float(row[0].replace(',','.'))>=95):
                    return 1
    return competing


def record(tag, **info):
    with log.open('a') as f:
        print(json.dumps(dict(time=time.time(),tag=tag,**info)),file=f)


def free(tag, seconds=60):
    start = time.monotonic()
    record(tag,event='waiting')
    while time.monotonic()-start < seconds:
        if busy():
            start = time.monotonic()
        time.sleep(4)
    record(tag,event='ready')


def monitor(tag, done, samples):
    while not done.is_set():
        try:
            n = busy()
        except Exception:
            n = -1
        samples.append(n)
        if n:
            record(tag,event='conflict',n=n)
        done.wait(4)


def watch(v, tag, case, seed, seconds):
    name = tag+'-'+case
    folder = out/v/'results'
    proof = folder/(name+'.quiet')
    if proof.exists():
        return original(v,tag,case,seed,seconds)
    if list(folder.glob(name+'*')):
        raise RuntimeError(f'Review existing files for {name}')
    for attempt in range(6):
        free(name, 12 if attempt else 4)
        stop = threading.Event()
        samples = []
        watcher = threading.Thread(target=monitor,args=(name,stop,samples))
        watcher.start()
        result = None
        try:
            result = original(v,tag,case,seed,seconds)
        except Exception:
            if not any(samples):
                raise
        finally:
            stop.set()
            watcher.join()
        accepted = bool(samples) and not any(samples) and result is not None
        record(name,event='complete',samples=len(samples),accepted=accepted)
        if accepted:
            proof.write_text(json.dumps(dict(tag=name,samples=len(samples))))
            return result
        print('EXCLUDE',name,attempt,flush=True)
        dst = rejected/(name+'-'+str(time.time_ns()))
        dst.mkdir(parents=True)
        for file in folder.glob(name+'*'):
            file.rename(dst/file.name)
    raise RuntimeError('No unoccupied interval for '+name)


def confirmation():
    data = {}
    for case in pairs.large:
        rows = [watch('A','z'+i+'A',case,71,16) for i in '12']
        edge = sum(r['external_step_error'] for r in rows)
        spread = abs(rows[0]['ms']-rows[1]['ms'])
        data[case] = dict(rows=rows,spread=spread,edge=edge,threshold=edge+spread)
        print('A/A supplementary',case,spread,edge,flush=True)
        (out/'z.json').write_text(json.dumps(data,indent=2))
        pairs.write_table(data,out/'z.md')


if __name__ == '__main__':
    pairs.measure = watch
    with (pairs.HQ/'tmp/measurement.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for action in sys.argv[1:]:
            if action=='confirm':
                pairs.pairs('extramixed',('mixed',),['BA','AB'],variant='D')
                pairs.pairs('long',pairs.large,['BA'],83,40,variant='D')
            elif action=='reverse':
                pairs.pairs('reverse',('heavy',),['AB'],83,40,variant='D')
            elif action=='extra':
                for case in ('mixed','heavy'):
                    pairs.pairs('extra'+case,(case,),['BA','AB'],variant='D')
            elif action=='extended':
                pairs.pairs('e',pairs.large,['BA','AB'],83,40,variant='D')
            elif action=='verify':
                confirmation()
            elif action=='wait':
                free('standalone', 600)
            else:
                raise ValueError(action)
