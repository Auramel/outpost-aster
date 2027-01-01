extends Node3D
## Passenger service only. The native director owns the manifest and flight clock.
const HULL := preload("res://assets/art/models/canyon_fleet/05-Garrison.glb")
const PAD := Vector3(8.35,7.02,-4.55)
const OPEN_TIME := .85
const HOLD_TIME := 1.5
const RAMP_ANGLE := atan2(.30,1.26)
const MASK := AsterArt.SOLID | AsterArt.ACCESS | AsterArt.PLAYER | AsterArt.ENEMY | AsterArt.TANK | 8192
enum State { DOCKED, INBOUND, UNLOADING, OUTBOUND }

var audio_in_flight := false
var phase := State.DOCKED
var game: Node
var _rig: Node3D
var _left: Node3D
var _right: Node3D
var _wing_l: Node3D
var _wing_r: Node3D
var _ramp: Node3D
var _skids: Node3D
var _start: Vector3
var _pad_checks: Array[PhysicsShapeQueryParameters3D] = []
var _passage: PhysicsShapeQueryParameters3D
var _shell: StaticBody3D
var _shutter: StaticBody3D
var _slope: StaticBody3D
var _next_check := 0.
var _free := false
var _open := 0.
var _hold := 0.
var _counted := 0.


func setup(scene: Node) -> void:
	game = scene
	name = "ReliefFlight"
	_start = game.cargo_drops.orbital_origin(1)
	global_position = _start
	# Split the 7.7 m silhouette at the narrow cockpit. The full-width
	# forward corners would touch the neighbouring depot and its sentry.
	_pad_checks.append(_box(Vector3(.445,1.82,0),Vector3(6.81,3.45,3.15)))
	_pad_checks.append(_box(Vector3(-3.45,1.36,0),Vector3(.98,2.52,1.96)))
	_passage = _box(Vector3(0,1.18,1.61),Vector3(2.64,2.18,2.54))
	_pad_checks.append(_passage)
	hide()


func _box(center: Vector3, size: Vector3) -> PhysicsShapeQueryParameters3D:
	var query := PhysicsShapeQueryParameters3D.new()
	var volume := BoxShape3D.new()
	volume.size = size
	query.shape = volume
	query.transform = Transform3D(Basis.IDENTITY,PAD+center)
	query.collision_mask = MASK
	return query


func _build() -> void:
	_rig = HULL.instantiate() as Node3D
	add_child(_rig)
	_left = _rig.find_child("DoorL",true,false) as Node3D
	_right = _rig.find_child("DoorR",true,false) as Node3D
	_wing_l = _rig.find_child("WingL",true,false) as Node3D
	_wing_r = _rig.find_child("WingR",true,false) as Node3D
	_ramp = _rig.find_child("Ramp",true,false) as Node3D
	_skids = _rig.find_child("Skids",true,false) as Node3D


func preview(landed: float, open: float) -> void:
	if not _rig:
		_build()
	show()
	var folded := clampf(landed,0.,1.)
	_wing_l.rotation.x = -1.55 * folded
	_wing_r.rotation.x = 1.55 * folded
	_skids.position.y = .2*(1.-folded)
	var deploy := smoothstep(0.,.53,open)
	_ramp.rotation.x = lerpf(-PI*.5,RAMP_ANGLE,deploy)
	_ramp.position.z = lerpf(1.38,1.16,deploy)
	var push := .16*smoothstep(.53,.65,open)
	var slide := 1.37*smoothstep(.65,1.,open)
	_left.position.x = -.66-slide
	_right.position.x = .66+slide
	_left.position.z = 1.192+push
	_right.position.z = 1.192+push


func _barrier() -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 0
	body.set_meta(AsterArt.FOOTSTEP_SURFACE,&"metal")
	add_child(body)
	body.top_level = true
	body.global_position = PAD
	return body


func _plate(body: StaticBody3D, size: Vector3, center: Vector3, pitch := 0.) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = center
	shape.rotation.x = pitch
	body.add_child(shape)


func _build_support() -> void:
	_shell = _barrier()
	_plate(_shell,Vector3(2.64,.14,2.32),Vector3(0,.23,0))
	_plate(_shell,Vector3(2.64,1.95,.16),Vector3(0,1.27,-1.08))
	_plate(_shell,Vector3(2.64,.29,2.32),Vector3(0,2.35,0))
	_plate(_shell,Vector3(1.68,2.13,2.17),Vector3(-2.16,1.32,0))
	_plate(_shell,Vector3(.81,1.17,1.53),Vector3(-3.405,1.06,0))
	_plate(_shell,Vector3(1.36,2.19,2.21),Vector3(2.,1.4,0))
	_plate(_shell,Vector3(.94,1.27,1.53),Vector3(3.15,1.84,0))
	_shutter = _barrier()
	_plate(_shutter,Vector3(2.64,1.92,.14),Vector3(0,1.26,1.19))
	_slope = _barrier()
	# Top face joins the deck at +1.16 and the apron at +2.42 exactly.
	var normal := Vector3.UP.rotated(Vector3.RIGHT,RAMP_ANGLE)
	_plate(_slope,Vector3(2.64,.10,Vector2(.30,1.26).length()),Vector3(0,.15,1.79)-normal*.05,RAMP_ANGLE)


func _clear(delta: float) -> bool:
	if not game.warehouse.fleet_ready or game.daylight.storm_active():
		return false
	_next_check -= delta
	if _next_check > 0. and (phase != State.INBOUND or global_position.y > PAD.y+3.):
		return _free
	_next_check = .25
	var space := get_world_3d().direct_space_state
	_free = true
	for query in _pad_checks:
		if not space.intersect_shape(query,1).is_empty():
			_free = false
			break
	return _free


func advance(brain: RefCounted, delta: float) -> int:
	var previous := phase
	var clear := phase != State.DOCKED and phase != State.INBOUND or _clear(delta)
	var elapsed := delta
	var passage_free := false
	if phase == State.UNLOADING:
		# The hull is on OPERATOR_BARRIER, outside this query. An operator
		# in the opening holds both the next batch and the closing sequence.
		passage_free = get_world_3d().direct_space_state.intersect_shape(_passage,1).is_empty()
		if brain.manifest_pending() or brain.ramp_busy():
			_hold = 0.
			_open = move_toward(_open,1.,delta/OPEN_TIME)
		elif not passage_free and _open > 0.:
			elapsed = 0.
			_open = move_toward(_open,1.,delta/OPEN_TIME)
			_hold = 0.
		else:
			_hold += delta
			if _hold >= HOLD_TIME:
				_open = move_toward(_open,0.,delta/OPEN_TIME)
			if _open > 0. and _counted+delta >= game.balance.garrison_landing:
				elapsed = 0.
			_counted += elapsed
	var state: Vector3 = brain.transport(elapsed,clear)
	phase = int(state.x) as State
	if phase == State.DOCKED:
		if previous != phase:
			global_position = _start
			audio_in_flight = false
			hide()
		return 0
	var overhead := PAD + Vector3.UP*22.
	global_position = _start.lerp(overhead,smoothstep(0.,.66,state.y)) if state.y < .66 else overhead.lerp(PAD,smoothstep(.66,1.,state.y))
	preview(smoothstep(.52,.78,state.y),_open)
	audio_in_flight = phase != State.UNLOADING
	if phase == State.UNLOADING:
		if previous == State.INBOUND:
			if not _shell:
				_build_support()
			_shell.collision_layer = AsterArt.OPERATOR_BARRIER
			_shutter.collision_layer = AsterArt.OPERATOR_BARRIER
			game.dust.impact(PAD)
			game.machine_audio.play_event(self,AsterAudio03Bank.CARGO,&"touchdown")
		_slope.collision_layer = AsterArt.OPERATOR_BARRIER if _open >= .53 else 0
		_shutter.collision_layer = AsterArt.OPERATOR_BARRIER if _open < 1. else 0
		if _open >= 1. and passage_free and brain.manifest_pending() and not brain.ramp_busy():
			return brain.disembark(int(state.z),3)
	elif previous == State.UNLOADING:
		_shell.collision_layer = 0
		_shutter.collision_layer = 0
		_slope.collision_layer = 0
		_open = 0.
		_hold = 0.
		_counted = 0.
		game.machine_audio.play_event(self,AsterAudio03Bank.CARGO,&"depart")
	return 0
