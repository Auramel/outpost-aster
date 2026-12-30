extends RefCounted

# STCS WP 3.6, wpn_pkm_hud. Each link has its own track in box space.
const BOX := preload("res://assets/motion/pkm_feed.scn")
const MOUNT := Transform3D(Basis(Vector3.UP,PI*.5),Vector3(.024,-.026,0))
var box := BOX.instantiate() as MeshInstance3D
var belt := box.get_node("Belt") as Node3D
var lead := belt.get_node("bullet_12") as Node3D
var palm := Vector3.ZERO
var grip := 0.
var pinch := 0.
var _clips: AnimationLibrary = box.get_meta("motions")
var _parts: Array[Node3D] = []
var _idle := false

func setup(model: Node3D) -> void:
	var original := model.get_node("Magazine")
	model.remove_child(original)
	original.free()
	model.add_child(box)
	var rest := _clips.get_animation(&"idle")
	for i in range(4,rest.get_track_count(),2):
		_parts.append(box.get_node(rest.track_get_path(i)))
	box.transform = MOUNT * _sample(rest,0,0.)

func _sample(clip: Animation, track: int, t: float) -> Transform3D:
	return Transform3D(Basis(clip.rotation_track_interpolate(track+1,t)),clip.position_track_interpolate(track,t))

func pose(motion: RefCounted, loaded: bool, shot: bool) -> void:
	var tag := &"idle"
	var t := 0.
	grip = 0.
	pinch = 0.
	belt.visible = loaded or motion.transfer._detached
	if motion.loading:
		tag = &"reload" if loaded else &"reload_empty"
		t = motion._time
	elif shot:
		tag = &"shots"
		t = motion._time
	elif _idle:
		return
	_idle = tag==&"idle"
	var clip := _clips.get_animation(tag)
	box.transform = MOUNT * _sample(clip,0,t)
	for i in _parts.size():
		var part := _parts[i]
		part.transform = _sample(clip,4+2*i,t)
		# The lower rounds disappear inside the steel box, below its outlet.
		part.visible = part.position.y > -.043
	if motion.loading:
		var frame := t/clip.step
		var stage := frame if loaded else frame-25.
		grip = smoothstep(97.,105.,stage)*(1.-smoothstep(196.,207.,stage))
		if not loaded:
			grip += smoothstep(55.,70.,frame)*(1.-smoothstep(88.,98.,frame))
		pinch = smoothstep(154.,163.,stage)*(1.-smoothstep(177.,181.,stage))
		var press := smoothstep(177.,184.,stage)*(1.-smoothstep(195.,201.,stage))
		var hand := clip.position_track_interpolate(2,t)
		hand += Vector3(-.016,-.013,.021)*pinch
		hand += Vector3(.006,-.028,.018)*press
		palm = MOUNT * hand
