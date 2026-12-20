extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")
const Kind = AsterBug.Kind
var game: Node
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-rewards-%d.cfg" % OS.get_process_id())
	game = GAME.instantiate()
	root.add_child(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var hud: AsterHUD = game.hud
	var gun: AsterTurret = game.turrets[0]
	var milestones := {9: Vector2i(202,54), 10: Vector2i(325,160), 11: Vector2i(347,166), 20: Vector2i(650,320)}
	for kill in range(1,301):
		var kind := Kind.GROUND if kill <= 200 else (Kind.SHOOTER if kill <= 260 else Kind.FLYER)
		game.assault.bug_defeated.emit(Vector3.ZERO,kind,gun)
		if milestones.has(kill):
			_check(game.kills == kill and _total() == milestones[kill], "reward %d" % kill)
			_check(hud._bonus_points == Vector2i(100,100) * floori(kill / 10.0), "HUD %d" % kill)
	if game.kills == 300:
		_check(_total() == Vector2i(10650,5040) and hud._bonus_kills == 300
			and "+3000 БО" in hud._bonus_line.text and "+3000 КО" in hud._bonus_line.text, "simultaneous awards")
	_check("Т-1" in hud._kill_rows[0].text, "turret attribution")
	var before := _total()
	hud._bonus_left = 0.0
	for kill in 10:
		game.assault.bug_defeated.emit(Vector3.ZERO,Kind.GROUND,game.player)
	_check(_total() - before == Vector2i(437,190) and hud._bonus_points == Vector2i(100,100)
		and hud._kill_reward == Vector2i(337,90), "rifle fractions and a separate fixed bonus")
	_verify_table(gun)
	print("ASTER rewards kills=",game.kills," balance=",_total()," failures=",failures)
	game.free()
	await process_frame
	quit(int(failures != 0))

func _verify_table(gun: AsterTurret) -> void:
	var table := FileAccess.open("res://tests/canyon_rewards.txt", FileAccess.READ)
	table.get_csv_line()
	var count := 0
	while not table.eof_reached():
		var row := table.get_csv_line()
		if row.size() < 13:
			continue
		count += 1
		game.combat_points = 0
		game.command_points = 0
		game.kills = 0
		game._reward_remainder = Vector2i.ZERO
		game.economy_tuning = AsterEconomyTuning.new(game.balance)
		for currency in 2:
			for rank in 5:
				if game.economy_tuning.income_bonus(currency) >= int(row[5 + currency]):
					break
				game.economy_tuning.apply_upgrade(currency)
		var source: Node3D = game.player if row[1] == "player" else gun
		for i in int(row[2]):
			game.assault.bug_defeated.emit(Vector3.ZERO, Kind[row[0].to_upper()], source)
		_check(_total() == Vector2i(int(row[9]), int(row[10])) and game._reward_remainder == Vector2i(int(row[11]), int(row[12])), "QA row %d" % count)
	_check(count == 378, "all income fixtures")
	print("CANYON wallet rows=", count)

func _total() -> Vector2i:
	return Vector2i(game.combat_points, game.command_points)

func _check(passed: bool, label: String) -> void:
	if not passed:
		printerr("FAIL ",label)
		failures += 1
