extends SceneTree

const Rating := AsterTurretTuning.Path.RANGE

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	await physics_frame
	var sky: AsterDaylight = game.daylight
	var balance: AsterBalance = game.balance
	var ground: AsterBug = game.assault.spawn_enemy(Vector3(0, 20, 72))
	var air: AsterBug = game.assault.spawn_enemy(Vector3(0, 28, 72), AsterBug.Kind.FLYER)
	var failed := false
	for time in [125., 425.]:
		for strength in [0., .5, 1.]:
			sky.storm_strength = strength
			sky.set_clock(time, true)
			var rows := []
			for id in AsterTurretTuning.Type.size():
				var tuning := AsterTurretTuning.new(balance, id)
				for rank in [0, tuning.level_cap(Rating)]:
					var rated := tuning.stat(Rating, rank)
					var detected := sky.turret_detection_range(rated)
					rows.append([id+1, rank, rated, detected])
					if detected <= 0. or detected > rated or tuning.stat(Rating, rank) != rated:
						failed = true
			print("DETECTION ", JSON.stringify({"time":time,"dust":strength,"ground":ground.player_sight_range(),"flyer":air.player_sight_range(),"turrets":rows}))
	var errors := await preload("res://tests/match_teardown.gd").finish(self, game)
	quit(int(failed or errors > 0))
