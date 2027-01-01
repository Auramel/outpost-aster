extends SceneTree
# --headless --fixed-fps 60 --script res://tests/automatic_reload.gd -- --automated

const Catalog := preload("res://scripts/weapon_tuning.gd")
const Config := preload("res://scripts/operator_config.gd")
const HMG := preload("res://scripts/manual_hmg.gd")
const DT := 1. / 60.
var game: Node
var player: AsterPlayer
var failures := 0
var checks := 0

func _initialize() -> void:
	RenderingServer.render_loop_enabled = false
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player.set_physics_process(false)
	player._native_mouse = false
	for mount in player.emplacements:
		mount.set_physics_process(false)
	await physics_frame
	await physics_frame
	_check(Vector2i(player.magazine, player.reserve) == Vector2i(150, 750), "A-02 issued")
	_check(player.emplacements.size() == 4 and Config.HMG_RATE == 13. and Config.HMG_DAMAGE == 28., "KP-12 profile")
	for mount in player.emplacements:
		_check(mount.rounds == 1000 and mount.reserve == 10000 and mount.reload_left == 0., "KP-12 issued")
	for kind in 5:
		if kind != 0:
			var before: int = game.warehouse.stock(Catalog.caliber(kind))
			player.weapons.issue(kind)
			if kind == Catalog.Kind.LMG:
				_check(is_equal_approx(Catalog.reload_duration(kind,game.balance,true),9.) and
					is_equal_approx(Catalog.reload_duration(kind,game.balance),331./30.),"M-75 retained and empty clip durations")
				_check(player.magazine == 500 and player.reserve == 2500 and before - game.warehouse.stock(Catalog.caliber(kind)) == 3000, "M-75 exact issue")
		await _personal(kind)
		await physics_frame
	_depot()
	await physics_frame
	_mounted(player.emplacements[0] as HMG)
	print("Automatic reload checks ", checks, " failures ", failures)
	Input.action_release(&"fire")
	Input.action_release(&"reload")
	game.free()
	# Leave the audio server time to release the last burst on fast headless runs.
	for frame in 10:
		await process_frame
		OS.delay_msec(20)
	quit(1 if failures else 0)

func _personal(kind: int) -> void:
	var id: StringName = Catalog.IDS[kind]
	var count := Catalog.PELLETS if kind == Catalog.Kind.SHOTGUN else 1
	var capacity := player.magazine_capacity()
	var stock: int = game.warehouse.stock(player.weapons.ammo_kind())
	var tube := kind == Catalog.Kind.LAUNCHER
	if tube:
		_check(capacity == 1, "RG-4 holds one rocket")
	for supply: int in [player.reserve_capacity(), 2, 0]:
		var tag := "%s reserve %d" % [id, supply]
		player.weapon_audio.stop_all()
		player.magazine = 1
		player.reserve = supply
		player._shot_timer = 0.
		var old: int = game.ballistics._rounds.size()
		var attacks: int = player.weapon_audio.shot_stats[id].events
		player.fire_rifle()
		_check(player.magazine == 0 and player.reserve == supply and game.ballistics._rounds.size() == old + count, "last shot " + tag)
		_check(player.weapon_audio.shot_stats[id].events == attacks + 1, "one report " + tag)
		var left := player.reload_left
		_check((left > 0.) == (supply > 0), "immediate reload " + tag)
		player.reload_rifle()
		_check(player.reload_left == left and player.reserve == supply, "R same tick " + tag)
		if supply == 0:
			var dry: int = player.weapon_audio.metrics.cues.get(&"empty", 0)
			for i in 4:
				player._shot_timer = 0.
				player.fire_rifle()
			_check(player.reload_left == 0. and player.weapon_audio.metrics.cues.get(&"empty", 0) == dry + 1, "dry latch " + tag)
			continue
		player._advance_reload(left * .5)
		_check(player.reserve == supply and player.magazine == 0, "no early debit " + tag)
		player.reload_rifle()
		_check(is_equal_approx(player.reload_left, left * .5), "no restart " + tag)
		if supply == 2:
			# The normal input path both seats the magazine and resumes held fire.
			Input.action_press(&"fire")
			player._shot_timer = 0.
			player._advance_reload(player.reload_left - .5 * DT)
			player._physics_process(DT)
			Input.action_release(&"fire")
			var fired_again: bool = game.ballistics._rounds.size() == old + 2 * count
			if tube:
				# The second launch immediately starts another rocket reload.
				_check(fired_again and player.magazine == 0 and player.reserve == 1 and player.reload_left > 0., "held " + tag)
				player._advance_reload(player.reload_left)
				_check(player.magazine == 1 and player.reserve == 0, "last spare seated")
			else:
				_check(fired_again and player.magazine == 1 and player.reserve == 0, "held " + tag)
		else:
			player._advance_reload(player.reload_left)
			_check(player.magazine == capacity and player.reserve == supply - capacity, "released " + tag)
	player.weapon_audio.release_trigger()
	player.magazine = 1
	player.reserve = 2
	player._shot_timer = 0.
	await process_frame
	Input.action_press(&"reload")
	Input.action_press(&"fire")
	await physics_frame
	player._physics_process(DT)
	Input.action_release(&"fire")
	Input.action_release(&"reload")
	if tube:
		_check(player.magazine == 0 and player.reserve == 2 and player.reload_left > 0., "full tube fires once on simultaneous R")
		player._advance_reload(player.reload_left)
		_check(player.magazine == 1 and player.reserve == 1, "one rocket seated")
	else:
		_check(player.magazine == 1 and player.reserve == 2 and player.reload_left > 0., "R takes priority over simultaneous trigger " + str(id))
		player._advance_reload(player.reload_left)
		_check(player.magazine == 3 and player.reserve == 0, "one early reload " + str(id))
	_check(game.warehouse.stock(player.weapons.ammo_kind()) == stock, "no warehouse fallback " + str(id))
	player.magazine = 1
	player.reserve = 3
	player._shot_timer = 0.
	player._set_stance(false, true)
	Input.action_press(&"aim")
	player.bipod.active = kind in [Catalog.Kind.SNIPER, Catalog.Kind.LMG]
	var braced := player.bipod.active
	var kick := player._view_kick
	player.fire_rifle()
	_check(player.reload_left > 0. and player.bipod.active == braced and (not braced or player._view_kick == kick), "bipod " + str(id))
	Input.action_release(&"aim")
	player._set_stance(false)
	player.set_tool(2)
	_check(player.reload_left == 0. and player.magazine == 0 and player.reserve == 3, "interrupt " + str(id))
	player.set_tool(1)

func _depot() -> void:
	var ammo := player.weapons.ammo_kind()
	var before: int = game.warehouse.stock(ammo)
	player.global_position = game.to_global(AsterRedCanyonDepot.ISSUE_ZONE.get_center())
	player.velocity = Vector3.ZERO
	player.magazine = 0
	player.reserve = 0
	player._physics_process(DT)
	_check(player.reserve == player.reserve_capacity() and player.reload_left > 0., "depot resumes empty gun")
	_check(game.warehouse.stock(ammo) + player.reserve == before, "depot debit")
	player.damage(100000., INF)
	_check(not player.alive and player.reload_left == 0. and player.magazine == 0, "death cancels personal reload")
	player.respawn(game.SPAWN)

func _mounted(gun: HMG) -> void:
	player.global_position = gun.to_global(Vector3(0, .014, 1.65))
	if not gun.board():
		_check(false, "board")
		return
	gun.look(Vector2(0, 130), player.sensitivity)
	var stock: int = game.warehouse.stock(gun.AMMO)
	var shake := AsterSettings.barrage_shake
	AsterSettings.barrage_shake = 1.
	var bore := gun.gun.global_transform
	_check(gun.trigger(true), "KP-12 live")
	_check(gun._flash.mesh == gun.Burst.select(gun._barrel.variant, true), "KP-12 heavy muzzle flash")
	gun._physics_process(.02)
	_check((gun.gun.transform * gun.PIVOT).z > .015 and gun.camera.rotation.x > .004
		and gun._flash.global_position.is_equal_approx(gun._sleeve.to_global(gun.MUZZLE)), "receiver kick and muzzle alignment")
	gun._physics_process(.03)
	_check(not gun._flash.visible and gun._sleeve.position.z > .02 and gun.belt.position.length() > .005, "recovery separate from flash")
	_check(absf(gun.camera.v_offset) > .00001, "damped return")
	AsterSettings.barrage_shake = 0.
	gun._physics_process(.01)
	_check(gun.camera.h_offset == 0. and gun.camera.v_offset == 0. and gun.camera.rotation.is_zero_approx(), "shake disabled")
	AsterSettings.barrage_shake = shake
	gun._physics_process(.15)
	_check(gun.gun.global_transform.is_equal_approx(bore) and gun._sleeve.position.z == 0. and gun.belt.position.is_zero_approx(), "mechanism returns")
	var initial: int = gun.rounds
	gun._timer = 0.
	for frame in 60:
		gun.trigger(true)
		gun._physics_process(DT)
	gun.trigger(false)
	_check(initial - gun.rounds == 13, "13 shots in one second")
	for supply: int in [10000, 7, 0]:
		gun.rounds = 1
		gun.reserve = supply
		gun._timer = 0.
		_check(gun.trigger(true), "KP-12 final shot %d" % supply)
		gun.trigger(false)
		_check((gun.reload_left > 0.) == (supply > 0) and gun.reserve + gun._pending == supply, "pending conservation")
		if supply > 0:
			_check(gun.load_from_stock() == 0 and not gun.trigger(true), "R and trigger during reload")
			if supply == 7:
				gun.leave()
			gun._physics_process(Config.HMG_RELOAD)
			_check(gun.rounds == mini(supply, 1000) and gun.reserve + gun.rounds == supply and gun._pending == 0, "one belt seated")
			if supply == 7:
				_check(gun.board() and gun.rounds == 7 and gun.reserve == 0, "re-entry without issue")
			else:
				_check(gun.trigger(true) and gun.rounds == 999, "held trigger resumes")
				gun.trigger(false)
	_check(game.warehouse.stock(gun.AMMO) == stock, "no automatic T-1 draw")
	gun._physics_process(.2)
	for i in 5:
		_check(not gun.trigger(true) and gun.reload_left == 0., "no dry reload loop")
	_check(gun.start_drone_reload(23) == 23 and gun._pending == 23 and gun.reserve == 0, "occupied delivery resumes")
	_check(gun.start_drone_reload(10001) == 10000 and gun._pending == 23 and gun.reserve == 10000, "cap while loading")
	player.damage(100000., INF)
	gun._physics_process(Config.HMG_RELOAD)
	_check(not gun.occupied and gun.rounds == 23 and gun.reserve == 10000, "mount keeps its ammunition after death")
	gun.rounds = 0
	gun.reserve = 0
	_check(gun.start_drone_reload(16) == 16 and gun.reload_left == 0. and gun.reserve == 16, "unattended delivery")
	_check(game.warehouse.stock(gun.AMMO) == stock, "automatic supply never bypasses courier")
