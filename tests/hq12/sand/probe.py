"""HQ-12. Build only an isolated candidate and paired local diagnostic release."""
import argparse
import fcntl
import json
import os
import re
import subprocess

from patch import B, BASE, BENCH, HQ, RESULTS, check_a, native, prepare, require, verify_b, write
from hq12.move.probe import identity
import release_probe


def build():
    from instrument import instrument
    verify_b(True)
    require(not BENCH.exists(), 'diagnostic bench already exists')
    release_probe.ROOT = B
    release_probe.build(BENCH, instrument)
    write(BENCH / 'identity.json', json.dumps(identity(BENCH / 'Measure.app'), indent=2), new=True)


def series(action, cases, label):
    from analyse import audit
    results = []
    app = BENCH / 'Measure.app'
    hashes = json.loads((BENCH / 'identity.json').read_text())
    if action == 'run':
        verify_b(True)
        require(identity(app) == hashes, 'changed diagnostic binary')
        subprocess.run(['codesign', '--verify', '--deep', '--strict', app], check=True)
        RESULTS.mkdir(exist_ok=True)
        release_probe.OUT = RESULTS
    for case in cases:
        base = RESULTS / f'{label}-{case}'
        if action == 'run':
            require(not any(RESULTS.glob(base.name + '.*')) and not any(RESULTS.glob(base.name + '-field.*')), base)
            meta = dict(case=case, identity=hashes, pack='hq12-sand', mode='sand', seed=71, seconds=16, game_result='A')
            write(base.with_suffix('.source.json'), json.dumps(meta, indent=2), new=True)
            print('Paired pure support', case, flush=True)
            if release_probe.run(BENCH, case, label):
                raise RuntimeError(base)
        data = audit(base.with_suffix('.log'), hashes)
        write(base.with_suffix('.sand.json'), json.dumps(data, indent=2, allow_nan=False) + '\n')
        results.append(data['decision'])
        print(json.dumps(results[-1]), flush=True)
    if set(cases) == {'heavy', 'mixed'}:
        decision = {'eligible': all(r['eligible'] for r in results), 'results': results}
        write(RESULTS / f'{label}.decision.json', json.dumps(decision, indent=2) + '\n')
        print('Local gate', decision['eligible'], flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['check', 'prepare', 'native', 'build', 'run', 'report'])
    parser.add_argument('cases', nargs='*')
    parser.add_argument('--label', default='support')
    args = parser.parse_args()
    if (set(args.cases) - {'heavy', 'mixed'} or len(args.cases) != len(set(args.cases)) or
            bool(args.cases) != (args.action in ('run', 'report')) or not re.fullmatch(r'[a-zA-Z0-9_-]+', args.label)):
        parser.error('simple label and heavy/mixed once each for run or report only')
    check_a()
    if args.action == 'check':
        from instrument import check
        check()
        print('HQ-12 SandStep anchors and isolation OK')
        return
    (BASE / 'tmp').mkdir(exist_ok=True, parents=True)
    os.environ['TMPDIR'] = str(BASE / 'tmp')
    with (HQ / 'tmp/measurement.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if args.action in ('run', 'report'):
            series(args.action, args.cases, args.label)
        else:
            {'prepare': prepare, 'native': native, 'build': build}[args.action]()


if __name__ == '__main__':
    main()
