extends "res://tests/garrison_combat.gd"
# --headless --fixed-fps 60 --script tests/sv12_cadence.gd -- --automated
# --native-swarm --garrison --settings-file <test.cfg> [--sniper-post]
# As in G03 only the contact's movement is frozen. No timers are forced.

const SV := Catalog.Kind.SNIPER
const Cards := preload("res://scripts/codex_weapons.gd")
const GAP := 93  # ceil(60 / .65)
var _target := 0
var _ammo: AsterBallistics
var _guard: Dictionary


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--native-swarm" not in args or "--automated" not in args or "--garrison" not in args or "--settings-file" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	seed(71)
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	staff = game.garrison
	trial = game.assault.native_match
	if not staff or not trial or not trial.full_native or staff.active < 15:
		printerr("FAIL requires live native match and full posts")
		quit(2)
		return
	pool = trial.pool
	combat = staff.combat
	player = game.player
	_ammo = game.ballistics
	for node: Node in [game, game.assault, player, trial]:
		node.set_physics_process(false)
	for gun in player.emplacements:
		gun.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	game.daylight._storm_left = 0.
	game.daylight._storm_wait = 1000.
	game.daylight.set_clock(116., true)
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF, 71)
	trial._phase.seed = 71
	_guard = staff.roster[2]
	var post := "--sniper-post" in args
	_place(_guard, staff.points[2] if post else _sand(0,50), &"fire")
	_guard.braced = post
	var z := 108. if post else 66.
	player.global_position = _sand(-6,z-16.)
	player.eye.make_current()
	player.weapons.issue(SV)
	for i in 4:
		await physics_frame
	_target = _send(K.SUPER_TANK, _sand(0,z))
	_check(_target != 0 and _guard.weapon == &"sniper", "stationary native contact and post 2")
	if _target:
		player.eye.look_at(pool.track(_target)[0])
		for enhanced in [false, true]:
			if enhanced:
				_check(player.weapons.enhance(SV) and not player.weapons.enhance(SV), "heavy bullet once")
				Input.action_press(&"aim")
			_cards(enhanced)
			_operator(enhanced)
			_sentry(enhanced)
		_reload_trigger()
	Input.action_release(&"fire")
	Input.action_release(&"aim")
	_guard = {}
	combat = null
	pool = null
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("SV12 post=",post," checks=",checks," failures=",failures)
	quit(int(failures > 0 or checks < 30))


func _cards(enhanced: bool) -> void:
	var rows := Cards.stats({"kind": SV, "key": &"sniper"},player.weapons.active(),game.balance)
	var rack: String = game.hud._rack._readout(SV)
	_check(["Темп","0,65 выстр./с"] in rows and ["Урон/с до брони","94,25 ед." if enhanced else "81,25 ед."] in rows,
		"live codex rate and damage per second")
	_check(rack.contains("Урон 145" if enhanced else "Урон 125") and rack.contains("Пробитие 80" if enhanced else "Пробитие 68"),
		"live rack ammunition")


func _bullet(crew: bool, enhanced: bool) -> void:
	var b: AsterBallistics.Round = _ammo._rounds.back()
	_check(b.operator_id == &"sniper" and b.gauss and b.payload == AsterTurretTuning.Payload.PIERCING and
		b.speed == 365. and b.remaining == 242.5 and b.crew == crew and b.source == (_guard.body if crew else player) and
		b.enhanced == enhanced and b.damage == (145. if enhanced else 125.) and b.penetration == (80. if enhanced else 68.) and
		_ammo._cases.is_empty(), "SV-12 round, source and no brass, crew=%s heavy=%s" % [crew, enhanced])


func _operator(enhanced: bool) -> void:
	var audio := player.weapon_audio
	audio.stop_all()
	var opened: int = audio.metrics.cues.get(&"bolt_open",0)
	var closed: int = audio.metrics.cues.get(&"bolt",0)
	var events: int = audio.shot_stats[&"sniper"].events
	var magazine := player.magazine
	var hp := pool.health(_target)
	var ticks := PackedInt32Array()
	var early := 303 if enhanced else 302
	for i in 404:
		# Held for longer than a full cycle, re-pressed, then an early
		# press held across readiness. Only the next fresh pull may fire.
		if i < 112 or i in [113,211,early,early+2] or (i >= 146 and i < 210):
			Input.action_press(&"fire")
		else:
			Input.action_release(&"fire")
		var n := _ammo._rounds.size()
		player._physics_process(DT)
		if _ammo._rounds.size() != n:
			_check(_ammo._rounds.size() == n+1, "one projectile per pull")
			ticks.append(i)
			_bullet(false,enhanced)
		if i in [28,29,46,47,91]:
			_check(audio.metrics.cues.get(&"bolt_open",0) == opened + int(i >= 29) and
				audio.metrics.cues.get(&"bolt",0) == closed + int(i >= 47), "single bolt cues at tick %d" % i)
		if i == 43:
			_check(player.scoped() == enhanced, "F1 hip and 8x optic")
			_check(player.motion.action.x > .7 and player.motion.action.y > .8, "authored bolt back")
		if i == 91:
			_check(player.motion._clip == player.motion._library.get_animation(&"shots") and
				player.motion._time >= 58. / 30. and player.motion.action.length() < .001, "F1 reaches the last source frame")
		_ammo.tick(DT)
	print("SV12 player heavy=",enhanced," ticks=",ticks)
	_check(ticks == PackedInt32Array([0,113,211,early+2]), "hold, re-press, early hold, full manual cycle")
	_check(player.magazine == magazine-4 and audio.shot_stats[&"sniper"].events == events+4 and
		pool.health(_target) < hp, "player magazine, reports and live impacts")


func _sentry(enhanced: bool) -> void:
	var events: int = game.turret_audio.metrics.totals.get(&"guard_events",0)
	var started: int = game.turret_audio.metrics.totals.get(&"guard_started",0)
	var magazine: int = _guard.magazine
	var hp := pool.health(_target)
	var ticks := PackedInt32Array()
	for i in 400:
		var n := _ammo._rounds.size()
		_steps(1)
		if _ammo._rounds.size() != n:
			_check(_guard.shot and _guard.target == _target and _ammo._rounds.size() == n+1, "native lock and single shot")
			ticks.append(i)
			_bullet(true,enhanced)
		_ammo.tick(DT)
		if ticks.size() >= 4 and i >= ticks[3]+8:
			break
	print("SV12 guard heavy=",enhanced," ticks=",ticks, " blocked=",combat.blocked,
		" voice starts=",game.turret_audio.metrics.totals.get(&"guard_started",0)-started)
	_check(ticks.size() == 4 and ticks[1]-ticks[0] == GAP and ticks[2]-ticks[1] == GAP and ticks[3]-ticks[2] == GAP,
		"guard repeats only after each 93-tick cycle")
	_check(_guard.magazine == magazine-4 and game.turret_audio.metrics.totals.get(&"guard_events",0) == events+4 and
		pool.health(_target) < hp, "guard magazine, spatial requests and live impacts")


func _reload_trigger() -> void:
	# Two remaining rounds. Hold from the last shot past seating and
	# re-press on tick 248. The full magazine must survive the hold.
	_check(player.magazine == 2, "two remaining rounds")
	var reserve := player.reserve
	var ticks := PackedInt32Array()
	for i in 250:
		if i == 0 or (i >= 93 and i < 247) or i == 248:
			Input.action_press(&"fire")
		else:
			Input.action_release(&"fire")
		var n := _ammo._rounds.size()
		player._physics_process(DT)
		if _ammo._rounds.size() > n:
			ticks.append(i)
			_bullet(false,true)
		if i == 239:
			_check(player.magazine == 0 and player.reserve == reserve and player.reload_left > 0., "no early debit")
		if i == 240:
			_check(player.magazine == 10 and player.reserve == reserve-10 and player.reload_left == 0., "2.45 s to seat")
		_ammo.tick(DT)
	print("SV12 reload ticks=",ticks)
	_check(ticks == PackedInt32Array([0,93,248]) and player.magazine == 9, "no automatic shot on reload")
