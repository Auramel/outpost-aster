"""Generate one localized change from the frozen A tree. Never patch the checkout."""
import hashlib
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[2]
sys.path.insert(0, str(PROJECT / 'tests'))
from hq11.queries.profile_a import once
from hq10_report import require

HQ = PROJECT / '.tools/tmp/hq12'
BASE = HQ / 'sand'
A = HQ / 'A/source'
B = HQ / 'B/source'
BENCH = BASE / 'bench'
RESULTS = BASE / 'results'
RED = 'scripts/red_canyon.gd'
NATIVE = 'native/src/sand_support.cpp'
GATEWAY = 'native/src/ground_spacing.cpp'
PROFILE = 'native/build_profile.json'
SCONS = 'native/SConstruct'
DERIVED = 'class SandStep extends AsterSandSupport:'
START, STOP = 'class SandStep:', '\nstatic func authored('
METHOD = '\tfunc support(body: CharacterBody3D, at: Vector3, motion: Vector3, up: Vector3) -> bool:'
REASONS = 'unavailable initial_slope long_step obstacle missing foreign steep normal lateral height plane supported'.split()
BINDS = ['CharacterBody3D', 'KinematicCollision3D', 'PhysicsShapeQueryParameters3D', 'PhysicsDirectSpaceState3D', 'World3D']


def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def write(path, text, new=False):
    require(path.resolve() == path and (path.is_relative_to(B) or path.is_relative_to(BASE)), path)
    require(not path.exists() or path.stat().st_nlink == 1, path)
    with path.open('x' if new else 'w') as stream:
        stream.write(text)


def copy(source, destination):
    require(destination.resolve() == destination and not destination.exists()
            and (destination == B or destination.is_relative_to(BASE)), destination)
    subprocess.run(['cp', '-cR', source, destination], check=True)


def section(script):
    start = DERIVED if DERIVED in script else START
    require(script.count(start) == script.count(STOP) == script.count(METHOD) == 1, 'SandStep layout changed')
    return script[script.index(start):script.index(STOP)]


def candidate(script):
    old = section(script)
    head = once(old[:old.index(METHOD)], START, DERIVED)
    head = once(head, '\tvar point: Vector3', '''	var _result: Basis
	var point: Vector3''')
    head = once(head, '\t\t_clearance.exclude = terrain', '''		_clearance.exclude = terrain
		configure_sand(_clearance, _contact, _sand, DOWN, LIFT, MIN_UP, WADI_WALK_END, MARCH_STEP * MARCH_STEP)''')
    native = head + METHOD + '''
		_result = query_sand(body, at, motion, up)
		# Preserve the original partial updates on refusal. A miss or an
		# unavailable query leaves both fields unchanged and requests slide.
		var status := _result.z.y
		if status >= 5.0:
			normal = _result.y
		if status >= 8.0:
			point = _result.x
		return status == 11.0
'''
    return once(script, old, native)


def sources():
    g = (A / GATEWAY).read_text()
    g = once(g, 'void register_aster_order();', 'void register_aster_order();\nvoid register_aster_sand();')
    g = once(g, '\t\tregister_aster_order();', '\t\tregister_aster_order();\n\t\tregister_aster_sand();')
    profile = (A / PROFILE).read_text()
    profile = once(profile, '"Semaphore"]', '"Semaphore", ' + ', '.join(map(json.dumps, BINDS)) + ']')
    scons = (A / SCONS).read_text()
    # Existing macOS targets already set -ffp-contract=off. On Windows only
    # the new object needs explicit strict math; leave other objects untouched.
    scons = once(scons, 'lib = env.SharedLibrary(', '''sources = Glob("src/*.cpp")
if env["platform"] == "windows":
    support = env.Clone()
    support.Append(CXXFLAGS=["/fp:strict" if env.get("is_msvc", False) else "-ffp-contract=off"])
    sources = [s for s in sources if s.name != "sand_support.cpp"]
    sources += support.SharedObject("src/sand_support.cpp")
lib = env.SharedLibrary(''')
    scons = once(scons, 'source=Glob("src/*.cpp")', 'source=sources')
    return {NATIVE: (HERE / 'sand_support.cpp').read_text(), PROFILE: profile, GATEWAY: g,
            RED: candidate((A / RED).read_text()), SCONS: scons}


def check_a():
    require(all(p.resolve() == p for p in (HQ, A, B, BASE)), 'aliased path')
    manifest = json.loads((HQ / 'A/source.json').read_text())
    # The HQ12 control manifest covers native/src and native/bin only. Pin
    # these two additional inputs to A, even after any future integration.
    manifest.setdefault(PROFILE, 'eee8ed20f7192cb872e87139bf525e173dbbfce854ddce83051f5197065e1450')
    manifest.setdefault(SCONS, '0ec5377ee9b177515ec6df9734cb8ad878dccf785793f8e0856bd810ea7794b8')
    for name in (RED, GATEWAY, PROFILE, SCONS, 'scripts/bug.gd'):
        path = A / name
        expected = manifest[name]
        require(digest(path) == expected, f'A changed {name}')
    require(not (A / NATIVE).exists(), 'unexpected candidate in A')
    require((HQ / 'sha').read_text().strip() == '9824e71cddd7c93480a2094398cfd26437a4f696', 'wrong revision')


def verify_b(built=False):
    check_a()
    for name, body in sources().items():
        require((B / name).read_text() == body, f'B changed {name}')
    # Caller and deployment configuration stay byte-for-byte identical.
    for name in ('scripts/bug.gd', 'project.godot', 'tests/horde_field.gd', 'native/aster.gdextension'):
        require(digest(A / name) == digest(B / name), name)
    if built:
        info = json.loads((BASE / 'native.json').read_text())
        for name, sha in info.items():
            require(digest(B / name) == sha, f'native build changed {name}')
        require(all(f'native/bin/libaster.template_{target}.dylib' in info for target in ('debug', 'release')), 'missing library')


def prepare():
    check_a()
    require(not B.exists(), 'B already exists')
    files = sources()
    B.parent.mkdir(exist_ok=True)
    copy(A, B)
    proof = {}
    for rel, code in files.items():
        write(B / rel, code, new=rel == NATIVE)
        proof[rel] = dict(before=digest(A / rel) if (A / rel).exists() else None, after=digest(B / rel))
    verify_b()
    write(BASE / 'patch.json', json.dumps(proof, indent=2), new=True)
    print('B source', B, flush=True)


def native():
    verify_b()
    # Reuse the installed, checksum-pinned toolchain without writing to HQ-8.
    cache = BASE / 'cache'
    cache.mkdir(exist_ok=True)
    for name in ('godot-cpp', 'venv', 'cpp.tar.gz', '.sconsign.dblite'):
        if not (cache / name).exists():
            copy(PROJECT / '.tools/tmp/hq8' / name, cache / name)
    require((cache / 'venv/bin/scons').is_file(), 'missing SCons')
    script = (B / 'native/build_macos.sh').read_text()
    script = once(script, 'root="$(cd "$(dirname "$0")/.." && pwd)"', 'root=' + shlex.quote(str(B)))
    script = once(script, 'work="$root/.tools/tmp/hq8"', 'work=' + shlex.quote(str(cache)))
    write(BASE / 'build.sh', script)
    num = len(list(BASE.glob('compile-*.log')))
    log = BASE / f'compile-{num}.log'
    with log.open('x') as out:
        subprocess.run(['bash', BASE / 'build.sh'], cwd=B, env=dict(os.environ, PYTHONDONTWRITEBYTECODE='1'),
                       check=True, stdout=out, stderr=subprocess.STDOUT)
    proof = {name: digest(B / name) for name in sources()}
    for target in ('debug', 'release'):
        name = f'native/bin/libaster.template_{target}.dylib'
        subprocess.run(['codesign', '--verify', '--strict', B / name], check=True)
        proof[name] = digest(B / name)
        require(proof[name] != digest(A / name), 'A library reused')
    write(BASE / 'native.json', json.dumps(proof, indent=2))
    verify_b(True)
    print('B native', log, flush=True)
