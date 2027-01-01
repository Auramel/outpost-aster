extends Node

# Called only by the explicit packaged-app smoke test. Survive scene changes
# to check the real menu button and the ordinary restart path.
func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var tree := get_tree()
	var menu := tree.current_scene
	var args := OS.get_cmdline_user_args()
	var profile := args.find("--settings-file")
	if profile >= 0 and profile + 1 < args.size():
		AsterSettings.config_path = args[profile + 1]
	print("ASTER VERIFY menu ", menu.scene_file_path, " release=", OS.has_feature("release"))
	menu._start.pressed.emit()
	for i in 1800:
		await tree.process_frame
		if tree.current_scene != null and tree.current_scene.scene_file_path == "res://scenes/outpost.tscn":
			break
	var game := tree.current_scene
	if not game or game.scene_file_path != "res://scenes/outpost.tscn":
		tree.quit(2)
		return
	var crew := "--native-swarm" in args and "--no-garrison" not in args
	if crew and (not game.garrison or game.garrison.active != game.balance.garrison_size):
		tree.quit(7)
		return
	var initial := game.get_instance_id()
	var gun: AsterPlayer = game.player
	var loaded := gun.magazine
	var assault: AsterAssault = game.assault
	var pair := false
	for i in 600:
		await tree.physics_frame
		# Normal departures rotate through distant caves. Exercise a nearby
		# pair explicitly once both ordinary streams have started.
		if not pair and assault.ground_count() > 0 and assault.flyer_count > 0:
			pair = _spacing_pair(assault)
		if pair and assault.spacing_counters().visits > 0:
			break
	var counts: Dictionary = game.assault.spacing_counters()
	gun.fire_rifle()
	var fired := gun.magazine == loaded - 1
	print("ASTER VERIFY shot=", fired, " counters=", counts)
	if "--native-swarm" in args and (not game.assault.native_match or not game.assault.enemies.is_empty()):
		tree.quit(6)
		return
	if not pair or not fired or counts.queries == 0 or counts.visits == 0:
		tree.quit(3)
		return
	await tree.process_frame
	game.set_paused(true)
	game.restart()
	for i in 180:
		await tree.process_frame
		if tree.current_scene != null and tree.current_scene.get_instance_id() != initial:
			break
	await tree.physics_frame
	await tree.physics_frame
	var next := tree.current_scene
	var ok: bool = next != null and next.get_instance_id() != initial and next.player.alive and next.player.magazine == loaded and next.combat_points == 0 and not tree.paused
	if ok:
		ok = next.turrets.size() + next.dreadnoughts.size() == next.turret_sites.size() and next.active_sites.is_empty()
	if "--native-swarm" in args:
		ok = ok and next.assault.native_match != null and next.assault.native_match.active
	if crew:
		ok = ok and next.garrison and next.garrison.active == next.balance.garrison_size and next.garrison.losses == 0
		print("ASTER VERIFY garrison=", next.garrison.active, " native=", ClassDB.class_exists("AsterGarrison"))
	print("ASTER VERIFY restart=", ok)
	if not ok:
		tree.quit(4)
		return
	# Exercise the window close handler with live audio, even while paused.
	next.player.fire_rifle()
	if next.player.magazine != loaded - 1:
		tree.quit(5)
		return
	next.set_paused(true)
	print("ASTER VERIFY close after shot")
	tree.root.close_requested.emit()

func _spacing_pair(assault: AsterAssault) -> bool:
	var routes := assault._scatter(1)
	if routes.is_empty():
		return false
	var path := routes[0]
	var throat := assault._cave_throat_points(path)
	for side in [-.8, .8]:
		var lane := path.duplicate()
		lane[0].x += side
		if assault.native_match:
			if not assault.native_match.send_ground(AsterBug.Kind.GROUND, lane, throat, Vector2.ZERO, 1.):
				return false
		else:
			var bug := assault.spawn_enemy(lane[0])
			if not bug:
				return false
			bug.set_entry_path(lane.slice(1), throat)
	return true
