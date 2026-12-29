"""Separate cost and replay probes. Generates hooks only under .tools/tmp/hq14/."""
import fcntl
import json
import os
import shutil
import subprocess as sp
import sys
import re
from bench import OUT, ROOT, probe, patch, observe, summary

sys.path.insert(0,str(ROOT/"tests/hq12"))
import inputs


def tape(label, case):
    f = json.loads((OUT/(label+'-'+case+'-field.json')).read_text())
    offsets = {x['step']-round((x['time']-f['meta']['start'])*60) for x in f['releases']}
    assert len(offsets) == 1
    shift = offsets.pop()-round(f['meta']['warmup']*60)-1
    for row in f['releases']:
        row['step'] -= shift
    return inputs.sequence(f,case)[0]


def replay(project, donor, case):
    inputs.contract(project)
    rows = tape(donor, case)
    field = project/'horde_field.gd'
    preset = project/'export_presets.cfg'
    marker = 'include_filter="assets/ui/'
    assert marker in preset.read_text().split('[preset.1]')[0]
    preset.write_text(preset.read_text().replace(marker, 'include_filter="replay.json,assets/ui/', 1))
    (project/'replay.json').write_text(json.dumps(rows))
    patch(field,'\tseed(key)\n','''	get_tree().set_meta(&"hq12", self)
	_in_rows = JSON.parse_string(FileAccess.get_file_as_string("res://replay.json"))
	seed(key)
''')
    patch(field,'\tvar warmup := assault.elapsed','''	_in_anchor = Engine.get_physics_frames()
	var warmup := assault.elapsed
	for row in _in_rows:
		row[1] = int(row[1]) + _in_anchor - roundi(warmup * 60) - 2''')
    patch(field,'\tvar gap_clock := assault.elapsed','''	for row in _in_rows:
		if not bool(row[6]):
			row[1] = int(row[1]) + Engine.get_physics_frames() - _in_anchor + 1
	var gap_clock := assault.elapsed''')
    patch(project/'scripts/bug.gd','_phase = float(get_instance_id() % 37)','_phase = float(get_tree().get_meta(&"hq12").call("_in_phase", self))')
    patch(project/'scripts/flying_bug.gd','_turn_side = -1.0 if get_instance_id() % 2 == 0 else 1.0','_turn_side = float(get_tree().get_meta(&"hq12").call("_in_side", self))')
    patch(field,'\tbg_seeded.append(', '\t_in_emit(actor, true)\n\tbg_seeded.append(')
    patch(field,'func _release(bug: AsterBug) -> void:', 'func _release(bug: AsterBug) -> void:\n\t_in_emit(bug, false)')
    patch(field,'\t\t_finish()\n','\t\t_in_finish()\n\t\t_finish()\n')
    field.write_text(field.read_text()+'\nvar _in_anchor := 0\n'+inputs.OBSERVER.replace('quit(2)','get_tree().quit(2)'))


def native(root, timing=False):
    cache = OUT/'cache'
    old = ROOT/'.tools/tmp/hq8'
    if not cache.exists():
        cache.mkdir()
        for item in ('.sconsign.dblite','godot-cpp','src','bin'):
            sp.run(['cp','-cR',old/item,cache],check=True)
    for name in ('SConstruct','build_profile.json'):
        shutil.copy2(root/'native'/name,cache)
    for src in (root/'native/src').glob('*.cpp'):
        shutil.copy2(src,cache/'src')
    for file in (cache/'src').glob('*.cpp'):
        if not (root/'native/src'/file.name).exists():
            file.unlink()
    if timing:
        file = cache/'src/target_order.cpp'
        patch(file,'#include <algorithm>', '#include <algorithm>\n#include <time.h>')
        patch(file,'static void _bind_methods() {','''static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("thread_ns"), &AsterTargetOrder::thread_ns);''')
        patch(file,'public:', '''public:
	int64_t thread_ns() const { return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); }''')
    for target in ['template_release','template_debug']:
        sp.run([old/'venv/bin/scons','-j4','platform=macos','arch=universal','target='+target,'macos_deployment_target=12.0',
                'build_profile='+str(cache/'build_profile.json')],cwd=cache,check=True)
        lib=cache/'bin'/('libaster.'+target+'.dylib')
        sp.run(['codesign','--force','--sign','-',lib],check=True)
        shutil.copy2(lib,root/'native/bin')


def wrap(file, name, args, index, returns=False):
    src = file.read_text()
    signature = next(line for line in src.splitlines() if line.startswith("func "+name+"("))
    call = "_hq14"+name+"("+args+")"
    before = ("\tvar h14 := Time.get_ticks_usec() if AsterBug.zone >= 0 else 0\n\t"
              +("var result14 := " if returns else "")+call+"\n")
    after = ("\tif h14:\n\t\tAsterBug.record14("+str(index)+", h14)\n"
             +("\treturn result14\n" if returns else ""))
    patch(file,signature,signature+"\n"+before+after+"\n"+signature.replace("func ","func _hq14"))


def profile(project):
    native(project,True)
    field = project/'horde_field.gd'
    bug = project/'scripts/bug.gd'
    assault = project/'scripts/assault.gd'
    turret = project/'scripts/turret.gd'
    structure = project/'scripts/structure.gd'
    for event,expr in [('damage','hp = maxf(0.0, hp - AsterDamage.after_armor(amount, armor, penetration))'),('repair','hp = minf(max_hp, hp + amount)')]:
        patch(structure,'\t'+expr,'\tvar previous14 := hp\n\t'+expr+'''
	if is_gate:
		set_meta("hq14_'''+event+'''", float(get_meta("hq14_'''+event+'''", 0.)) + absf(hp-previous14))''')
    patch(field, '"outer_hp":game.outer_gate.hp,', '''"gate_damage":[game.outer_gate.get_meta("hq14_damage",0.), game.gate.get_meta("hq14_damage",0.)],
		"gate_repair":[game.outer_gate.get_meta("hq14_repair",0.), game.gate.get_meta("hq14_repair",0.)], "outer_hp":game.outer_gate.hp,''')
    patch(field, '\t_clock_edge("start")','''	_window14 = true
	assault._spacing.reset_counters(true)
	_clock_edge("start")''')
    patch(field, '\t_clock_edge("end")','''	_clock_edge("end")
	AsterBug.zone = -1
	print("DIAG14 ", JSON.stringify([_timings,AsterBug.totals14,AsterBug.reasons14,assault._spacing.counters(),AsterBug.wadi14]))''')
    patch(field, 'func _native_tick() -> void:', '''var _cpu14 := AsterTargetOrder.new()
var _start14 := 0
var _window14 := false
var _timings := []
var _wall14 := 0
var _last14 := 0
var _frame14 := 0

func _physics_process(_dt: float) -> void:
	if _start14 != 0:
		var cpu := _cpu14.thread_ns()
		var wall := Time.get_ticks_usec()
		_timings.append([AsterBug.zone, (cpu - _start14) * .001, wall - _wall14, _frame14, _last14])
		_start14 = 0
		_last14 = cpu

func _native_tick() -> void:
	var local := assault.elapsed - contact
	var group := -1
	if _window14:
		group = 1 if local < 0 else 2
	elif local >= -56. and local < -52.:
		group = 0
	if group != AsterBug.zone:
		AsterBug.zone = group
		_last14 = 0
		if group >= 0:
			process_physics_priority = 2000000000
	if group >= 0:
		var now := _cpu14.thread_ns()
		_frame14 = Engine.get_process_frames()
		_last14 = now - _last14 if _last14 != 0 else 0
		_start14 = now
		_wall14 = Time.get_ticks_usec()''')
    bug.write_text(bug.read_text()+'''
static var zone := -1
static var totals14 := [[[],[]],[[],[]],[[],[]]]
static var reasons14 := [{},{},{}]
static var wadi14 := [0,0,0,0.,0.,0]
static var probe14 := KinematicCollision3D.new()
var _reason14 := 0
static func record14(i: int, start: int) -> void:
	var elapsed14 := Time.get_ticks_usec() - start
	var stats: Array = totals14[zone]
	if stats[0].is_empty():
		for j in 22:
			stats[0].append(0)
			stats[1].append(0)
	stats[0][i] += 1
	stats[1][i] += elapsed14

func _slide14() -> void:
	if zone < 0:
		move_and_slide()
		return
	var started14 := Time.get_ticks_usec()
	move_and_slide()
	var dt14 := Time.get_ticks_usec() - started14
	var k := str(kind) + "_" + str(state) + "_" + str(_reason14)
	var counts: Dictionary = reasons14[zone]
	if not counts.has(k):
		counts[k] = [0,0,0]
	counts[k][0] += 1
	counts[k][1] += dt14
	counts[k][2] += get_slide_collision_count()

func _wadi14() -> void:
	var pos := global_position
	if Vector2(pos.x + 34.45,pos.z - 129.01).length_squared() > 36.:
		return
	wadi14[0] += 1
	var from := global_transform
	from.origin.y += .5
	if not test_move(from, Vector3.DOWN, probe14, safe_margin):
		wadi14[1] += 1
	elif not _sand._sand.has(probe14.get_collider_rid()):
		wadi14[2] += 1
	else:
		var dy := from.origin.y + probe14.get_travel().y - pos.y
		wadi14[3] = minf(wadi14[3],dy)
		wadi14[4] = maxf(wadi14[4],dy)
		wadi14[5] += int(absf(dy) >= .004)
''')
    for name,args,i,returns in [('_physics_process','delta',0,False),('_process','_delta',1,False),
                                 ('_walk','point,delta,arrival_squared,march',2,True),
                                 ('_step_on_sand','at,delta,heading,speed_now,gait',3,True),
                                 ('direct_contact','from,to',4,True),('sync_joints','',5,False)]:
        if name == "_step_on_sand" and "legacy_only :=" in bug.read_text():
            args += ",legacy_only"
        wrap(bug,name,args,i,returns)
    wrap(assault,'_physics_process','delta',6)
    wrap(assault,'_rebuild_grid','',7)
    wrap(turret,'tick','delta,enemies,scan',8)
    wrap(turret,'_find_enemy','enemies,pivot,scan,detection',9,True)
    def span(file,expr,index,indent=1):
        tabs = '\t'*indent
        token = tabs+expr+'\n'
        patch(file,token,tabs+f'var t14_{index} := Time.get_ticks_usec() if AsterBug.zone >= 0 else 0\n'+token+tabs+f'if t14_{index}:\n'+tabs+f'\tAsterBug.record14({index}, t14_{index})\n')
    for i,expr in enumerate(['_move(delta)','_update_pose(delta)','_update_player_sight(delta)'],10):
        span(bug,expr,i)
    span(assault,'_spacing.prepare_walks(_spacing_points, _spacing_epoch)',13,2)
    span(assault,'horde.tick()',14)
    s = bug.read_text()
    a=s.index('func _hq14_step_on_sand(')
    b=s.index('func _replan_around_rock',a)
    block=s[a:b]
    reasons=[]
    def reason(m):
        reasons.append(block[:m.start()].splitlines()[-1].strip())
        return m[1]+f'_reason14 = {len(reasons)}\n'+m[0]
    block=re.sub(r'^(\t+)return false$',reason,block,flags=re.M)
    (project.parent/'reasons.json').write_text(json.dumps(reasons,indent=2))
    s=s[:a]+block+s[b:]
    s=s.replace('\tmotion_goal = point\n','\t_reason14 = 0\n\tmotion_goal = point\n')
    s=s.replace('\tmove_and_slide()\n\t_walk_end','\t_slide14()\n\t_walk_end')
    s=s.replace('\t_sand_normal = normal\n','\t_sand_normal = normal\n\tif native_step and zone < 0:\n\t\t_wadi14()\n')
    if 'walk_body(' in s:
        s=s.replace('\t\t\toutcome = plan.z.z\n','\t\t\toutcome = plan.z.z\n\t\t\tif outcome < -1.:\n\t\t\t\t_reason14 = int(outcome)\n')
        s=s.replace('\t\t\t\t_sand_normal = plan.x\n','\t\t\t\t_sand_normal = plan.x\n\t\t\t\tif zone < 0:\n\t\t\t\t\t_wadi14()\n')
    bug.write_text(s)
    walk = 'plan = director._spacing.walk(' if 'walk_body(' in s else 'var plan := director._spacing.walk('
    tokens = {15:walk,16:'var step := director._spacing.sand_step(',
              17:'global_transform = Transform3D(Basis(Vector3.UP, yaw), point)',19:'plan = director._spacing.walk_body('}
    for i,token in tokens.items():
        src=bug.read_text()
        if token not in src:
            continue
        start=src.index(token)
        end=src.index('\n',start)
        while src[start:end].count('(') > src[start:end].count(')'):
            end=src.index('\n',end+1)
        span(bug,src[start:end],i,start-src.rfind('\n',0,start)-1)
    for script, index in [("flying_bug", 20), ("special_bug", 21)]:
        file = project/("scripts/"+script+".gd")
        file.write_text(file.read_text().replace("move_and_slide()", "_other_slide14()")+"""
func _other_slide14() -> void:
	var start14 := Time.get_ticks_usec() if AsterBug.zone >= 0 else 0
	move_and_slide()
	if start14:
		AsterBug.record14("""+str(index)+""", start14)
""")
    sand=project/'scripts/red_canyon.gd'
    s=sand.read_text()
    line=next(l for l in s.splitlines() if 'func clear_step(' in l)
    args=','.join(x.strip().split(':')[0].strip() for x in line.split('clear_step(')[1].split(')')[0].split(','))
    patch(sand,line,line+'''
		var t14 := Time.get_ticks_usec() if AsterBug.zone >= 0 else 0
		var ok := _clear14('''+args+''')
		if t14:
			AsterBug.record14(18,t14)
		return ok

'''+line.replace('clear_step','_clear14'))


if __name__ == "__main__":
    os.environ['TMPDIR']=str(OUT/'tmp')
    lock=(OUT/'lock').open('a')
    fcntl.flock(lock,fcntl.LOCK_EX)
    version, source, tag, case, donor, mode = sys.argv[1:]
    probe.ROOT=OUT/source if source!='current' else ROOT
    def configure(p):
        observe(p)
        if donor != "-":
            replay(p,donor,case)
        if mode == "profile":
            profile(p)
    if not (OUT/version).exists():
        probe.build(OUT/version,configure)
    if probe.run(OUT/version,case,tag,40 if tag.endswith('k83') and case=='heavy' else 16,field_seed=83 if tag.endswith('k83') else 71):
        raise RuntimeError(tag)
    summary(OUT/(tag+'-'+case))
