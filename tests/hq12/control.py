"""Fresh immutable A and the HQ-11 reference harness, rooted exclusively in HQ-12."""
from pathlib import Path
import sys
import os
import subprocess
import json
import shutil
import hashlib

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[1]
HQ = PROJECT / '.tools/tmp/hq12'
sys.path.insert(0, str(PROJECT/'tests'))
from hq11 import control as old

old.HQ = HQ
old.HERE = PROJECT/'tests/hq11'
os.environ['TMPDIR'] = str(HQ/'tmp')
os.environ.setdefault('GODOT', str(PROJECT/'.tools/Godot.app/Contents/MacOS/Godot'))


def setup():
    rev = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=PROJECT).decode().strip()
    if rev != '9824e71cddd7c93480a2094398cfd26437a4f696':
        raise ValueError('HQ-12 historical control requires a separate imported 9824e71 tree')
    if HQ.resolve() != HQ:
        raise ValueError(HQ)
    (HQ/'tmp').mkdir(exist_ok=True, parents=True)
    (HQ/'tools').mkdir()
    (HQ/'A/source').mkdir(parents=True)
    (HQ/'sha').write_bytes(subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=PROJECT))
    for part in old.PARTS:
        old.copy(PROJECT/part, HQ/'A/source'/part)
    shutil.copyfile(PROJECT/'tests/hq10/tools/probe.py', HQ/'tools/probe.py')
    (HQ/'variant').write_text('control\n')
    files = []
    for part in ('scripts','native/src','native/bin','scenes','project.godot','export_presets.cfg'):
        path = PROJECT/part
        files.extend(sorted(f for f in path.rglob('*') if f.is_file()) if path.is_dir() else [path])
    proof = {}
    for path in files:
        name = str(path.relative_to(PROJECT))
        assert path.read_bytes() == (HQ/'A/source'/name).read_bytes()
        proof[name] = hashlib.sha256(path.read_bytes()).hexdigest()
    (HQ/'A/source.json').write_text(json.dumps(proof, indent=2))
    print('Snapshot', len(proof), flush=True)


def regress(version, label, subset):
    # Reuse the stock matrix and assertions. Never install a fixture into the source.
    if version not in ('A','B','D') or not label.isalnum():
        raise ValueError((version, label))
    script = (PROJECT/'tests/hq11/regress.sh').read_text()
    script = script.replace('cd "$(dirname "$0")/../.."', 'cd "' + str(PROJECT) + '"')
    script = script.replace('.tools/tmp/hq11', '.tools/tmp/hq12')
    script = script.replace('$h/A/source', f'$h/{version}/source')
    path = HQ/f'regress-{version}-{label}.sh'
    with path.open('x') as out:
        out.write(script)
    return subprocess.call(['bash', path, version + label, *subset], cwd=PROJECT)


if __name__ == '__main__':
    action, *rest = sys.argv[1:]
    if action == 'regress':
        raise SystemExit(regress(*rest[:2], rest[2:]))
    {'setup': setup, 'baseline': old.baseline, 'summarize': old.summarize}[action]()
