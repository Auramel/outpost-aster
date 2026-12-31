extends SceneTree

# Two successive fronts with regular reinforcements, then a fresh match.
# The director controls all departures, damage and survival in real time.
const TEARDOWN := preload("res://tests/match_teardown.gd")
const SIZES := [[380,1500], [730,1500]]
const KEYS := [71,83]
var seen := {}
var ledger := {}
var failed := 0
var checks := 0
var summary := []

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		if failed < 10:
			printerr("FAIL ",label)
		failed += 1

func _issue(id: int, kind: int) -> void:
	_check(not seen.has(id) and kind not in [AsterBug.Kind.SUPER_TANK,AsterBug.Kind.STARBREAKER,AsterBug.Kind.REAPER], "unique front member")
	seen[id] = kind
	ledger[id] = kind

func _remove(id: int, kind: int) -> void:
	_check(ledger.get(id, -1) == kind, "unique event loss")
	ledger.erase(id)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args or not "--native-swarm" in args or Engine.physics_ticks_per_second != 60:
		quit(2)
		return
	var stage7 := "--stage7" in args
	var dir := ProjectSettings.globalize_path("res://.tools/tmp/swarm7/ui/endurance" if stage7 else "res://.tools/tmp/swarm6/endurance")
	DirAccess.make_dir_recursive_absolute(dir)
	AsterSettings.config_path = dir.path_join("test-%d.cfg" % OS.get_process_id())
	for i in KEYS.size():
		await _session(i, 3000 if stage7 else SIZES[i][1])
	var file := FileAccess.open(dir.path_join("run-%d.json" % OS.get_process_id()), FileAccess.WRITE)
	file.store_string(JSON.stringify(summary))
	file.close()
	print("ASTER ENDURANCE checks=", checks, " failures=", failed)
	quit(int(failed > 0))

func _session(index: int, second_size: int) -> void:
	var key: int = KEYS[index]
	seen.clear()
	ledger.clear()
	seed(key)
	AsterSettings.horde_size = SIZES[index][0]
	var scene: Node = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	var a: AsterAssault = scene.assault
	var sim := a.native_match
	if not sim or not sim.active:
		_check(false,"missing native director")
		scene.free()
		return
	node_added.connect(sim._audit)
	sim._phase.seed = key
	a._rng.seed = key
	a._special_rng.seed = key+2
	a._flyer_rng.seed = key+1
	var wave := a.horde
	wave.native_released.connect(_issue)
	wave.native_removed.connect(_remove)
	wave.schedule(215., key)
	scene.daylight._weather_rng.seed = key+3
	scene.daylight._storm_left = 0.
	scene.daylight._storm_wait = 1000.
	scene.set_test_funds()
	scene.set_test_base()
	if index == 1:
		# Use the sheltered operator position from horde_field. Leaving the
		# operator idle on the exposed spawn point can exhaust all respawns
		# before the second wave. Damage, respawn rules and HP stay unchanged.
		scene.player.global_position = Vector3(1.13, 7.02, -9.56)
	var flyers := 0 if index else roundi(second_size / 3.)
	var expected := Vector2i(second_size - flyers, flyers)
	var peak := 0
	var max_slots := 0
	var used := 0
	var first_complete := false
	var second_complete := false
	var resumed := false
	var last_departures := 0
	var first_count := 0
	var samples := []
	var ticks := 0
	for step in 36000:
		await physics_frame
		ticks += 1
		if scene.lost or failed:
			break
		peak = maxi(peak, sim.pending)
		if wave.finished and wave.number == 1 and not first_complete:
			first_complete = true
			first_count = seen.size()
			_check(first_count == SIZES[index][0], "exact first roster")
			last_departures = sim.departures
			AsterSettings.horde_size = second_size
		if first_complete and not resumed and sim.departures > last_departures:
			resumed = true
			wave.schedule(a.elapsed + 225., key+1)
			if index == 1:
				# Forecast storm before the last scheduled arrival.
				scene.daylight._storm_wait = 145.
		if wave.number == 2 and step % 60 == 0:
			_check(wave.plan == expected, "second event weather roster")
		if wave.finished and wave.number == 2 and not second_complete:
			second_complete = true
			_check(seen.size() - first_count == second_size, "exact second roster")
		if step % 60:
			continue
		var contacts: Array = sim.pool.contacts()
		var handles: PackedInt64Array = contacts[0]
		var live := {}
		for id in handles:
			live[id] = true
		_check(live.size() == handles.size() and live.size() == sim.pending and sim.pending + sim.casualties == sim.departures, "population conservation")
		_check(sim.casualties == scene.kills + sim.ground.air.casualties, "awards")
		_check(wave.living + wave.losses == wave.issued and wave._members.size() == ledger.size(), "event conservation")
		_check(not sim.actors and not sim.bodies and not sim.areas and a.enemies.is_empty(), "native only")
		var valid := true
		for id in ledger:
			if not live.has(id) or not wave._members.has(id):
				valid = false
				break
		_check(valid, "previous and current live members")
		max_slots = maxi(max_slots,sim.pool.positions().size())
		used = maxi(used, OS.get_static_memory_usage())
		if step % 600 == 0:
			samples.append([a.elapsed, wave.number, sim.pending, sim.departures, sim.casualties, a.flyer_count, scene.core.hp,
				sim.pool.positions().size(), sim.pool.view_metrics().allocated_pages, OS.get_static_memory_usage(), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)])
		if step % 3600 == 0:
			print("ENDURANCE ", key, " ", samples[-1])
	_check(first_complete and resumed, "ordinary reinforcements return")
	_check(second_complete or (scene.lost and wave.number == 2 and wave.issued == wave.plan), "second event fully issued before completion or defeat")
	_check(wave.issued == expected and seen.size() == first_count + second_size, "complete second roster including passengers")
	var result := {"key":key, "ticks":ticks, "seconds":a.elapsed, "peak":peak, "max_slots":max_slots, "memory_bytes":used,
		"issued":seen.size(), "total":sim.departures, "losses":sim.casualties, "killed":scene.kills,"remaining":sim.pending, "reason":scene.loss_reason,
		"flights":sim.pool.flight_totals(), "samples":samples}
	print("ENDURANCE RESULT ", key, " steps=",ticks, " peak=",peak, " issued=",seen.size()," losses=",sim.casualties," reason=",scene.loss_reason)
	summary.append(result)
	node_added.disconnect(sim._audit)
	var previous: WeakRef = weakref(sim.pool)
	sim = null
	failed += await TEARDOWN.finish(self, scene)
	_check(previous.get_ref() == null, "pool released on restart")
