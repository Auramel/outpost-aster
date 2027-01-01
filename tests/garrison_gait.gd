extends SceneTree

const Pose := preload("res://scripts/garrison_view_pose.gd")
const DT := 1./60.
var rig := Pose.new()
var body := CharacterBody3D.new()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error(label)


func _sample(speed: float, yaw: float) -> void:
	body.rotation.y = yaw
	body.position -= body.basis.z*speed*DT
	rig.travel(speed*DT,speed,DT)
	rig.solve(body,&"walk",Vector3.INF,0.,DT,false,false)


func _at(key: String) -> Vector3:
	return rig.skeleton.to_global(rig.skeleton.get_bone_global_pose(rig._bones[key]).origin)


func _run() -> void:
	root.add_child(body)
	rig.bind(body,1)
	_sample(0.,0.)
	var yaw := 0.
	for speed: float in [1.24,2.4,5.292,0.]:
		var locked := 0
		var pivot := 0
		var swivel := 0.
		var highest := 0.
		var jump := 0.
		var drop := 0.
		var curl := 0.
		for frame in 150:
			var left := _at("FootL")
			var right := _at("FootR")
			var toe_l := _at("ToeL")
			var toe_r := _at("ToeR")
			var hips := _at("Pelvis")
			if speed == 0. and frame < 27:
				yaw += 7.*DT
			_sample(speed if frame < 120 else 0.,yaw)
			if speed == 0.:
				for foot in rig._feet:
					swivel = maxf(swivel,absf(foot.rotation.get_euler().y))
			var dl := left.distance_to(_at("FootL"))
			var dr := right.distance_to(_at("FootR"))
			if frame < 120 and minf(minf(dl,dr),minf(toe_l.distance_to(_at("ToeL")),toe_r.distance_to(_at("ToeR"))))<.0002:
				locked += 1
				if frame < 27:
					pivot += 1
			jump = maxf(jump,maxf(dl,dr))
			drop = maxf(drop,absf(hips.y-_at("Pelvis").y))
			highest = maxf(highest,maxf(_at("FootL").y,_at("FootR").y))
			curl = maxf(curl,rig._feet[0].toe_pitch)
		print("speed=",speed," swivel=",swivel," pivot=",pivot," locked=",locked," lift=",highest," jump=",jump," drop=",drop," curl=",curl)
		_check(locked >= (40 if speed>3. else 90),"world support")
		if speed == 0.:
			_check(swivel < 1.35,"turn within ankle reach")
			_check(pivot == 27,"turn always has a support foot")
		_check(highest > .16,"free boot clears floor")
		_check(jump<.21 and drop<.05,"continuous swing and pelvis")
		_check(speed == 0. or curl>.1,"toe roll")
		for suffix in ["L","R"]:
			_check(absf(_at("Foot"+suffix).y-.143*Pose.Config.BODY_SCALE)<.002,"both boots settle")
	var corner := 0.
	for frame in 125:
		var left := _at("FootL")
		var right := _at("FootR")
		var heading := 0. if frame < 60 else PI*.5
		yaw = rotate_toward(yaw,heading,7.*DT)
		body.rotation.y = yaw
		body.position += Vector3.FORWARD.rotated(Vector3.UP,heading)*5.292*DT
		rig.travel(5.292*DT,5.292,DT)
		rig.solve(body,&"walk",Vector3.INF,0.,DT,false,false)
		corner = maxf(corner,maxf(left.distance_to(_at("FootL")),right.distance_to(_at("FootR"))))
	print("corner=",corner)
	_check(corner<.22,"no snap on a right angle route")
	for transition in ["seat","bed","rest","lift","descent"]:
		for frame in 15:
			_sample(2.4,yaw)
		rig.travel(0.,0.,DT)
		rig.seated = 1. if transition=="seat" else 0.
		rig.chair = 1. if transition=="bed" else 0.
		var support := 0. if transition=="rest" else INF
		rig.solve(body,&"watch",Vector3.INF,0.,DT,false,false,null,support)
		rig.seated = 0.
		rig.chair = 0.
		if transition == "lift":
			body.position += Vector3(3.,7.,0.)
		elif transition == "descent":
			body.position.y -= .17
		for frame in 30:
			_sample(0.,yaw)
		for foot in rig._feet:
			_check(absf(foot.ankle.y-.143)<.002 and absf(foot.rotation.get_euler().y)<.28,transition+" contact")
	body.free()
	quit(int(failed))
