extends SceneTree

const K = AsterBug.Kind

func _initialize() -> void:
	_run.call_deferred()

func _at(z: float) -> Vector3:
	return Vector3(0, AsterTerrain.surface_height(0, z) + .04, z)

func _run() -> void:
	var game := preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	var match_: Node = game.assault.native_match
	var player: AsterPlayer = game.player
	player.respawn(_at(142.), true)
	var start := _at(154.)
	var ok: bool = match_ != null and match_.send_ground(K.SHOOTER, PackedVector3Array([start, _at(95.)]), 0, Vector2.ZERO, 1.)
	if ok:
		var handle: int = match_.pool.role_handles(K.SHOOTER)[0]
		for frame in 270:
			await physics_frame
		var shots: int = match_.ground.events.get("quill", 0)
		var distance := player.global_position.distance_to(match_.pool.track(handle)[0])
		print("Swarm quills shots=", shots, " distance=", distance, " hp=", player.hp)
		ok = shots == 2 * game.balance.shooter_burst and distance > 9. and player.hp < player.max_hp
		var cover := AsterArt.collider(game, Vector3(12, 8, .5), _at(148.), AsterArt.SOLID)
		for frame in 210:
			await physics_frame
		ok = ok and match_.ground.events.get("quill", 0) == shots
		cover.queue_free()
	if not ok:
		printerr("FAIL incoming shooter, repeat burst or cover")
	var errors := await preload("res://tests/match_teardown.gd").finish(self, game)
	quit(int(not ok or errors > 0))
