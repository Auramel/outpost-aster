class_name AsterCommandLift
extends Node3D

const FLOOR_Y := 9.28
const CENTER := Vector3(0, FLOOR_Y, -9.76)
const INTERIOR := AABB(CENTER - Vector3(4.35, 0, 2.275), Vector3(8.7, 2.88, 4.55))
const LANDING := Vector3(0, FLOOR_Y + .05, -11.33)
const COURTYARD := Vector3(0, .06, -11.20)
const TRANSIT_TIME := 1.25

var room: AsterCommandRoom
var upper_door := Node3D.new()
var window_bodies: Array[RID] = []
var _player: AsterPlayer
var _destination := Vector3.ZERO
var _left := 0.0
var _arrived := false
var _shade: ColorRect
var audio: AsterSound

func build() -> void:
	name = "CommandRoom"
	room = AsterCommandRoom.new()
	room.position = CENTER
	add_child(room)
	window_bodies.append(room.build())
	var floor := AsterArt.collider(self, Vector3(INTERIOR.size.x, .35, INTERIOR.size.z),
		CENTER - Vector3.UP * .175, AsterArt.SOLID)
	floor.set_meta(&"footstep_deck", true)
	upper_door.name = "LiftDoor"
	add_child(upper_door)
	upper_door.position = Vector3(0, FLOOR_Y, -11.76)
	room.fit_lift(upper_door)
	AsterArt.collider(upper_door, Vector3(2.35, 2.24, .20), Vector3(0, 1.12, .25), AsterArt.ACCESS, upper_door)

func travel(player: AsterPlayer, ascending: bool) -> bool:
	if _left > 0.0 or not player.alive:
		return false
	if not is_instance_valid(_shade):
		var overlay := CanvasLayer.new()
		overlay.layer = 18
		add_child(overlay)
		_shade = ColorRect.new()
		_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.add_child(_shade)
	_player = player
	_player.velocity = Vector3.ZERO
	_player.input_enabled = false
	_player.clear_aim()
	_destination = LANDING if ascending else COURTYARD
	_left = TRANSIT_TIME
	_arrived = false
	_shade.show()
	_shade.color = Color(0, 0, 0, 0)
	if audio:
		audio.emit_event(&"lift_start", player.global_position + Vector3.UP * 0.8)
	return true

func tick(delta: float) -> void:
	if _left <= 0.0:
		return
	if not is_instance_valid(_player) or not _player.alive:
		stop()
		return
	_left = maxf(0.0, _left - delta)
	if not _arrived and _left <= TRANSIT_TIME * .5:
		_arrived = true
		_player.global_position = _destination
		_player.rotation.y = PI
		_player.eye.rotation.x = 0
	if audio:
		audio.mechanism(&"lift_motor", self, 0, _player.global_position + Vector3.UP * 0.65, 1.0)
	_shade.color.a = clampf(minf(_left, TRANSIT_TIME - _left) * 5.8, 0.0, 1.0)
	if _left <= 0.0:
		stop()

func stop() -> void:
	if is_instance_valid(_player):
		if audio:
			audio.end_motion(AsterSound.emitter_key(self))
			audio.emit_event(&"lift_stop", _player.global_position + Vector3.UP * 0.8)
		_player.input_enabled = true
		_player.suppress_held_fire()
	_player = null
	_left = 0.0
	if is_instance_valid(_shade):
		_shade.hide()
