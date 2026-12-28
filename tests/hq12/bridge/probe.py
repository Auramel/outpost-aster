"""HQ-12 D. Reuse the paired SandStep probe with a static method and no new class.

From the project root run this script with Python 3.13 -B. Use the same
check, prepare, native, build, run heavy mixed and report heavy mixed actions
as tests/hq12/sand/probe.py. Only D/source and bridge belong to this edition.
"""
from pathlib import Path
import re
import sys
import textwrap

HERE = Path(__file__).resolve().parent
SAND = HERE.parent / 'sand'
sys.path.insert(0, str(SAND))
import patch as p
from patch import A, GATEWAY, HQ, NATIVE, RED, START, once, require

# Rebind the original loader before importing its command-line and observer
# modules. This process never opens the earlier candidate for writing.
p.BASE = HQ / 'bridge'
p.B = HQ / 'D/source'
p.BENCH = p.BASE / 'bench'
p.RESULTS = p.BASE / 'results'
parent_sources = p.sources


def constants(script):
    """Emit the actual GDScript literals, retaining double scalar arithmetic."""
    lines = p.section(script).splitlines()
    values = {}
    for key, expected in [('LIFT', .12), ('MIN_UP', .85), ('WADI_WALK_END', 220.), ('MARCH_STEP', .18)]:
        literal, = [line.split(' := ')[1] for line in lines if line.startswith(f'\tconst {key} := ')]
        require(re.fullmatch(r'[0-9]*\.[0-9]+', literal) and float(literal) == expected, key)
        values[key] = literal
    require('\tconst DOWN := Vector3.DOWN * (2.0 * LIFT)' in lines, 'vertical sweep changed')
    require('\tconst MASK := AsterArt.SOLID | AsterArt.TANK' in lines, 'clearance mask changed')
    return f'''	// Same literals and operation order as AsterRedCanyon.SandStep.
	constexpr double lift = {values["LIFT"]};
	constexpr double min_up = {values["MIN_UP"]};
	constexpr double march_start = {values["WADI_WALK_END"]};
	constexpr double march_step = {values["MARCH_STEP"]};
	constexpr double march_sq = march_step * march_step;
	const Vector3 down = Vector3(0, -1, 0) * real_t(2.0 * lift);'''


def static_support(cpp, script):
    # Reuse the entire measured solver and status layout. Remove instance
    # storage, registration, setup and every corresponding class declaration.
    includes = cpp[cpp.index('#include'):cpp.index('class AsterSandSupport')]
    replies = textwrap.dedent(cpp[cpp.index('\tenum Status'):cpp.index('protected:')])
    body = cpp[cpp.index('\t\tif (!body ||'):cpp.index('\n\t}\n};\n\nvoid register_aster_sand()')]
    body = textwrap.indent(textwrap.dedent(body), '\t')
    return '''// Outpost Aster. One synchronous query with caller-owned shapes, contact
// and terrain membership. No storage or engine object survives in native code.
''' + includes + '''namespace {

''' + replies + '''Basis query_sand(CharacterBody3D *body, const Vector3 &at, Vector3 motion, const Vector3 &up,
		const Ref<PhysicsShapeQueryParameters3D> &clearance, const Ref<KinematicCollision3D> &contact,
		const Dictionary &terrain) {
''' + constants(script) + '\n' + body + '''
}

} // namespace

void bind_aster_sand(const StringName &owner) {
	ClassDB::bind_static_method(owner, D_METHOD("query_sand", "body", "at", "motion", "up",
			"clearance", "contact", "terrain"), &query_sand);
}
'''


def sources():
    files = parent_sources()
    original = (A / RED).read_text()
    files[NATIVE] = static_support(files[NATIVE], original)
    code = once(files[RED], p.DERIVED, START)
    code = once(code, '\t\tconfigure_sand(_clearance, _contact, _sand, DOWN, LIFT, MIN_UP, WADI_WALK_END, MARCH_STEP * MARCH_STEP)\n', '')
    files[RED] = once(code, 'query_sand(body, at, motion, up)',
                      'AsterGroundSpacing.query_sand(body, at, motion, up, _clearance, _contact, _sand)')
    gateway = (A / GATEWAY).read_text()
    gateway = once(gateway, 'class AsterGroundSpacing :',
                   'void bind_aster_sand(const StringName &owner);\n\nclass AsterGroundSpacing :')
    anchor = '\t\tClassDB::bind_method(D_METHOD("counters"), &AsterGroundSpacing::counters);'
    files[GATEWAY] = once(gateway, anchor, anchor + '\n\t\tbind_aster_sand(get_class_static());')
    require(all('AsterSandSupport' not in s and 'register_aster_sand' not in s for s in files.values()),
            'candidate introduced a registered class')
    require(files[NATIVE].count('ClassDB::bind_static_method(') == 1 and 'GDREGISTER_CLASS' not in files[NATIVE],
            'expected a single static call')
    return files


p.sources = sources
import instrument as observer
from hq12.sand import probe as commands

observer.DERIVED = START
parent_scripts = observer.scripts


def scripts(red, field, bug):
    files = parent_scripts(red, field, bug)
    files[RED] = once(files[RED], 'class H12Native extends AsterSandSupport:', 'class H12Native:')
    expected = once(p.section(red), START, 'class H12Native:')
    require(expected in files[RED] and 'AsterSandSupport' not in files[RED], 'measured implementation drift')
    require(files['scripts/bug.gd'].count('_sand._refused += 1') == 1, 'missing progress veto')
    return files


observer.scripts = scripts

if __name__ == '__main__':
    commands.main()
