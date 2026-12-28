"""Generate a diagnostic facade. Leave both measured support implementations unmodified."""
from patch import DERIVED, A, BENCH, HERE, METHOD, RED, START, once, require, section, sources, write


def witness(original):
    # A separate reference instance gives exact gate IDs and origin outside
    # either timer, including the distinction between an empty and a stale hit.
    text = once(original, START, 'class H12Witness:\n\tvar phase := 0\n\tvar request: Transform3D')
    text = once(text, 'if marching else .01):\n\t\t\treturn false',
                'if marching else .01):\n\t\t\tphase = 1 if up.y < MIN_UP else 2\n\t\t\treturn false')
    text = once(text, 'intersect_shape(_clearance, 1).is_empty():\n\t\t\treturn false',
                'intersect_shape(_clearance, 1).is_empty():\n\t\t\tphase = 3\n\t\t\treturn false')
    text = once(text, '\t\tif not body.test_move(from, DOWN, _contact, body.safe_margin):',
                '\t\trequest = from\n\t\tif not body.test_move(from, DOWN, _contact, body.safe_margin):\n\t\t\tphase = 4')
    text = once(text, 'or normal.dot(up) < .995:\n\t\t\treturn false',
                'or normal.dot(up) < .995:\n\t\t\tphase = 5 if not _sand.has(_contact.get_collider_rid()) else (6 if normal.y < MIN_UP else 7)\n\t\t\treturn false')
    text = once(text, '\t\treturn absf(travel.x)', '\t\tvar accepted := absf(travel.x)')
    return text + '''		phase = 11 if accepted else (8 if absf(travel.x) >= .00001 or absf(travel.z) >= .00001 else (9 if absf(point.y - at.y) >= .075 else 10))
		return accepted
'''


def scripts(red, field, bug):
    original = section((A / RED).read_text())
    changed = section(red)
    require(red == sources()[RED], 'unexpected support implementation')
    ref = once(original, START, 'class H12Reference:')
    native = once(changed, DERIVED, 'class H12Native extends AsterSandSupport:')
    facade = original[:original.index('\tvar _clearance')] + (HERE / 'meter.inc').read_text()
    red = once(red, changed, '\n'.join([ref, native, witness(original), facade]))
    warm = '\twhile assault.elapsed < approach and not game.lost:'
    get = 'game.get_meta(AsterRedCanyon.SAND_STEP) as AsterRedCanyon.SandStep'
    field = once(field, warm, '\tvar h12_prepare := ' + get + '\n\th12_prepare.h12_warm()\n' + warm)
    start, end = '\t_clock_edge("start")', '\t_native_result.frames = rows'
    field = once(field, start, '\tvar h12_probe := ' + get + '\n\th12_probe.h12_start()\n'
                 '\tget_tree().physics_frame.connect(h12_probe.h12_tick)\n' + start)
    field = once(field, end, end + '\n\tget_tree().physics_frame.disconnect(h12_probe.h12_tick)\n\th12_probe.h12_end(out, result)')
    progress = '\tif marching and (_sand.point - at).dot(heading) < progress:'
    bug = once(bug, progress, progress + '\n\t\tif _sand._window:\n\t\t\t_sand._refused += 1')
    apply = '\tglobal_position = _sand.point'
    bug = once(bug, apply, apply + '\n\tif _sand._window:\n\t\t_sand._applied += 1')
    require(red.count(METHOD) == 4 and ref in red and native in red, 'changed measured methods')
    return {RED: red, 'horde_field.gd': field, 'scripts/bug.gd': bug}


def instrument(project):
    require(project.resolve() == project == BENCH / 'probe' and (project / 'drive.gd').is_file(), project)
    result = scripts(*[(project / path).read_text() for path in (RED, 'horde_field.gd', 'scripts/bug.gd')])
    for name, text in result.items():
        write(project / name, text)


def check():
    original = (A / 'scripts/bug.gd').read_text()
    game = sources()
    result = scripts(game[RED], (A / 'tests/horde_field.gd').read_text(), original)
    require(len(game) == 5 and 'h12_' not in game[RED] and 'H12' not in game[RED], 'dirty B')
    require(result['scripts/bug.gd'].count('global_position = _sand.point') == 1, 'duplicated move')
    for call in ('move_and_slide()', '_step_on_sand(', '_sand.support('):
        require(original.count(call) == result['scripts/bug.gd'].count(call), call)
    code = result[RED]
    require(code.count('body.test_move(') == 2 and code.count('query_sand(') == 1, 'query count')
    a = code[code.index('\tfunc _read_a('):code.index('\tfunc _read_b(')]
    b = code[code.index('\tfunc _read_b('):code.index('\tfunc _fail(')]
    require(a.replace('_read_a(', '_read_b(').replace('H12Reference', 'H12Native') == b, 'unbalanced timers')
