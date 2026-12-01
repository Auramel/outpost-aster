class_name AsterCommandLift
extends Node3D

const FLOOR_Y := 9.28
const BALCONY_DEPTH := 4.55
const BALCONY_WIDTH := 8.7
const LANDING := Vector3(0, FLOOR_Y + .05, -10.12)
const COURTYARD := Vector3(0, .06, -11.20)
const TRANSIT_TIME := 1.25

var upper_door := Node3D.new()
var window_bodies: Array[RID] = []
var _player: AsterPlayer
var _destination := Vector3.ZERO
var _left := 0.0
var _arrived := false
var _shade: ColorRect
var audio: AsterSound

func build() -> void:
	name = "CommandBalcony"
	var center := Vector3(0, FLOOR_Y, -9.76)
	for x: float in [-2.175, 2.175]:
		AsterModels.attach(self, &"upper_service_deck", center + Vector3.RIGHT * x,
			Vector3(4.35 / 3.8, 1, BALCONY_DEPTH / 4.0))
	var floor := AsterArt.collider(self, Vector3(BALCONY_WIDTH, .35, BALCONY_DEPTH),
		center - Vector3.UP * .175, AsterArt.SOLID)
	floor.set_meta(&"footstep_deck", true)
	_panel(self, center + Vector3.UP * 2.90, Vector3(8.9, .28, 4.78))
	_panel(self, center + Vector3(0, 1.43, -2.21), Vector3(8.75, 2.86, .20))
	for side: float in [-1.0, 1.0]:
		var x := side * BALCONY_WIDTH * .5
		_window(center + Vector3(x, 1.72, 0), Vector3(.09, 1.92, BALCONY_DEPTH))
		_panel(self, center + Vector3(x, .40, 0), Vector3(.21, .80, BALCONY_DEPTH))
		_panel(self, center + Vector3(x, 2.73, 0), Vector3(.22, .34, BALCONY_DEPTH))
		var strut := _panel(self, center + Vector3(side * 3.04, -1.46, -1.01), Vector3(.42, 3.7, .55), false)
		strut.rotation.x = .60
	var front := BALCONY_DEPTH * .5
	_window(center + Vector3(0, 1.73, front), Vector3(BALCONY_WIDTH, 1.96, .09))
	_panel(self, center + Vector3(0, .40, front), Vector3(8.82, .80, .24))
	_panel(self, center + Vector3(0, 2.73, front), Vector3(8.87, .34, .29))
	for x: float in [-4.31, -2.88, 0.0, 2.88, 4.31]:
		_panel(self, center + Vector3(x, 1.75, front), Vector3(.14, 2.13, .22), false)
	for x: float in [-3.0, 3.0]:
		AsterArt.box(self, Vector3(.064, .032, 2.95), center + Vector3(x, 2.73, -.12), AsterArt.CYAN, true)
	for x: float in [-2.1, 2.1]:
		AsterTerrain.task_light(self, center + Vector3(x, 2.69, -.40), 1.68, 6.9, 3.8)
	upper_door.name = "LiftDoor"
	add_child(upper_door)
	upper_door.position = Vector3(0, FLOOR_Y, -11.76)
	AsterModels.attach(upper_door, &"gate_frame", Vector3.ZERO, Vector3(.60, .71, .44))
	AsterModels.attach(upper_door, &"gate_panels", Vector3.ZERO, Vector3(.60, .71, .43))
	AsterArt.collider(upper_door, Vector3(2.35, 2.24, .20), Vector3(0, 1.12, .25), AsterArt.ACCESS, upper_door)
	AsterArt.box(upper_door, Vector3(.13, .32, .057), Vector3(.89, 1.32, .39), AsterArt.CYAN, true)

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

func _window(at: Vector3, size: Vector3) -> void:
	var pane := AsterArt.box(self, size, at, Color(.58, .83, .94, .065))
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	window_bodies.append(AsterArt.collider(self, size, at, AsterArt.SOLID).get_rid())

func _panel(parent: Node3D, at: Vector3, size: Vector3, solid := true) -> MeshInstance3D:
	var panel := AsterArt.box(parent, size, at, AsterArt.METAL)
	panel.material_override = AsterModels.deck_finish()
	if solid:
		AsterArt.collider(parent, size, at, AsterArt.SOLID)
	return panel
