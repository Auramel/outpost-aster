extends SceneTree

# The same external script runs on the original pack and on the new one.
# Check the actual construction callback before restoring any state for timing.
const GAME := preload("res://scenes/outpost.tscn")
const Type = AsterTurretTuning.Type
const MIX := [40, 24, 6, 6, 8, 8, 7, 20, 1]
const TRIALS := 31
var _checks := 0
var _failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-stage2-lights-%d.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	var game := GAME.instantiate() as AsterOutpost
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([0,0,0,0])
	root.add_child(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var cycle := game.daylight
	var initial := cycle._fixtures.size()
	_check(initial > 0 and cycle._shafts.size() == 7 and cycle._moon_bounce != null, "base lighting")
	var branches: Dictionary[int, Node3D] = {}
	for site in game.turret_sites:
		var before := cycle._fixtures.size()
		cycle.storm_strength = 1.0 if site.slot%3 == 2 else 0.0
		cycle.set_clock(75.0 if site.slot%2 == 0 else 384.0)
		if not site.begin() or not site.repair(game.balance.construction_work[site.type]):
			_check(false,"construction "+String(site.name))
			continue
		var branch: Node3D = site.dreadnought if site.type == Type.DREADNOUGHT else site.turret
		if not is_instance_valid(branch):
			_check(false,"missing installed branch "+String(site.name))
			continue
		branches[site.type] = branch
		var count := 1 if site.type in [Type.THRESHER,Type.DREADNOUGHT] else 0
		_check(cycle._fixtures.size() == before+count, "light count "+String(site.name))
		_compare(game,String(site.name))
	_check(game.turrets.size() == 22 and game.dreadnoughts.size() == 2 and branches.size() == 5
		and cycle._fixtures.size() == initial+12, "completed all 24 sites")

	var partial := cycle.has_method(&"add_fixtures")
	var empty := Node3D.new()
	for profile in range(4):
		cycle.apply_graphics(AsterGraphics.profile(profile))
		for time: float in [0.0,75.0,149.99,150.0,188.0,384.0,599.99,600.0]:
			cycle.storm_strength = 1.0 if time == 75.0 or time == 384.0 else 0.0
			cycle.set_clock(time,true)
			if partial:
				# Reassemble disjoint subtrees in reverse order, including empty
				# branches, the moon bounce and the seven dust shafts.
				cycle.bind_fixtures(empty)
				_check(cycle._fixtures.is_empty() and cycle._shafts.is_empty() and cycle._moon_bounce == null,
					"empty world")
				for index in range(game.get_child_count()-1,-1,-1):
					var branch := game.get_child(index) as Node3D
					if branch != null:
						cycle.call(&"add_fixtures",branch)
			_compare(game,"quality %d clock %.2f" % [profile,time])
	empty.free()

	cycle.apply_graphics(AsterGraphics.profile(AsterGraphics.Quality.HIGH))
	cycle.storm_strength = 0.0
	cycle.set_clock(75.0,true)
	_measure(game,branches,0)
	var assault := game.get("assault") as AsterAssault
	for kind in MIX.size():
		for index in MIX[kind]:
			assault.spawn_enemy(Vector3(index%16-8,2,43+kind),kind)
	_check(assault.enemies.size() == 120, "populated world")
	_measure(game,branches,assault.enemies.size())
	print("ASTER FIXTURES %d/%d partial=%s initial=%d final=%d" % [
		_checks-_failures,_checks,partial,initial,cycle._fixtures.size()])
	game.free()
	quit(int(_failures > 0))

func _measure(game: AsterOutpost, branches: Dictionary[int, Node3D], actors: int) -> void:
	var cycle := game.daylight
	var partial := cycle.has_method(&"add_fixtures")
	var bind := Callable(cycle,&"add_fixtures" if partial else &"bind_fixtures")
	for kind in branches:
		var branch := branches[kind]
		var target := branch if partial else game
		var previous := cycle._fixtures.duplicate()
		var added: Array[Light3D] = []
		for lamp: Light3D in branch.find_children("*","Light3D",true,false):
			if lamp.has_meta(&"night_energy"):
				added.append(lamp)
				previous.erase(lamp)
		# Installed branches have no moon bounce or dust shafts. Recreate only
		# their pre-bind fixture state. Exclude reset and readback from timing.
		var samples := PackedInt64Array()
		for trial in range(TRIALS+3):
			cycle._fixtures.assign(previous)
			for lamp in added:
				lamp.hide()
				lamp.light_energy = float(lamp.get_meta(&"night_energy"))
				if lamp.has_meta(&"night_glass"):
					var glass := lamp.get_meta(&"night_glass") as StandardMaterial3D
					glass.emission_energy_multiplier = 1.0
			var start := Time.get_ticks_usec()
			bind.call(target)
			var duration := Time.get_ticks_usec()-start
			if trial >= 3:
				samples.append(duration)
		_compare(game,"replay "+String(branch.name))
		var sorted := samples.duplicate()
		sorted.sort()
		print("ASTER BIND COST ",JSON.stringify({"mode":"branch" if partial else "world",
			"actors":actors, "site":String(branch.name), "new_lights":added.size(),
			"median_us":sorted[TRIALS >> 1], "samples_us":samples}))

func _compare(game: AsterOutpost, label: String) -> void:
	var actual := _state(game.daylight)
	game.daylight.bind_fixtures(game)
	var reference := _state(game.daylight)
	_check(actual == reference,label+" matches full bind")

func _state(cycle: AsterDaylight) -> Dictionary:
	var lights := {}
	var shafts := {}
	for lamp in cycle._fixtures:
		var values := [lamp.visible,lamp.is_visible_in_tree(),lamp.light_energy,lamp.shadow_enabled]
		if lamp.has_meta(&"night_glass"):
			var glass := lamp.get_meta(&"night_glass") as StandardMaterial3D
			values.append(glass.emission_energy_multiplier)
		if lamp.has_meta(&"red_canyon_shaft"):
			var beam := lamp.get_meta(&"red_canyon_shaft") as MeshInstance3D
			values.append(beam.visible)
		lights[lamp] = values
	for shaft in cycle._shafts:
		shafts[shaft] = [shaft.get_shader_parameter(&"scattering"),shaft.get_shader_parameter(&"draw_distance")]
	_check(lights.size() == cycle._fixtures.size() and shafts.size() == cycle._shafts.size(), "no duplicates")
	var bounce := cycle._moon_bounce
	return {"lights":lights, "shafts":shafts, "bounce":[bounce,bounce.visible,bounce.light_energy] if bounce != null else []}

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL ",label)
