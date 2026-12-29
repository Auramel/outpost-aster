extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")
const Kind = AsterBug.Kind
const Fauna = preload("res://scripts/codex_fauna.gd")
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
	var milestones := {9: 256, 10: 485, 11: 513, 20: 970}
	for kill in range(1,301):
		var kind := Kind.GROUND if kill <= 200 else (Kind.SHOOTER if kill <= 260 else Kind.FLYER)
		game.assault.bug_defeated.emit(Vector3.ZERO,kind,gun)
		if milestones.has(kill):
			_check(game.kills == kill and _total() == milestones[kill], "reward %d" % kill)
			_check(hud._bonus_points == 200 * floori(kill / 10.0), "HUD %d" % kill)
	if game.kills == 300:
		_check(_total() == 15690 and hud._bonus_kills == 300
			and "+6000 БО" in hud._bonus_line.text, "simultaneous awards")
	_check("Т-1" in hud._kill_rows[0].text, "turret attribution")
	var before := _total()
	hud._bonus_left = 0.0
	for kill in 10:
		game.assault.bug_defeated.emit(Vector3.ZERO,Kind.GROUND,game.player)
	_check(_total() - before == 627 and hud._bonus_points == 200
		and hud._kill_reward == 427, "rifle fractions and a separate fixed bonus")
	_check(game._reward_remainder == 200 and game.last_kill_income == 243, "shared carry and fixed milestone")
	# The two fractional BO components of this kill reach the next whole point together.
	game.combat_points = 0
	game.kills = 0
	game._reward_remainder = 0
	game.assault.bug_defeated.emit(Vector3.ZERO, Kind.FLYER, game.player)
	_check(_total() == 45 and game._reward_remainder == 0, "33.75 + 11.25 paid without rounding twice")
	_verify_table(gun)
	print("ASTER rewards kills=",game.kills," balance=",_total()," failures=",failures)
	game.free()
	await process_frame
	quit(int(failures != 0))

func _verify_table(gun: AsterTurret) -> void:
	var table := FileAccess.open("res://tests/canyon_rewards.txt", FileAccess.READ)
	table.get_csv_line()
	var count := 0
	var cards := Fauna.entries(game.balance)
	var checked := {}
	while not table.eof_reached():
		var row := table.get_csv_line()
		if row.size() < 10:
			continue
		count += 1
		game.combat_points = 0
		game.kills = 0
		game._reward_remainder = 0
		game.economy_tuning = AsterEconomyTuning.new(game.balance)
		for path in AsterEconomyTuning.Path.values():
			for rank in 5:
				if game.economy_tuning.income_bonus(path) >= int(row[5 + path]):
					break
				game.economy_tuning.apply_upgrade(path)
		var kind: int = Kind[row[0].to_upper()]
		if not checked.has(kind):
			var base := (int(row[3]) + int(row[4])) * 1.5
			_check(["Базовая награда", "%s БО" % AsterUI.amount(base)] in cards[kind].stats, "codex bounty " + row[0])
			checked[kind] = true
		var source: Node3D = game.player if row[1] == "player" else gun
		for i in int(row[2]):
			game.assault.bug_defeated.emit(Vector3.ZERO, kind, source)
		_check(_total() == int(row[8]) and game._reward_remainder == int(row[9]), "QA row %d" % count)
	_verify_anubis(gun,cards,checked)
	_check(checked.size() == Kind.size(), "all codex bounties verified")
	_check(count == 378, "all income fixtures")
	print("CANYON wallet rows=", count)

func _verify_anubis(gun: AsterTurret, cards: Array, checked: Dictionary) -> void:
	# The original CSV predates these four species. Expected BO per turret kill
	# from PROGRESSION.md at ranks 0, 1 and 5, before any ten-kill bonuses.
	const PAYOUTS := {
		Kind.REAPER: [123.,133.35,195.],
		Kind.STARBREAKER: [172.5,187.425,274.5],
		Kind.THUNDERWING: [136.5,147.225,214.5],
		Kind.STORMCALLER: [112.5,121.725,177.75],
	}
	const RANKS := [0,1,5]
	var cases := 0
	for kind in PAYOUTS:
		var income: Array = PAYOUTS[kind]
		var species: String = Kind.keys()[kind]
		_check(["Базовая награда", "%s БО" % AsterUI.amount(income[0])] in cards[kind].stats, "codex bounty " + species)
		checked[kind] = true
		for tier in RANKS.size():
			game.economy_tuning = AsterEconomyTuning.new(game.balance)
			for path in AsterEconomyTuning.Path.values():
				for rank in RANKS[tier]:
					_check(game.economy_tuning.apply_upgrade(path), "income upgrade " + species)
			for source in [gun,game.player]:
				game.combat_points = 0
				game.kills = 0
				game._reward_remainder = 0
				# Convert once to integer 1/400 BO units, then compare cumulative payouts.
				var units := roundi(income[tier] * (600. if source == game.player else 400.))
				for n in range(1,21):
					game.assault.bug_defeated.emit(Vector3.ZERO,kind,source)
					if n in [1,2,9,10,11,17,20]:
						var total: int = n * units + floori(n / 10.) * 200 * 400
						_check(_total() * 400 + game._reward_remainder == total
							and game._reward_remainder >= 0 and game._reward_remainder < 400,
							"%s rank %d player=%s kills=%d" % [species,RANKS[tier],source == game.player,n])
						cases += 1
	_check(cases == 168, "all additional income fixtures")
	print("ANUBIS wallet checks=", cases)

func _total() -> int:
	return game.combat_points

func _check(passed: bool, label: String) -> void:
	if not passed:
		printerr("FAIL ",label)
		failures += 1
