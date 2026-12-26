"""Instrument only a disposable copy at release_probe build time."""
import re
import sys
import release_probe as probe

METER = 'preload("res://walltime.gd")'
METHODS = {
    'bug': '_physics_process _move _step_on_sand _update_pose direct_contact _replan_around_rock _update_player_sight _stop _update_fall _pose_tripods',
    'assault': '_rebuild_grid spacing_velocity',
    'turret': '_find_enemy _clear_arc _clear_shot_path',
    'ballistics': 'tick trace',
    'art': 'ray',
    'bug_movement_audio': '_physics_process',
}


def patch(project):
    (project / 'walltime.gd').write_text('''extends RefCounted
static var data := {}
static func note(key: String, us: int) -> void:
	var pair: Vector2i = data.get(key, Vector2i.ZERO)
	data[key] = pair + Vector2i(us, 1)
static func flush(clock: float, ticks: int, n: int) -> void:
	print("HQ9 ", JSON.stringify([clock,ticks,n,Performance.get_monitor(Performance.OBJECT_COUNT),data]))
	data.clear()
''')
    for module, methods in METHODS.items():
        path = project / 'scripts' / (module + '.gd')
        s = path.read_text()
        for method in methods.split():
            m = re.search(r'^(static )?func '+method+r'\((.*)\) -> (\w+)(?:\[.*\])?:$', s, re.M)
            assert m, method
            args = ', '.join(a.split(':')[0].strip() for a in m[2].split(',') if a)
            void = m[3] == 'void'
            key = '"'+module+'.'+method+'"'
            if module == 'bug' and method in ('_physics_process','_move','_update_pose'):
                key += ' + str(kind)'
            if method == '_step_on_sand':
                key += ' + str(outcome)'
            body = ('\t' if void else '\tvar outcome = ')+'timed'+method+'('+args+')'
            wrapper = (m[0]+'\n\tvar us := Time.get_ticks_usec()\n'+body+
                       '\n\t'+METER+'.note('+key+', Time.get_ticks_usec()-us)\n'+
                       ('' if void else '\treturn outcome\n')+'\n'+m[0].replace('func ', 'func timed'))
            s = s[:m.start()]+wrapper+s[m.end():]
        if module == 'bug':
            s = s.replace('\n\tmove_and_slide()\n\tif can_detour', '''
	var capsule := Time.get_ticks_usec()
	move_and_slide()
	'''+METER+'''.note("slide", Time.get_ticks_usec()-capsule)
	if can_detour''')
            a, b = s.index('func timed_step_on_sand'), s.index('func _replan_around_rock')
            reasons = iter(['bounds_or_y','entry','density','state','contact','mask_speed','starting','support','blocked'])
            section = re.sub(r'^(\t+)return false$', lambda m: m[1]+METER+'.note("reject.'+next(reasons)+'", 0)\n'+m[0], s[a:b], flags=re.M)
            s = s[:a]+section+s[b:]
        path.write_text(s)
    path = project / 'scripts/red_canyon.gd'
    s = path.read_text()
    for prefix, name in [('if not body.get_world_3d().direct_space_state.intersect_shape', 'clearance'),
                         ('if not body.test_move','snap')]:
        line = next(l for l in s.splitlines() if l.strip().startswith(prefix))
        var = name+'_start'
        s = s.replace(line, '\t\tvar '+var+' := Time.get_ticks_usec()\n\t\tvar '+name+'_fail: bool = '+line.strip()[3:-1]+
                      '\n\t\t'+METER+'.note("'+name+'" + str('+name+'_fail), Time.get_ticks_usec()-'+var+')\n\t\tif '+name+'_fail:')
    path.write_text(s)
    path = project / 'horde_field.gd'
    s = path.read_text().replace('func _native_tick() -> void:', '''func _native_tick() -> void:
	if step % 240 == 0:
		'''+METER+'''.flush(assault.elapsed, step, assault.enemies.size())''')
    s = s.replace('var begin := Time.get_ticks_usec()\n\tvar last := begin', METER+'.flush(assault.elapsed, step, assault.enemies.size())\n\tvar begin := Time.get_ticks_usec()\n\tvar last := begin')
    s = s.replace('var wall := (last - begin)', METER+'.flush(assault.elapsed, step, assault.enemies.size())\n\tvar wall := (last - begin)')
    s = s.replace('var first_tick := frame_tick', 'var first_tick := frame_tick\n\tassault._spacing.reset_counters(true)')
    s = s.replace('_native_result.frames = rows', '_native_result.frames = rows\n\tprint("HQ9 NATIVE ", JSON.stringify(assault._spacing.counters()))')
    path.write_text(s)


if __name__ == '__main__':
    tag, *cases = sys.argv[1:]
    assert re.fullmatch(r'hq9_\w+', tag)
    folder = probe.OUT / tag
    probe.build(folder, instrument=patch)
    for case in cases:
        assert case in ('mixed', 'heavy')
        if probe.run(folder, case, 'r'+tag):
            raise SystemExit(1)
