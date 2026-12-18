extends SceneTree

# Use the same external file and --fixed-fps 60 for both PCKs. Compare the
# ASTER MARCH SERIES lines including the event ticks and the per-tick digests.
# This deterministic contract is separate from the real-time --natural case.
const GAME := preload("res://scenes/outpost.tscn")
const Kinds := AsterBug.Kind
const MAX_STEPS := 230 * 60
var game: Node
var assault: AsterAssault
var player: AsterPlayer
var trace := PackedInt64Array()
var sequence: Array[String] = []
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-march-eq-%d.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	_check(Engine.physics_ticks_per_second == 60, "physics rate")
	await _fresh()
	await _caves()
	await _fresh()
	await _obstacles()
	await _fresh()
	await _sight()
	await _fresh()
	await _damage()
	await _fresh()
	await _transport()
	game.free()
	# Fixed-step tests can exit before the audio thread releases its voices.
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	var digest := "\n".join(sequence).sha256_text()
	var args := OS.get_cmdline_user_args()
	var expected := args.find("--march-hash")
	if expected >= 0:
		_check(expected + 1 < args.size() and args[expected + 1] == digest, "same fixed-step history as A")
	print("ASTER MARCH RESULT ",digest," scenarios=",sequence.size()," failures=",failures)
	quit(1 if failures > 0 else 0)

func _fresh() -> void:
	if is_instance_valid(game):
		game.free()
	game = GAME.instantiate()
	root.add_child(game)
	# Keep the world, bodies and the director's grid active. Do not mix in
	# automated fire, weather or extra attackers while following these actors.
	game.set_physics_process(false)
	player = game.player
	player.set_physics_process(false)
	assault = game.assault
	assault._timer = 10000.0
	assault._ground_timer = 10000.0
	assault._rng.seed = 723
	assault._flyer_rng.seed = 724
	assault._special_rng.seed = 725
	await physics_frame
	await physics_frame
	seed(723)

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL march ",label)

func _start() -> void:
	trace.clear()
	# setup staggers perception and stride by allocation ID. Normalize the
	# starting conditions here only, before the first tick of each actor.
	for index in assault.enemies.size():
		var bug := assault.enemies[index]
		bug._phase = float((723 + index * 17) % 37)
		bug._stride_phase = fmod(bug._phase * .27, 1.0)
		bug._sight_left = fmod(bug._phase, 7.0) * .018
		if bug is AsterFlyingBug:
			bug._turn_side = 1.0
		trace.append(hash([bug.kind,bug._entry,bug._confined_entry_points,bug._formation_offset]))
	_record(0)

func _record(step: int) -> void:
	trace.append(hash([step,assault.enemies.size(),player.hp,game.kills]))
	for bug in assault.enemies:
		trace.append(hash([bug.global_transform,bug.velocity,bug.hp,String(bug.state),bug._entry_index,
			bug._detour_index,bug._detour,bug._player_visible,bug._player_search_left,bug._last_seen_player,
			bug._windup_left,bug._strike_left,bug._stride_phase,bug._leg_damage,bug._landing_stun]))
		for organ in bug._organs:
			trace.append(hash(organ.hp))
			for part in organ.visuals:
				trace.append(hash([part.global_transform,part.visible]))
		trace.append(hash([bug._direct_area.global_transform,bug._direct_area.collision_layer]))

func _report(label: String, steps: int, events: Dictionary) -> void:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(trace.to_byte_array())
	var record := JSON.stringify({"scenario":label,"steps":steps,"events":events,
		"state_sha256":context.finish().hex_encode()})
	sequence.append(record)
	print("ASTER MARCH SERIES ",record)

func _sand(x: float, z: float) -> Vector3:
	return Vector3(x, AsterTerrain.surface_height(x,z) + .06, z)

func _caves() -> void:
	player.alive = false
	_check(assault._spawn_ground(12), "spawn at entrances")
	_check(assault.enemies.size() == 12 and assault._cave_routes.size() == 12, "one actor per cave")
	_start()
	var arrived := {}
	var exits := {}
	var steps := 0
	for tick in range(1, MAX_STEPS+1):
		await physics_frame
		steps = tick
		_record(tick)
		for index in assault.enemies.size():
			var bug := assault.enemies[index]
			if not exits.has(index) and bug._entry_index >= bug._confined_entry_points:
				exits[index] = tick
			if not arrived.has(index) and bug.state != &"incoming" and bug.global_position.z < 39.0:
				arrived[index] = tick
		if arrived.size() == assault.enemies.size():
			break
	_check(arrived.size() == 12 and exits.size() == 12, "all actors reach Z < 39")
	_report("caves",steps,{"exits":exits,"apron":arrived,"branches":hash(assault._cave_branches)})

func _obstacles() -> void:
	var cliffs: Node3D = game.get_node("RedCanyon/Cliffs")
	var rocks := cliffs.find_children("Rock*Wind-cut screen*", "MeshInstance3D", true, false)
	var exits := PackedFloat32Array()
	for rock: MeshInstance3D in rocks:
		var bounds := rock.global_transform * rock.get_aabb()
		var x := bounds.get_center().x
		var goal := _sand(x,bounds.position.z - 5.0)
		var bug := assault.spawn_enemy(_sand(x,bounds.end.z + 7.0))
		bug.set_entry_path(PackedVector3Array([goal]))
		exits.append(goal.z + .36)
	_start()
	var turns := {}
	var passed := {}
	for tick in range(1,1301):
		await physics_frame
		_record(tick)
		for index in assault.enemies.size():
			var bug := assault.enemies[index]
			if not turns.has(index) and not bug._detour.is_empty():
				turns[index] = tick
			if not passed.has(index) and bug.state != &"incoming" and bug.global_position.z <= exits[index]:
				passed[index] = tick
	_check(turns.size() == 6 and passed.size() == 6, "six physical rock detours")
	_report("rocks",1300,{"turns":turns,"passed":passed})

func _sight() -> void:
	player.global_position = _sand(0,25)
	var bug := assault.spawn_enemy(player.global_position + Vector3.BACK * 2.7)
	bug.set_entry_path(PackedVector3Array([bug.global_position + Vector3.RIGHT * 6.0]))
	var hp := player.hp
	var events := {}
	_start()
	for tick in range(1,171):
		if tick == 66:
			player.global_position = Vector3(0,.05,7.9)
		await physics_frame
		_record(tick)
		if bug._player_visible and not events.has("seen"):
			events.seen = tick
		if player.hp < hp and not events.has("damage"):
			events.damage = tick
		if tick > 66 and not bug._player_visible and bug._player_search_left == 0.0 and not events.has("resumed"):
			events.resumed = tick
	_check(events.size() == 3 and bug.global_position.x > .8, "divert to player, damage, resume")
	_report("player",170,events)

func _damage() -> void:
	var walker := assault.spawn_enemy(_sand(0,390))
	walker.set_entry_path(PackedVector3Array([_sand(0,300)]))
	var flyer := assault.spawn_enemy(Vector3(8,12,46),Kinds.FLYER) as AsterFlyingBug
	var leg := walker._organs[1]
	var wing := flyer._organs[0]
	var events := {}
	_start()
	for tick in range(1,191):
		if tick == 8:
			walker.damage(leg.max_hp,Vector3.INF,Vector3.UP,INF,1)
			flyer.damage(wing.max_hp,Vector3.INF,Vector3.UP,INF,0)
			_check(flyer.hp == 0.0 and flyer not in assault.enemies and walker._leg_damage > 0.0, "organ functionality")
		if tick == 10:
			for organ in [leg,wing]:
				_check(organ.hp == 0.0 and not organ.visuals[0].visible and not organ.visuals.any(func(piece): return piece.is_visible_in_tree()),
					"lost visual and organ hitbox")
		if tick == 19:
			_check(game.orbital.start(Vector2(0,390)), "remote support")
		game.orbital.tick(1.0/60)
		await physics_frame
		_record(tick)
		if not is_instance_valid(flyer) and not events.has("cleanup"):
			events.cleanup = tick
		if walker not in assault.enemies and not events.has("remote"):
			events.remote = tick
	_check(events.size() == 2 and game.kills == 2, "distant loss and lethal wing hit")
	_report("damage",190,events)

func _transport() -> void:
	var passenger := assault.spawn_enemy(_sand(-1,36))
	passenger.set_entry_path(PackedVector3Array([_sand(-1,19)]))
	assault.spawn_enemy(Vector3(-1,5,38),Kinds.TRANSPORTER)
	var events := {}
	_start()
	for tick in range(1,781):
		await physics_frame
		_record(tick)
		var mode := String(passenger.state)
		if not events.has(mode):
			events[mode] = tick
	_check(events.has("carried") and events.has("transport_fall") and events.has("transport_stun")
		and passenger.transport == null and passenger.state != &"transport_stun", "pickup, delivery, landing, resume")
	_report("transport",780,events)
