extends "res://tests/operator_walk.gd"
# --headless --fixed-fps 60. Use actual tread vertices on a level deck.
const FLOOR_Y := 80.
var _tread: Array[PackedVector3Array]
var _joints: Array[int] = []

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not ("--automated" in args and "--settings-file" in args):
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	Controls.install(Controls.DEFAULTS)
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	player = game.player
	await _frames(8)
	var platform := AsterArt.collider(game,Vector3(80.,.2,80.),Vector3(0.,FLOOR_Y-.1,0.),AsterArt.SOLID)
	await _ready_at(Kind.RIFLE, Mode.FREE, platform.global_position + Vector3.UP*.135)
	_tread = _soles()
	for name in ["FootR","FootL","ToeR","ToeL"]:
		_joints.append(player.view.body.skeleton.find_bone(name))
	await _landing()
	await _strafe(&"left")
	await _strafe(&"right")
	current_scene = null
	game.free()
	for tick in 8:
		await process_frame
		OS.delay_msec(15)
	print("OPERATOR FOOTWORK checks=",checks," failures=",failures)
	quit(int(failures > 0))

func _pose(index: int) -> Transform3D:
	var rig := player.view.body.skeleton
	return rig.global_transform * rig.get_bone_global_pose(_joints[index])

func _height(index: int) -> float:
	var pose := _pose(index)
	var low := INF
	for v in _tread[index]:
		low = minf(low, (pose*v).y - FLOOR_Y)
	return low

func _landing() -> void:
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	var air := 0
	var settled := 0
	var last := [INF,INF]
	var bounce := 0.
	var contact := INF
	while air + settled < 65 and settled < 12:
		await _frames(1)
		if player.is_on_floor():
			settled += 1
		else:
			air += 1
		for i in 2:
			var height := minf(_height(i),_height(i+2))
			var relative := height + FLOOR_Y - player.global_position.y
			if settled > 0:
				bounce = maxf(bounce,relative-last[i])
				if settled == 1:
					contact = minf(contact,height)
			last[i] = relative
	print("LAND air=",air," first tread mm=",contact*1000.," rebound mm=",bounce*1000.)
	_check(air >= 28 and settled == 12, "completed standing jump")
	_check(absf(contact) < .008, "leading sole reaches the deck at impact")
	_check(bounce < .006, "neither boot kicks up on landing")
	await _frames(32)

func _strafe(key: StringName) -> void:
	Input.action_press(key)
	await _frames(42)
	var from := player.global_position
	var planted := [Vector3.INF,Vector3.INF]
	var loaded := [0,0]
	var slip := 0.
	# Follow the ball of the foot as the heel peels off. The ankle itself
	# moves during this part of stance even on a perfectly fixed sole.
	for tick in 90:
		await _frames(1)
		for i in 2:
			if absf(_height(i+2)) > .003:
				planted[i] = Vector3.INF
				continue
			var ball := _pose(i+2).origin
			if planted[i].is_finite():
				loaded[i] += 1
				slip = maxf(slip, AsterArt.horizontal(ball-planted[i]).length())
			else:
				planted[i] = ball
	var speed := from.distance_to(player.global_position) / 1.5
	print("STRAFE ",key," m/s=",speed," loaded intervals=",loaded," peak slip mm=",slip*1000.)
	_check(absf(speed-6.3) < .01, "full lateral speed "+key)
	_check(loaded.min() >= 6, "both boots take weight for successive frames "+key)
	_check(slip < .015, "grounded forefoot stays planted "+key)
	Input.action_release(key)
	var narrowest := INF
	var widest := 0.
	var rig := player.view.body.skeleton
	for tick in 44:
		await _frames(1)
		var right := rig.get_bone_global_pose(_joints[0]).origin
		var left := rig.get_bone_global_pose(_joints[1]).origin
		narrowest = minf(narrowest,right.x-left.x)
		widest = maxf(widest,right.x-left.x)
	print("BRAKE ",key," ankle spacing=",narrowest," to ",widest)
	_check(narrowest > .14 and widest < .76,"no split or crossover on lateral stop "+key)
