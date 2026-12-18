class_name AsterCommandLift
extends Node3D

const FLOOR_Y := 16.1824
const CENTER := Vector3(16.64, FLOOR_Y, 4.096)
const INTERIOR := AABB(CENTER - Vector3(7.46, .06, 4.12), Vector3(14.92, 3.08, 12.78))
const LIFT_BASE := Vector3(15.3608, 7.0044, -6.0377)
const LIFT_TOP := Vector3(LIFT_BASE.x, 16.198, LIFT_BASE.z)
const DOOR_CENTER := Vector3(0, 1.0125, .033)
const LANDING := LIFT_TOP + Vector3(0, .06, 1.34)
const COURTYARD := LIFT_BASE + Vector3(0, .06, 1.34)
const TRANSIT_TIME := 1.25

var room: AsterCommandRoom
var upper_door := Node3D.new()
var lower_door := Node3D.new()
var window_bodies: Array[RID] = []
var _player: AsterPlayer
var _destination := Vector3.ZERO
var _left := 0.0
var _arrived := false
var _shade: ColorRect

func build() -> void:
	name = "CommandRoom"
	room = AsterCommandRoom.new()
	room.name = "Interior"
	room.position = CENTER
	add_child(room)
	for key in AsterCanyonGuardrails.BRIDGE_WINDOWS:
		var glass := get_parent().get_node(NodePath(key)) as StaticBody3D
		window_bodies.append(glass.get_rid())
	AsterCanyonFortress.add_collision(get_parent() as Node3D, "CommandLiftShell", &"metal")
	_set_door(lower_door, "CourtLiftDoor", LIFT_BASE)
	_set_door(upper_door, "LiftDoor", LIFT_TOP)

func _set_door(door: Node3D, label: String, at: Vector3) -> void:
	door.name = label
	door.position = at
	add_child(door)
	AsterArt.collider(door, Vector3(1.45, 2.025, .06), DOOR_CENTER, AsterArt.ACCESS, door)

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
	_shade.color.a = clampf(minf(_left, TRANSIT_TIME - _left) * 5.8, 0.0, 1.0)
	if _left <= 0.0:
		stop()

func stop() -> void:
	if is_instance_valid(_player):
		_player.input_enabled = true
		_player.suppress_held_fire()
	_player = null
	_left = 0.0
	if is_instance_valid(_shade):
		_shade.hide()
