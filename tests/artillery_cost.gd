extends SceneTree

# Force four T4 scans and one T5 double assignment per sample. No simulation
# or rendering in the timing window. The same fixture runs against the old PCK.
const GAME := preload("res://scenes/outpost.tscn")
const Type = AsterTurretTuning.Type
const WARM := 8
const SAMPLES := 80

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(723)
	var game: Node = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([0, 0, 0, 4])
	root.add_child(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var battery: AsterDreadnoughtBattery = game.barrage
	for site: AsterTurretSite in game.turret_sites:
		if site.type == Type.DREADNOUGHT:
			site.begin()
			site.repair(game.balance.construction_work[site.type])
			battery._series_guns.append(site.dreadnought)
	battery._assigned.resize(battery._series_guns.size())
	var roster: Array[AsterBug] = game.assault.enemies
	# Populate the test roster directly without overriding normal spawn caps.
	for count: int in [125, 260]:
		for i in range(roster.size(), count):
			var x := (i % 20 - 9.5) * 2.1 + randf_range(-.3, .3)
			var z := 35.0 + floorf(i / 20.0) * 1.9 + randf_range(-.3, .3)
			var bug := AsterBug.new()
			game.add_child(bug)
			bug.global_position = Vector3(x, AsterTerrain.surface_height(x, z) + .06, z)
			bug.setup(game, AsterBug.Kind.GROUND, Vector2.ZERO)
			roster.append(bug)
		await physics_frame
		await physics_frame
		var rockets := PackedInt64Array()
		var shells := PackedInt64Array()
		var scan := AsterTurret.TargetScan.new()
		var locks := 0
		for sample in WARM + SAMPLES:
			scan.prepared = false
			game.assault._cluster_frame = -1
			var start := Time.get_ticks_usec()
			for mount: AsterTurret in game.turrets:
				locks += int(mount._find_enemy(roster, mount._head.global_position, scan) != null)
			var middle := Time.get_ticks_usec()
			battery._assign(roster)
			var stop := Time.get_ticks_usec()
			if sample >= WARM:
				rockets.append(middle - start)
				shells.append(stop - middle)
		rockets.sort()
		shells.sort()
		var ok := locks == 4 * (WARM + SAMPLES) and battery._assigned.size() == 2 and not battery._assigned.has(null)
		print("ASTER ARTILLERY COST n=", count, " samples=", SAMPLES, " us T4 median/p95=", rockets[40], "/",
			rockets[75], " T5 median/p95=", shells[40], "/", shells[75], " locks=", locks, " ok=", ok)
		if not ok:
			game.free()
			quit(1)
			return
	game.free()
	quit()
