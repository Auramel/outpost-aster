"""HQ11 live query profile of A. Pass instrument to release_probe.build.
No writes to shipping scripts. --hq11-repeat repeats reads only. All scopes
are inclusive. Do not add a parent and a child (e.g. move and slide).
"""
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[3]
M = 'preload("res://hq11_meter.gd")'


def once(s, old, new):
    if s.count(old) != 1:
        raise ValueError((old, s.count(old)))
    return s.replace(old, new)


def timed(s, line, name, species="16", yes="false", count=1):
    """Time one statement (can have continuation lines)."""
    def edit(match):
        pad = match[1]
        timer = 'hq_' + name
        return (pad + 'var ' + timer + ' := Time.get_ticks_usec()\n' + match[0] +
                '\n' + pad + f'Q.add(@{name}, Time.get_ticks_usec() - {timer}, {species}, {yes})')
    s, n = re.subn(r'^(\t+)' + re.escape(line) + '$', edit, s, flags=re.M)
    if n != count:
        raise ValueError((line, n))
    return s


def wrap(s, method, name, species="16", yes="false", pre=""):
    m = re.search(r'^(static )?func ' + method + r'\((.*)\) -> (\w+):$', s, re.M)
    args = ', '.join(a.split(':')[0].strip() for a in m[2].split(',') if a)
    void = m[3] == 'void'
    body = ('\t' if void else '\tvar hq_result = ') + 'hq11' + method + '(' + args + ')'
    wrapper = (m[0] + '\n' + pre + '\tvar hq_us := Time.get_ticks_usec()\n' + body +
               f'\n\tQ.add(@{name}, Time.get_ticks_usec() - hq_us, {species}, {yes})\n' +
               ('' if void else '\treturn hq_result\n') + '\n' + m[0].replace('func ', 'func hq11'))
    return s[:m.start()] + wrapper + s[m.end():]


def refusals(s, first, last, names, who):
    i, j = s.index(first), s.index(last, s.index(first))
    reasons = iter(names.split())
    def edit(m):
        return m[1] + f'Q.add(@reject_{next(reasons)}, 0, {who})\n' + m[0]
    part = re.sub(r'^(\t+)return false$', edit, s[i:j], flags=re.M)
    if next(reasons, None):
        raise ValueError(first)
    return s[:i] + part + s[j:]


def scan(s, method, name):
    """Duplicate + entire iteration including nested damage and secondary events."""
    start = s.index('func ' + method + '(')
    loop = re.search(r'^(\t+)for bug.*? in (.*?enemies)\.duplicate\(\):$', s[start:], re.M)
    pad, enemies = loop.groups()
    i = start + loop.start()
    j = start + loop.end()
    end = re.search(r'^(?!' + pad + r'\t)\S|^(?!' + pad + r'\t)\t+\S', s[j:], re.M)
    stop = j + end.start() if end else len(s)
    body = s[j:stop].rstrip()
    body = re.sub(r'^(\t+)bug.damage\(', r'\1Q.add(@' + name + r'_damage, 0, bug.kind)\n\1bug.damage(', body, flags=re.M)
    return (s[:i] + pad + 'var hq_scan := Time.get_ticks_usec()\n' + loop[0] +
            '\n' + pad + '\tQ.add(@' + name + '_visit, 0, bug.kind)' + body +
            '\n' + pad + f'Q.add(@{name}, Time.get_ticks_usec() - hq_scan)\n\n' + s[stop:])


def movement(read):
    s = read('bug')
    for line, name in [('_move(delta)', 'move'), ('_update_pose(delta)', 'pose'),
                       ('global_position = _sand.point', 'sand_apply'),
                       ('global_position = point + Vector3.UP * 0.035', 'platform'),
                       ('global_position = global_position.move_toward(inside, _speed * _leg_speed_factor() * delta)', 'ledge'),
                       ('var plan := director._spacing.walk(director._spacing_points, director._spacing_epoch,\n'
                        '\t\t\t_spacing_slot, get_instance_id(), at, point, arrival_squared)', 'walk')]:
        s = timed(s, line, name, 'kind')
    s = refusals(s, 'func _step_on_sand', 'func _replan_around_rock',
                 'bounds_or_y entry density state contact mask_speed starting support blocked', 'kind')
    s = wrap(s, '_step_on_sand', 'sand', 'kind', 'hq_result')
    s = wrap(s, '_physics_process', 'bug_tick', 'kind')
    s = once(s, '_sand.support(self, at, velocity * delta, up)', '_sand.support(self, at, velocity * delta, up, kind)')
    # Synchronize once, then optionally repeat only the pure geometry read.
    s = once(s, 'func direct_contact(from: Vector3, to: Vector3) -> Dictionary:\n\tsync_joints()',
             'func direct_contact(from: Vector3, to: Vector3) -> Dictionary:\n\tvar hq_start := Time.get_ticks_usec()\n' +
             timed('\tsync_joints()', 'sync_joints()', 'sync_direct', 'kind') +
             '\n\tvar hq_hit := hq11_surface(from, to)\n'
             '\tQ.add(@direct, Time.get_ticks_usec() - hq_start, kind, not hq_hit.is_empty())\n'
             f'\tif {M}.checking:\n\t\thq_start = Time.get_ticks_usec()\n'
             '\t\tvar hq_again := hq11_surface(from, to)\n'
             '\t\tQ.add(@repeat_direct, Time.get_ticks_usec() - hq_start, kind, not hq_again.is_empty())\n'
             f'\t\t{M}.compare("direct", hq_again == hq_hit)\n\treturn hq_hit\n\n'
             'func hq11_surface(from: Vector3, to: Vector3) -> Dictionary:')
    s = wrap(s, 'sync_joints', 'sync', 'kind', 'was_pending', '\tvar was_pending := _pending_joints\n')
    s = once(s, '\t\t\t_spacing_points[_spacing_slot] = global_position\n',
             '\t\t\t_spacing_points[_spacing_slot] = global_position\n\t\t\tQ.add(@published, 0, kind)\n')
    for module, n in [('bug', 3), ('special_bug', 1), ('flying_bug', 3), ('thunderwing', 1)]:
        t = s if module == 'bug' else read(module)
        t = re.sub(r'^(\t+)move_and_slide\(\)$', r'\1var hq_collision := move_and_slide()', t, flags=re.M)
        t = timed(t, 'var hq_collision := move_and_slide()', 'slide', 'kind', 'hq_collision', n)
        if module == 'special_bug':
            t = timed(t, 'global_position = next', 'burrow', 'kind')
            t = wrap(t, '_push_swarm', 'tank_push', 'kind')
            line = 'other.move_and_collide(side * Roles.PUSH_SPEED * Roles.PUSH_PERIOD)'
            t = timed(once(t, line, 'var hq_push := ' + line), 'var hq_push := ' + line,
                      'external_push', 'other.kind', 'hq_push != null')
        yield module, t
    s = read('special_flyer')
    line = '_passenger.global_position = global_position + Vector3.DOWN * 1.43 + global_basis.z * 0.05'
    yield 'special_flyer', timed(s, line, 'carry', '_passenger.kind')
    s = read('anubis_ground')
    yield 'anubis_ground', timed(s, 'global_position = global_position.move_toward(hull.to_global(seat), delta * 11.)', 'ride', 'kind')
    s = once(read('red_canyon'), 'motion: Vector3, up: Vector3) -> bool:', 'motion: Vector3, up: Vector3, hq_kind: int) -> bool:')
    s = once(s, 'body.get_world_3d().direct_space_state.intersect_shape(_clearance, 1).is_empty()',
             'Q.shape(body.get_world_3d().direct_space_state, _clearance, @clearance, hq_kind)')
    s = once(s, 'body.test_move(from, DOWN, _contact, body.safe_margin)',
             'Q.snap(body, from, DOWN, _contact, hq_kind)')
    s = refusals(s, 'func support(body:', 'static func authored', 'slope_or_motion shape no_floor surface', 'hq_kind')
    s = once(s, '\t\treturn absf(travel.x)', '\t\tvar hq_ok := absf(travel.x)')
    s = once(s, '\nstatic func authored', '\t\tif not hq_ok:\n\t\t\tQ.add(@reject_crease, 0, hq_kind)\n\t\treturn hq_ok\n\nstatic func authored')
    yield 'red_canyon', s
    s = wrap(read('assault'), 'spacing_velocity', 'steer', 'bug.kind')
    s = timed(s, '_spacing.prepare_walks(_spacing_points, _spacing_epoch)', 'prepare_walks')
    s = timed(s, 'bug.global_position = point', 'spawn_position', 'kind')
    s = once(s, 'world.direct_space_state.intersect_shape(_entry_query, 1).is_empty()',
             'Q.shape(world.direct_space_state, _entry_query, @entry, 16)')
    s = once(s, '\tif flight_positions.size() >= 96:', '\tvar hq_air := Time.get_ticks_usec()\n\tif flight_positions.size() >= 96:')
    s = once(s, '\t\t_separate_aircraft(flight_positions)', '\t\t_separate_aircraft(flight_positions)\n\t\tQ.add(@air_spacing, Time.get_ticks_usec() - hq_air)')
    s = once(s, '\n# Sphere broad phase', '\tQ.add(@air_spacing, Time.get_ticks_usec() - hq_air)\n\n# Sphere broad phase')
    yield 'assault', wrap(s, '_rebuild_grid', 'rebuild_grid')
    s = read('horde')
    line = 'bug.test_move(start, (step - at).limit_length(.5))'
    s = once(s, 'if not ' + line + ':', 'var hq_blocked := ' + line + '\n\t\t\tif not hq_blocked:')
    yield 'horde', timed(s, 'var hq_blocked := ' + line, 'escape_test', 'bug.kind', 'hq_blocked')


def combat(read):
    s = read('art')
    yield 'art', once(s, 'return world.direct_space_state.intersect_ray(query)',
                      'return Q.ray(world.direct_space_state, query, @art_ray)')
    s = read('ballistics')
    s = once(s, 'if not space.intersect_ray(query).is_empty():', 'if not Q.ray(space, query, @path_ray).is_empty():')
    s = once(s, 'var candidate := space.intersect_ray(query)',
             'var candidate := Q.ray(space, query, @organ_ray, excluded.size())')
    s = once(s, 'var closest := AsterArt.ray(world, from, to, cover, true) if cover else {}',
             'var closest := {}\n\tif cover:\n\t\tvar hq_cover := Time.get_ticks_usec()\n'
             '\t\tclosest = AsterArt.ray(world, from, to, cover, true)\n'
             '\t\tQ.add(@cover, Time.get_ticks_usec() - hq_cover, 16, not closest.is_empty())')
    s = once(s, '\tvar query := PhysicsRayQueryParameters3D.create(from, to, AsterArt.BUG_ORGAN)',
             '\tvar hq_broad := Time.get_ticks_usec()\n\tvar hq_exact := 0\n\tvar hq_found := false\n'
             '\tvar query := PhysicsRayQueryParameters3D.create(from, to, AsterArt.BUG_ORGAN)')
    s = timed(s, 'query.exclude = excluded', 'exclude')
    s = once(s, '\t\tvar hit := actor.direct_contact(from, query.to)',
             '\t\tvar hq_start := Time.get_ticks_usec()\n\t\tvar hit := actor.direct_contact(from, query.to)\n'
             '\t\thq_exact += Time.get_ticks_usec() - hq_start')
    s = once(s, '\t\t\tquery.to = hit.position\n\treturn closest',
             '\t\t\tquery.to = hit.position\n\t\t\thq_found = true\n'
             '\tQ.add(@broad, Time.get_ticks_usec() - hq_broad - hq_exact, 16, hq_found)\n'
             '\tQ.segments[excluded.size()] = int(Q.segments.get(excluded.size(), 0)) + 1\n\treturn closest')
    s = wrap(s, 'trace', 'trace', '16', 'not hq_result.is_empty()')
    yield 'ballistics', wrap(s, 'tick', 'round_tick')
    s = read('turret')
    s = once(s, 'world.direct_space_state.intersect_ray(query).is_empty()',
             'Q.ray(world.direct_space_state, query, @turret_ray).is_empty()')
    s = timed(s, 'scan.prepare(enemies)', 'target_prepare')
    for method, name, yes in [('_find_enemy', 'find_target', 'hq_result != null'),
                              ('_clear_arc', 'arc', 'hq_result'),
                              ('_clear_shot_path', 'shot_path', 'hq_result')]:
        s = wrap(s, method, name, '16', yes)
    yield 'turret', s
    s = read('game')
    for method, name in [('artillery_impact', 'splash'), ('special_round_impact', 'fragments'), ('bug_blast', 'blast')]:
        s = scan(s, method, name)
    yield 'game', s
    s = scan(read('field_support'), 'tick', 'mine_scan')
    yield 'field_support', scan(s, '_detonate', 'mine_blast')


def sources(read, field):
    names = []
    def numbered(m):
        label = m.group(m.lastindex)
        if label not in names:
            names.append(label)
        return str(names.index(label))

    def render(s):
        return re.sub(r'Q\.(add|ray|shape|snap|segments)\b', M + r'.\1',
                      re.sub(r'(?<=\()@(\w+)|(?<=, )@(\w+)', numbered, s))

    for generator in (movement, combat):
        for module, s in generator(read):
            yield 'scripts/' + module + '.gd', render(s)
    field = once(field, '\t_clock_edge("start")',
                 f'\t{M}.start()\n\tassault._spacing.reset_counters(true)\n\t_clock_edge("start")')
    field = once(field, '\t_native_result.frames = rows',
                 '\t_native_result.frames = rows\n'
                 f'\t{M}.report("heavy" if mode == "storm" else "mixed", key, result, assault._spacing.counters(), AsterBug.Kind.keys().duplicate())\n'
                 '\tassault._spacing.reset_counters(false)')
    yield 'horde_field.gd', field
    template = Path(__file__).with_name('meter.gd.in').read_text()
    template = re.sub(r'@(empty|repeat_ray|repeat_shape|test_move|repeat_snap)\b', numbered, template)
    yield 'hq11_meter.gd', template.replace('@names', json.dumps(names))


def instrument(project):
    project = Path(project).resolve()
    if (project.name != 'probe' or (ROOT / '.tools/tmp/hq11').resolve() not in project.parents
            or not (project / 'drive.gd').is_file()):
        raise ValueError('Expected disposable release_probe copy under .tools/tmp/hq11/')
    def read(name):
        return (project / 'scripts' / (name + '.gd')).read_text()
    files = dict(sources(read, (project / 'horde_field.gd').read_text()))
    for name, text in files.items():
        path = project / name
        if path.resolve() != path or (path.exists() and path.stat().st_nlink != 1):
            raise ValueError(path)
        path.write_text(text)
