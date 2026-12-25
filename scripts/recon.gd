extends Node3D
## The map, monitors and independent scout optics share the live match.
## Only one full-resolution stream ever owns the main viewport.

const Config := preload("res://scripts/fleet_config.gd")
const Station := preload("res://scripts/recon_station.gd")
const Scout := preload("res://scripts/recon_flight.gd")
var game: Node
var station := Station.new()
var flight := Scout.new()
var contacts := preload("res://scripts/recon_contacts.gd").new()
var panel := preload("res://scripts/recon_panel.gd").new()
var feed := preload("res://scripts/recon_feed.gd").new()
var active := false
var scouting := false
var _scout_thermal := false
var _signal_lost := false
var _station_thermal := false
var thermal: bool:
	get:
		return _scout_thermal if scouting else _station_thermal
var _zoom_step := 0
var zoom: float:
	get:
		return Config.ZOOM_STEPS[_zoom_step]
var channel := 0
var camera := Camera3D.new()
var sensor := Camera3D.new()
var _previous: Camera3D
var _captured := Input.MOUSE_MODE_VISIBLE
var _hud_visible := true
var _refresh := 0.0

func setup(match_node: Node) -> void:
	game = match_node
	name = "Surveillance"
	add_child(station)
	station.setup()
	add_child(flight)
	flight.setup(self)
	add_child(camera)
	add_child(sensor)
	sensor.cull_mask &= ~(AsterModels.VIEWMODEL_LAYER | Station.DISPLAY_LAYER | Scout.AIRFRAME_LAYER)
	sensor.far = AsterCargoDrops.ORBIT_DRAW_DISTANCE
	var layer := CanvasLayer.new()
	layer.layer = 7
	add_child(layer)
	layer.add_child(feed)
	feed.setup(self)
	feed.hide()

func build_panel(parent: VBoxContainer, start_pick: Callable, cancel_pick: Callable) -> void:
	panel.setup(self, parent, start_pick, cancel_pick)

func refresh_panel(selection: Vector2, picking: bool) -> void:
	panel.refresh(selection, picking)

func purchase() -> bool:
	if active or not game.map_open() or flight.acquired or game.combat_points < Config.PRICE:
		return false
	game.combat_points -= Config.PRICE
	flight.buy()
	panel.refresh(Vector2.INF, false)
	return true

func assign(point: Vector2) -> bool:
	if active or not game.map_open() or not flight.acquired or not Config.AIRSPACE.has_point(point):
		return false
	flight.assign(point)
	return true

func online() -> bool:
	return flight.acquired and not flight.sand.down and flight.airborne() and not _signal_lost and game.daylight.storm_strength < Config.SIGNAL_LOSS

func open_station() -> bool:
	var player: AsterPlayer = game.player
	if active or game.tuning_open or game.lost or game.paused or not player.alive or player.weapons.throw_left > 0.0:
		return false
	if not player.interaction.can_reach(station):
		return false
	game.tuning_open = true
	Station.channel(camera, channel)
	_enter(false)
	return true

func open_scout() -> bool:
	if active or not game.map_open() or not online():
		return false
	flight.aim(sensor, zoom)
	_enter(true)
	return true

func _enter(from_map: bool) -> void:
	active = true
	scouting = from_map
	_captured = Input.mouse_mode
	_previous = get_viewport().get_camera_3d()
	_hud_visible = game.hud.visible
	game.player.clear_aim()
	game.player.set_remote(true)
	game.hud.hide()
	if not game.automated:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var view := sensor if scouting else camera
	view.make_current()
	_apply_thermal()
	feed.show()
	feed.update_status()
	_refresh = 0.0

func close(restore := true) -> void:
	if not active:
		return
	active = false
	_apply_thermal()
	feed.hide()
	game.player.set_remote(false)
	game.hud.visible = _hud_visible
	if is_instance_valid(_previous):
		_previous.make_current()
	else:
		game.player.eye.make_current()
	if not game.automated:
		Input.mouse_mode = _captured
	var from_map := scouting
	scouting = false
	if not restore:
		return
	if from_map:
		game.hud._command_panel.refresh_map()
		if is_instance_valid(panel._stream) and panel._stream.is_visible_in_tree() and not panel._stream.disabled:
			panel._stream.grab_focus()
	else:
		game.set_tuning(false)

func switch_to(index: int) -> void:
	if not active or scouting:
		return
	channel = posmod(index, Config.CHANNELS.size())
	Station.channel(camera, channel)
	feed.update_status()

func toggle_thermal() -> void:
	if not active:
		return
	if scouting:
		_scout_thermal = not _scout_thermal
	else:
		_station_thermal = not _station_thermal
	_apply_thermal()
	feed.update_status()

func _apply_thermal() -> void:
	feed.thermal.visible = active and thermal
	game.hud.sync_thermal()

func zoom_by(direction: int) -> void:
	_zoom_step = clampi(_zoom_step + direction, 0, Config.ZOOM_STEPS.size() - 1)
	_update_aim()

func center() -> void:
	flight.offset = Vector2.ZERO
	_update_aim()

func pan(movement: Vector2) -> void:
	# Pixel displacement on the ground plane keeps dragging consistent across aspect ratios.
	var center_px := feed.size * .5
	var plane := Plane(Vector3.UP, 0)
	var first = plane.intersects_ray(sensor.global_position, sensor.project_ray_normal(center_px))
	var second = plane.intersects_ray(sensor.global_position, sensor.project_ray_normal(center_px + movement))
	if first is Vector3 and second is Vector3:
		flight.offset = (flight.offset + Vector2(first.x - second.x, first.z - second.z)).limit_length(Config.PAN_RADIUS)
		_update_aim()

func _update_aim() -> void:
	flight.aim(sensor, zoom)
	contacts._next_scan = 0.0
	_refresh = 0.0

func _input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close()
	elif event.is_action_pressed(&"thermal"):
		toggle_thermal()
	elif not scouting and event.is_action_pressed(&"interact"):
		close()
	elif not scouting and event.is_action_pressed(&"left"):
		switch_to(channel - 1)
	elif not scouting and event.is_action_pressed(&"right"):
		switch_to(channel + 1)
	else:
		return
	get_viewport().set_input_as_handled()

func tick(delta: float) -> void:
	if not game or game.paused or game.lost:
		return
	# Recall immediately, cut the downlink only when dust builds up.
	if not game.daylight.storm_active():
		_signal_lost = false
	elif game.daylight.storm_strength >= Config.SIGNAL_LOSS:
		_signal_lost = true
	flight.tick(delta, game.daylight.storm_active())
	feed.interference.color.a = game.daylight.storm_strength * .27 * (.6 + .4 * sin(game.assault.elapsed * 41.))
	feed.interference.visible = active and game.daylight.storm_strength > .01
	station.tick(delta, get_viewport().get_camera_3d(), game.tuning_open or active or not game.player.alive)
	if active and scouting and not online():
		close()
	if flight.airborne():
		flight.aim(sensor, zoom)
	contacts.tick(game, sensor, delta, online(), active and scouting)
	if active:
		_refresh -= delta
		if _refresh <= 0.0:
			_refresh = Config.SCAN_PERIOD
			feed.update_status()

func draw_map(map: Control, plot: Rect2) -> void:
	if not flight.acquired:
		return
	if panel._picking and map.targeting:
		map._draw_bounds(Config.AIRSPACE, plot, Color("#89d7a20c"), Color("#89d7a296"))
	if flight.destination.is_finite():
		var center_px: Vector2 = map._pixel(flight.destination, plot)
		var radius: float = Config.PATROL_RADIUS * map.pixels_per_metre()
		map.draw_arc(center_px, radius, 0.0, TAU, 48, AsterUI.READY, 1.6, true)
	var at: Vector2 = map._pixel(Vector2(flight.position.x, flight.position.z), plot)
	var direction := -flight.global_basis.z
	var front := Vector2(direction.z, direction.x).normalized()
	var wing := front.orthogonal()
	map.draw_colored_polygon(PackedVector2Array([at + 8.0 * front, at - 5.0 * front - 6.0 * wing, at - 2.0 * front,
		at - 5.0 * front + 6.0 * wing]), AsterUI.READY)
	contacts.draw_map(map, plot)
