extends SceneTree

# The same 120 posing actors, fixed spacing and ray segments on both packages.
const GAME := preload("res://scenes/outpost.tscn")
const Kind = AsterBug.Kind
const GROUND := [Kind.GROUND,Kind.SHOOTER,Kind.GROUND,Kind.RAM,Kind.GROUND,Kind.SHOOTER,Kind.GROUND,Kind.CATAPULT,Kind.TANK,Kind.GROUND]
const AIR := [Kind.FLYER,Kind.FLYER,Kind.KAMIKAZE,Kind.TRANSPORTER]
const COUNT := 120
const TICKS := 24

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-contact-load-%d.cfg" % OS.get_process_id())
	var game := GAME.instantiate()
	root.add_child(game)
	game.environment_audio.set_process(false)
	game.assault.set_physics_process(false)
	for mount in game.turrets:
		mount.set_physics_process(false)
	await physics_frame
	seed(723)
	var bugs: Array[AsterBug] = []
	var shapes := 0
	var refs := {}
	var rays := PackedVector3Array()
	var then := Time.get_ticks_usec()
	for i in COUNT:
		var kind: int = AIR[i % AIR.size()] if i >= 80 else GROUND[i % GROUND.size()]
		if i == 79:
			kind = Kind.SUPER_TANK
		var point := Vector3((i%10-5)*4,22 if i>=80 else 13,110+floori(i%80/10.0)*5)
		var bug: AsterBug = game.assault.spawn_enemy(point,kind)
		if bug == null:
			printerr("FAIL actor ",i)
			quit(1)
			return
		bug.set_physics_process(false)
		bug._phase = float(i%11)
		bug._stride_phase = float(i%9)/9
		bug.velocity = Vector3.FORWARD
		bugs.append(bug)
		for collider in bug.find_children("*","CollisionShape3D",true,false):
			shapes += 1
			refs[collider.shape] = true
		var target := bug.hit_point()
		rays.append(target)
		rays.append(target + Vector3(.91,.34,.0))
		rays.append(target + Vector3(1.7,-.5,.0))
	var setup := Time.get_ticks_usec()-then
	var world := root.world_3d
	var rows := []
	for block in 10:
		then = Time.get_ticks_usec()
		for step in TICKS:
			for bug in bugs:
				bug._update_pose(1./60)
			await physics_frame
		var tick := (Time.get_ticks_usec()-then)/float(TICKS)
		var row := {"block":block,"tick_us":tick}
		for test in ["step","aim"]:
			var n := 0
			then = Time.get_ticks_usec()
			for i in rays.size():
				var end := rays[i]+Vector3.BACK*2
				var start := rays[i]+Vector3.FORWARD*2 if test=="step" else Vector3(0,18,77)
				var result := AsterBallistics.trace(world,start,end,AsterArt.ENEMY|AsterArt.SOLID)
				n += int(not result.is_empty())
			row[test+"_us"] = (Time.get_ticks_usec()-then)/float(rays.size())
			row[test+"_hits"] = n
		if block:
			rows.append(row)
	print("ASTER HIT LOAD ",JSON.stringify({"setup_us":setup,"shapes":shapes,"unique":refs.size(),"actors":bugs.size(),"rays":rays.size(),"rows":rows}))
	game.free()
	quit()
