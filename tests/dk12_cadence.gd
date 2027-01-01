extends SceneTree
# --headless --max-fps 60 --script tests/dk12_cadence.gd -- --automated
# --native-swarm --no-garrison --settings-file <test.cfg>
# Use real time for the audio mixer. Only target movement is frozen.

const Catalog := preload("res://scripts/weapon_tuning.gd")
const Cards := preload("res://scripts/codex_weapons.gd")
const DK := Catalog.Kind.SHOTGUN
const DT := 1. / 60.
const GAP := 15
const LOAD := 132

var game: Node
var player: AsterPlayer
var ammo: AsterBallistics
var pool: AsterSwarmMarch
var target: int
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--native-swarm" not in args or "--settings-file" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	seed(71)
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	ammo = game.ballistics
	var trial: Node = game.assault.native_match
	if not trial or not trial.full_native:
		quit(2)
		return
	for node: Node in [game, game.assault, player, trial]:
		node.set_physics_process(false)
	for gun in player.emplacements:
		gun.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	game.daylight._storm_left = 0.
	game.daylight._storm_wait = 1000.
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF, 71)
	player.eye.make_current()
	player._native_mouse = false
	player.global_position = Vector3(0., AsterTerrain.surface_height(0.,50.) + .04, 50.)
	player.weapons.issue(DK)
	for i in 4:
		await physics_frame
	var point := Vector3(0., AsterTerrain.surface_height(0.,58.) + .04, 58.)
	pool = trial.pool
	_check(trial.send_ground(AsterBug.Kind.SUPER_TANK, PackedVector3Array([point,point+Vector3.FORWARD]), 0, Vector2.ZERO, 1.), "armoured contact")
	pool.reindex()
	if not failures:
		target = pool.admissions()[0]
		for enhanced in [false, true]:
			if enhanced:
				_check(player.weapons.enhance(DK), "enhanced buckshot")
				Input.action_press(&"aim")
			_cards(enhanced)
			await _magazine(enhanced)
			if not enhanced:
				await _close_contact(trial)
	Input.action_release(&"fire")
	Input.action_release(&"aim")
	pool = null
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("DK12 checks=",checks," failures=",failures)
	quit(int(failures > 0 or checks < 80))


func _cards(enhanced: bool) -> void:
	var rows := Cards.stats({"kind": DK, "key": &"shotgun"}, player.weapons.active(), game.balance)
	var rack: String = game.hud._rack._readout(DK)
	_check(["Темп","4 выстр./с"] in rows and ["Дробин × урон","9 × 27" if enhanced else "9 × 24"] in rows and
		["Весь заряд","243 ед." if enhanced else "216 ед."] in rows and
		["Урон/с до брони","972 ед." if enhanced else "864 ед."] in rows, "codex")
	_check(rack.contains("Урон 27 × 9" if enhanced else "Урон 24 × 9") and
		rack.contains("Пробитие 9" if enhanced else "Пробитие 7"), "rack")


func _magazine(enhanced: bool) -> void:
	var damage := 27. if enhanced else 24.
	var penetration := 9. if enhanced else 7.
	var report: Dictionary = player.weapon_audio.shot_stats[&"shotgun"]
	var events: int = report.events
	var starts: int = report.started
	var stolen: int = report.stolen
	var reserve := player.reserve
	var ticks := PackedInt32Array()
	var expected := PackedInt32Array()
	var clip := player.motion._library.get_animation(&"shots")
	var hp := pool.health(target)
	var first_hit := 0.
	_check(player.magazine == 12, "loaded magazine")
	for i in 12:
		expected.append(i * GAP)
	Input.action_release(&"fire")
	for i in 24:
		player._physics_process(DT)
		ammo.tick(DT)
		await physics_frame
	player.eye.look_at(pool.track(target)[0])
	for i in 11 * GAP + LOAD + 1:
		# Held trigger at the hip, then fresh clicks through the sights.
		# Probe the interval with extra early clicks that must do nothing.
		if i <= 11 * GAP and (not enhanced or i % GAP in [0, 7, 13]):
			Input.action_press(&"fire")
		else:
			Input.action_release(&"fire")
		var n := ammo._rounds.size()
		var cases := ammo._cases.size()
		player._physics_process(DT)
		if ammo._rounds.size() != n:
			ticks.append(i)
			_check(ammo._rounds.size() == n+9 and ammo._cases.size() == cases+1, "one shell and nine pellets")
			for b: AsterBallistics.Round in ammo._rounds.slice(n):
				_check(b.operator_id == &"shotgun" and b.source == player and b.enhanced == enhanced and
					b.damage == damage and b.penetration == penetration and b.remaining == 44. and b.speed == 115., "pellet")
		if i == 2:
			_check(player.motion.action.x > .9, "bolt opens")
		if i == GAP:
			_check(player.motion._clip == clip and is_equal_approx(player.motion._time, .5)
				and player.motion.action.length() < .001, "last authored recoil key and closed bolt")
		if i == 11 * GAP + LOAD - 1:
			_check(player.magazine == 0 and player.reserve == reserve and player.reload_left > 0., "no early debit")
		ammo.tick(DT)
		if i == GAP-1:
			first_hit = hp - pool.health(target)
			_check(absf(first_hit - 9. * damage * AsterDamage.MIN_FRACTION) < .02, "nine impacts against heavy armour")
		await physics_frame
	print("DK12 enhanced=",enhanced," ticks=",ticks," first hit=",first_hit," events=",report.events-events," starts=",report.started-starts)
	_check(ticks == expected and player.magazine == 12 and player.reserve == reserve - 12 and
		player.reload_left == 0., "full magazine and 2.2 s reload")
	_check(report.events - events == 12 and report.started - starts == 12 and report.stolen == stolen, "one complete report per shell")


func _close_contact(trial: Node) -> void:
	var point := Vector3(0., AsterTerrain.surface_height(0.,54.) + .04, 54.)
	if not trial.send_ground(AsterBug.Kind.GROUND, PackedVector3Array([point,point+Vector3.FORWARD]), 0, Vector2.ZERO, 1.):
		_check(false, "close contact")
		return
	pool.reindex()
	var id := pool.admissions()[0]
	var hp := pool.health(id)
	Input.action_press(&"aim")
	for i in 24:
		player._physics_process(DT)
		ammo.tick(DT)
		await physics_frame
	player.eye.look_at(pool.track(id)[0])
	var kills: int = game.kills
	Input.action_press(&"fire")
	for i in GAP+1:
		player._physics_process(DT)
		ammo.tick(DT)
		Input.action_release(&"fire")
		await physics_frame
	print("DK12 4m ground hp=",hp," kills=",game.kills-kills)
	_check(hp == game.balance.ground_hp and game.kills == kills+1 and player.magazine == 11, "one standard shell at 4 m")
	player.reload_rifle()
	for i in LOAD:
		player._physics_process(DT)
		ammo.tick(DT)
		await physics_frame
