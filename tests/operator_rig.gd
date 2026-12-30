extends "res://tests/operator_contact.gd"

# Run with --fixed-fps 30, 60 and 120, always at 60 physics ticks/s.
# Inspect the actual skin joints during the same fixed-distance run.
const LINKS := {
	"Spine":"Pelvis", "Thorax":"Spine", "Chest":"Thorax", "Neck":"Chest", "Atlas":"Neck", "Head":"Atlas",
	"Thigh":"Pelvis", "Patella":"Thigh", "Elbow":"Upper", "Scapula":"Clavicle",
	"Clavicle":"Chest", "Upper":"Clavicle", "Lower":"Upper", "ForearmRoll":"Lower",
	"Hand":"ForearmRoll", "Shin":"Thigh", "Foot":"Shin", "Toe":"Foot"
}

var joints: Array[int] = []
var previous := {}
var observed := {}
var stretch := 0.
var jump := 0.
var crossing := false
var clearance := INF


func _sample(rig: Skeleton3D) -> void:
	for n in joints:
		var bind := rig.get_bone_rest(n)
		var pose := rig.get_bone_pose(n)
		stretch = maxf(stretch,pose.origin.distance_to(bind.origin))
		var local := pose.basis.orthonormalized().get_rotation_quaternion()
		var rest := bind.basis.orthonormalized().get_rotation_quaternion()
		observed[n] = maxf(observed.get(n,0.),local.angle_to(rest))
		var q := rig.get_bone_global_pose(n).basis.orthonormalized().get_rotation_quaternion()
		if previous.has(n):
			jump = maxf(jump,q.angle_to(previous[n]))
		previous[n] = q
	var l := rig.get_bone_global_pose(rig.find_bone("ShinL")).origin
	var r := rig.get_bone_global_pose(rig.find_bone("ShinR")).origin
	crossing = crossing or l.x > 0. or r.x < 0.


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args or not "--settings-file" in args:
		quit(2)
		return
	var cfg := args[args.find("--settings-file")+1]
	AsterSettings.config_path = cfg
	Controls.install(Controls.DEFAULTS)
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	player = game.player
	await _frames(8)
	var platform := AsterArt.collider(game,Vector3(120.,.2,120.),Vector3(0.,79.9,0.),AsterArt.SOLID)
	await _ready_at(Kind.RIFLE, Mode.FREE, platform.global_position + Vector3.UP*.135)
	await _frames(24)
	var rig := player.view.body.skeleton
	var left := rig.to_global(rig.get_bone_global_rest(rig.find_bone("UpperL")).origin)
	var right := rig.to_global(rig.get_bone_global_rest(rig.find_bone("UpperR")).origin)
	_check(absf(left.distance_to(right) - .4284) < .001, "shoulder joint span in game")
	for child: String in LINKS:
		var parent: String = LINKS[child]
		for s: String in (["L","R"] if child not in ["Spine","Thorax","Chest","Neck","Atlas","Head"] else [""]):
			var n := rig.find_bone(child+s)
			var p := rig.find_bone(parent if parent in ["Chest","Pelvis"] else parent+s)
			_check(n >= 0 and p >= 0 and rig.get_bone_parent(n) == p, "parent of "+child+s)
			joints.append(n)
	Input.action_press("forward")
	var one_to_one := false
	for stage in 2:
		if stage > 0:
			Input.action_press("sprint")
		var warm := Engine.get_physics_frames()+36
		while Engine.get_physics_frames()<warm:
			await process_frame
		# The warm-up between samples is not a single animation frame.
		previous.clear()
		var timer := Engine.get_physics_frames()
		var start := player.global_position
		var last := player.view.body._step
		var cycles := 0.
		var samples := 0
		var lo := INF
		var hi := 0.
		while Engine.get_physics_frames()<timer+96:
			await process_frame
			_sample(rig)
			var wrist := rig.get_bone_global_pose(rig.find_bone("HandR")).origin
			# Test in the actual vest frame. In the sprint the rear
			# hand used to disappear beneath the chest webbing.
			var chest := rig.get_bone_global_pose(rig.find_bone("Chest"))
			clearance = minf(clearance,-(chest.affine_inverse()*wrist).z)
			var inc := angle_difference(last,player.view.body._step)/TAU
			lo = minf(lo,inc)
			hi = maxf(hi,inc)
			cycles += inc
			samples += 1
			last = player.view.body._step
		var dist := player.global_position.distance_to(start)
		_check(absf(dist/cycles - (3.15 if stage == 0 else 4.14)) < .01, "distance per cycle")
		_check(lo > 0. and hi < 1.03*lo, "constant cadence at constant speed")
		one_to_one = samples == Engine.get_physics_frames()-timer
		print("TEMPO ", stage, " frames ",samples, " meters ", dist," cycles ",cycles," stride ",dist/cycles," variation ",hi/lo)
	Input.action_release("forward")
	Input.action_release("sprint")
	print("RUN peak degrees=",rad_to_deg(jump)," wrist in front of chest mm=",clearance*1000.)
	_check(clearance > .200,"firing wrist ahead of webbing throughout both runs")
	_check(jump < deg_to_rad(49.),"no sudden rotation at speed")
	_check(not crossing, "knees track their own side")
	for name in ["Spine","Thorax","Chest","Neck","Atlas","ClavicleL","ClavicleR","ScapulaL","ScapulaR",
			"ElbowL","ElbowR","PatellaL","PatellaR","ForearmRollL","ForearmRollR","ToeL","ToeR"]:
		var angle: float = observed[rig.find_bone(name)]
		print("ARTICULATION ",name," degrees=",rad_to_deg(angle))
		_check(angle > .02, "articulated "+name)
	await _frames(42)
	# Exercise the transitions on the 60 Hz reference capture. A render
	# interval here must not combine multiple physics ticks.
	if one_to_one:
		previous.clear()
		jump = 0.
		for tick in 139:
			match tick:
				1: Input.action_press("crouch")
				31: Input.action_press("prone")
				34: Input.action_release("prone")
				35: Input.action_release("crouch")
				61: Input.action_press("forward")
				76: Input.action_release("forward")
				94: Input.action_press("prone")
				96: Input.action_release("prone")
			await _frames(1)
			_sample(rig)
			if tick == 58:
				var shoulder := rig.get_bone_global_pose(rig.find_bone("UpperR")).origin
				var stock := player._rifle_visual.get_node("Butt") as Node3D
				var butt := rig.to_local(stock.global_position)
				_check(absf(shoulder.y - butt.y) < .045 and shoulder.distance_to(butt) < .13,
					"shoulder supports stock on the ground")
			if tick == 70:
				for name in ["Neck","Atlas","Head"]:
					var n := rig.find_bone(name)
					var rest := rig.get_bone_rest(n).basis.get_rotation_quaternion()
					var bend := rest.angle_to(rig.get_bone_pose_rotation(n))
					_check(bend < deg_to_rad(45.), "prone cervical bend "+name)
			if tick in [25,58,136]:
				_check(player.crouching == (tick == 25) and player.prone == (tick == 58), "stance "+str(tick))
		print("TRANSITION peak degrees=",rad_to_deg(jump))
		_check(jump < deg_to_rad(45.) and not crossing, "continuous tuck and recovery")
	print("LENGTH largest local bind offset mm=",stretch*1000.)
	_check(stretch < .0001, "joint positions stay attached")
	current_scene = null
	game.free()
	for tick in 8:
		await process_frame
		OS.delay_msec(15)
	print("OPERATOR RIG checks=",checks," failures=",failures)
	quit(int(failures > 0))
