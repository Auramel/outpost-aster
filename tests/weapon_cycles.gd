extends SceneTree

# --fixed-fps 30 / 60 / 120 for the four-gun run. Use --hd or --wide for
# the console only, or --mix with CoreAudio and no fixed FPS for the mix.
const GAME := preload("res://scenes/outpost.tscn")
const Type = AsterTurretTuning.Type
const Path = AsterTurretTuning.Path
const Support = AsterTurretTuning.SupportPath
const Reload := [30, 28, 26, 24, 22, 20]
const Prices := [300, 750, 1500, 3000, 6000]
const Times := [2, 3, 5, 7, 10]
const Rates := [12.0, 15.6, 21.0, 28.2, 37.2, 48.0]
var game: Node
var failures := 0
var checks := 0
var taps: Dictionary[StringName, AudioEffectCapture] = {}

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	seed(723)
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-weapons-%d.cfg" % OS.get_process_id())
	var args := OS.get_cmdline_user_args()
	var console := "--hd" in args or "--wide" in args
	if console:
		var size := Vector2i(1920, 1080) if "--hd" in args else Vector2i(3440, 1440)
		await create_timer(.65).timeout
		if DisplayServer.get_name() == "headless":
			root.size = size
		else:
			await AsterDisplay.apply(root, AsterDisplay.Mode.WINDOWED if size.x == 1920 else AsterDisplay.Mode.BORDERLESS, size)
		await create_timer(.35).timeout
		_check(root.size == size, "reference viewport " + str(size))
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([0, 0, 4, 0])
	game.balance.first_storm_delay = Vector2(10000, 10000)
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	for tick in 6:
		await physics_frame
	if "--fly-through" in args:
		await _fly_through()
	elif console:
		await _console()
	else:
		await _sustained_fire("--mix" in args)
	current_scene = null
	game.free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER WEAPON CYCLES ", checks, " checks, failures=", failures)
	quit(int(failures > 0))

func _console() -> void:
	var station: Node3D = game.terminals[AsterTuningPanel.Page.ARMORY]
	var spot := station.global_position + station.global_basis.z * 1.85
	spot.y = AsterCommandLift.FLOOR_Y + .08
	game.player.global_position = spot
	game.player.velocity = Vector3.ZERO
	for tick in 6:
		await physics_frame
	game.set_tuning(true)
	game.set_physics_process(false)
	game.combat_points = 40000
	var tuning: AsterTurretTuning = game.turret_tunings[Type.DREADNOUGHT]
	var panel: AsterTuningPanel = game.hud._tuning
	panel.select_armory(Type.DREADNOUGHT)
	for frame in 4:
		await process_frame
	var card := panel.card_for(tuning, Support.RELOAD)
	_check(panel.visible and panel._cards.size() == 4 and card != null, "T5 four shared upgrades")
	if card == null:
		return
	var initial := card.get_global_rect()
	var args := OS.get_cmdline_user_args()
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var folder := args[args.find("--capture-dir") + 1]
		root.get_texture().get_image().save_png(folder.path_join("T5-%d.png" % root.size.x))
	_check(card.caption.text == "Перезарядка (с)" and panel._scroll.get_global_rect().grow(1.0).encloses(initial), "visible reload card")
	for rank in range(Reload.size()):
		panel.refresh()
		var labels := card.readout
		var next := str(Reload[rank + 1]) if rank < 5 else "—"
		_check(labels[0].text == str(Reload[rank]) and labels[1].text == next and labels[2].text == "20"
			and card.get_global_rect().is_equal_approx(initial), "current, next, maximum at rank " + str(rank))
		if rank == 5:
			break
		var funds: int = game.combat_points
		card.button.pressed.emit()
		_check(game.combat_points == funds - Prices[rank] + 1 and tuning.remaining(Support.RELOAD) == Times[rank]
			and not game.purchase_tuning(tuning, Support.RELOAD), "one purchase at standard battery price")
		tuning.advance_upgrades(Times[rank] - .1)
		panel.refresh()
		await process_frame
		_check(card.button.disabled and tuning.stat(Support.RELOAD) == Reload[rank]
			and card.get_global_rect().is_equal_approx(initial), "pending rank keeps old cooldown and layout")
		tuning.advance_upgrades(.11)
		panel.refresh()
		await process_frame
		_check(tuning.stat(Support.RELOAD) == Reload[rank + 1], "completed reload rank")
	_check(card.button.disabled and not game.purchase_tuning(tuning, Support.RELOAD), "sixth purchase blocked")
	var prior: int = game.combat_points
	panel.select_armory(AsterTuningPanel.AMMO_TAB, AsterTuningPanel.AmmoTab.TURRETS)
	for frame in 4:
		await process_frame
	var technology := panel.card_for(tuning, Support.SPECIAL_AMMO)
	_check(technology != null and technology.caption.text.ends_with("Осколочно-фугасные снаряды")
		and panel._scroll.get_global_rect().grow(1.0).encloses(technology.get_global_rect())
		and technology.button.text == "Приобрести · 10 000 БО", "HE module available instead of salvos")
	technology.button.pressed.emit()
	_check(game.combat_points == prior - 10000 + 1 and tuning.remaining(Support.SPECIAL_AMMO) == 15.0
		and tuning.damage() == 440.0 and is_equal_approx(tuning.stat(Support.BLAST_RADIUS), 5.6)
		and not game.purchase_tuning(tuning, Support.SPECIAL_AMMO), "HE only charges once and waits for installation")
	tuning.advance_upgrades(15.01)
	panel.refresh()
	_check(tuning.damage() == 660.0 and is_equal_approx(tuning.stat(Support.BLAST_RADIUS), 8.4)
		and technology.button.disabled and not game.purchase_tuning(tuning, Support.SPECIAL_AMMO), "HE boosts radius and damage")
	panel.select_armory(Type.DREADNOUGHT)
	var range_card := panel.card_for(tuning, Support.BLAST_RADIUS)
	_check(range_card.readout[0].text == "8,4" and range_card.readout[2].text == "13,5", "radius values update on HE installation")
	for rank in 5:
		tuning.apply_upgrade(Support.BLAST_RADIUS)
	panel.refresh()
	var radius := panel.card_for(tuning, Support.BLAST_RADIUS)
	_check(is_equal_approx(tuning.stat(Support.BLAST_RADIUS), 13.5) and radius.readout[0].text == "13,5", "HE stacks with radius ranks in the console")
	print("ASTER T5 RELOAD viewport=", root.size, " card=", initial, " rank=", tuning.upgrade_level(Support.RELOAD))
	var ammo_card := panel.card_for(tuning, Support.CAPACITY)
	_check(ammo_card.caption.text == "Боезапас (снарядов)" and ammo_card.readout[0].text == "6" and ammo_card.readout[2].text == "16", "own T5 magazine branch")
	var battery: AsterDreadnoughtBattery = game.barrage
	var tank: AsterBug = game.assault.spawn_enemy(Vector3(0, 0, 72), AsterBug.Kind.TANK)
	tank.set_physics_process(false)
	for index in [1, 2]:
		var site: AsterTurretSite = game.get_node("DREADNOUGHT_%02d" % index)
		site.begin()
		site.repair(game.balance.construction_work[site.type])
		var mount := site.dreadnought
		tank.global_position = Vector3(-12 if index == 1 else 22, 0, 72)
		var start: int = game.ballistics._rounds.size()
		for tick in 160:
			battery.tick(1.0 / 60.0, [tank])
			if mount.shots_fired > 0:
				break
		_check(mount.tuning == tuning and mount.cooldown == 20.0 and mount.rounds == 5
			and game.ballistics._rounds.size() == start + 1, "one shell and independent reload on mount " + str(index))
		var shot: AsterBallistics.Round = game.ballistics._rounds.back()
		_check(shot.payload == AsterTurretTuning.Payload.HIGH_EXPLOSIVE and shot.damage == 660.0
			and is_equal_approx(shot.blast_radius, 13.5) and shot.penetration == 30.0, "HE values reach the projectile")
	_check(game.dreadnoughts[0].cooldown < game.dreadnoughts[1].cooldown, "second gun starts during first cooldown")
	var first: AsterDreadnought = game.dreadnoughts[0]
	battery.tick(first.cooldown - .01, [])
	_check(not battery.can_engage(), "full tuned pause")
	battery.tick(.02, [])
	_check(battery.can_engage() and first.ready_to_fire() and not game.dreadnoughts[1].ready_to_fire(), "independent release at twenty seconds")

	for rank in 5:
		var price_before: int = game.combat_points
		ammo_card.button.pressed.emit()
		_check(tuning.remaining(Support.CAPACITY) == Times[rank] and game.combat_points == price_before - Prices[rank] + 1,
			"paid magazine installation " + str(rank + 1))
		tuning.advance_upgrades(Times[rank] + .01)
		panel.refresh()
	_check(first.capacity() == 16 and game.dreadnoughts[1].capacity() == 16 and first.rounds == 5 and game.dreadnoughts[1].rounds == 5
		and ammo_card.button.disabled and ammo_card.readout[0].text == "16", "shared capacity without a free refill")
	game.set_tuning(false)

func _fly_through() -> void:
	game.set_physics_process(false)
	var mount: AsterTurret = game.turrets[0]
	var pivot := mount._head.global_position
	var aim := Vector3(0, .08, 1).normalized()
	var near: AsterBug = game.assault.spawn_enemy(pivot + aim * 54.0, AsterBug.Kind.FLYER)
	var far: AsterBug = game.assault.spawn_enemy(pivot + aim * 106.0, AsterBug.Kind.FLYER)
	for bug in [near, far]:
		bug.set_physics_process(false)
	var roster: Array[AsterBug] = game.assault.enemies
	var shots: AsterBallistics = game.ballistics
	for tick in 120:
		mount.tick(1.0 / 60.0, roster)
		if mount.shots_fired > 0:
			break
	_check(mount.target == near and shots._rounds.size() == 1, "T3 fired on the close flyer only")
	if shots._rounds.is_empty():
		return
	var bullet := shots._rounds[0]
	var direction := bullet.direction
	far.global_position += bullet.point_at(106.0 / bullet.speed) - far.hit_point()
	await physics_frame
	shots.tick(1.0 / 60.0)
	near.damage(near._organs[0].hp, Vector3.INF, Vector3.UP, INF, 0)
	var pitch := mount._elevation.rotation.x
	var hp := far.hp
	var clear := true
	var past := false
	for tick in 100:
		await physics_frame
		mount.tick(1.0 / 60.0, roster)
		clear = clear and mount.target == null and mount.shots_fired == 1 and is_equal_approx(mount._elevation.rotation.x, pitch)
		shots.tick(1.0 / 60.0)
		if not shots._rounds.is_empty() and bullet.traveled > 80.0:
			past = bullet.direction.y < direction.y and bullet.position == bullet.point_at(bullet.flight_age)
	_check(clear, "no tracking, downward pitch or fire at the falling body")
	_check(past and far.hp < hp and shots._rounds.is_empty(), "the original bullet passes the dead flyer, exceeds detection range and hits a second flyer")
	print("ASTER T3 line shots=", mount.shots_fired, " beyond_80m=", past, " damage=", hp - far.hp, " stopped=", clear)

func _stationary_target() -> AsterBug:
	var flyer: AsterBug = game.assault.spawn_enemy(Vector3(0, 36, 27), AsterBug.Kind.FLYER)
	flyer.set_physics_process(false)
	flyer.hp = 1000000.0
	for organ in flyer._organs:
		organ.max_hp = flyer.hp
		organ.hp = organ.max_hp
	return flyer

func _sustained_fire(mix: bool) -> void:
	var mounts: Array[AsterTurret] = game.turrets
	var tuning := mounts[0].tuning
	for rank in range(Rates.size()):
		if rank > 0:
			tuning.apply_upgrade(Path.RATE)
		_check(is_equal_approx(tuning.firing_rate(), Rates[rank]), "T3 rate rank " + str(rank))
	tuning.apply_upgrade(Path.SPECIAL_AMMO)
	_check(Engine.physics_ticks_per_second == 60 and mounts.size() == 4 and tuning.penetration() == 9.0
		and is_equal_approx(tuning.damage(), 7.0 / 1.5) and tuning.stat(Path.RANGE) == 64.0, "four FRAG mounts, stock range, damage and penetration")
	var flyer := _stationary_target()
	for tick in 100:
		await physics_frame
	var before := PackedInt32Array()
	var rounds := PackedInt32Array()
	for mount in mounts:
		_check(mount.shots_fired > 0 and mount.target == flyer and mount.capacity() == 1350, "all guns aligned " + mount.name)
		before.append(mount.shots_fired)
		rounds.append(mount.rounds)
	if mix:
		_start_mix()
	var tracers := 0
	var ticks := 180 if mix else 600
	var frames := Engine.get_process_frames()
	var rifle: int = game.player.magazine
	var ballistics: AsterBallistics = game.ballistics
	for tick in ticks:
		await physics_frame
		tracers = maxi(tracers, ballistics._tapered_mesh.visible_instance_count
			+ ballistics._ammo._tips[1].visible_instance_count)
		if mix and tick % 7 == 0:
			game.player.fire_rifle()
	var counts := PackedInt32Array()
	for index in range(mounts.size()):
		var mount := mounts[index]
		var count := mount.shots_fired - before[index]
		counts.append(count)
		_check(absi(count - roundi(48.0 * ticks / 60.0)) <= 1 and count == rounds[index] - mount.rounds, "T3 cadence and ammo " + mount.name)
	_check(tracers > 0 and flyer.hp < 1000000.0, "visible tracer instances and physical hits")
	print("ASTER T3 ticks=", ticks, " process_frames=", Engine.get_process_frames() - frames, " shots=", counts, " peak_tracers=", tracers)
	if mix:
		_end_mix(rifle - game.player.magazine)
		return
	var mount := mounts[0]
	flyer._organs[0].hp = 10.0
	flyer.damage(flyer._organs[0].hp, Vector3.INF, Vector3.UP, INF, 0)
	var stopped := mount.shots_fired
	for tick in 15:
		await physics_frame
	_check(flyer.hp == 0.0 and mount.shots_fired == stopped, "a lost wing kills the flyer and interrupts the burst")
	_stationary_target()
	for tick in 20:
		await physics_frame
	_check(mount.shots_fired > stopped and mount.shots_fired - stopped <= 17, "new target resumes fire without catch-up rounds")
	var stock: int = game.warehouse.stock(Type.DRAGONFLY)
	var payload: int = game.drone_tuning.payload_for(Type.DRAGONFLY)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_INHERIT
	var delivered := false
	var paused := false
	var resumed := false
	var previous := mount.shots_fired
	var remaining := mount.rounds
	for tick in 1800:
		await physics_frame
		if mount.reload_left > 0.0:
			if not delivered:
				delivered = true
				remaining = mount.rounds
				previous = mount.shots_fired
				paused = true
			paused = paused and mount.shots_fired == previous and mount.rounds == remaining
		elif delivered and mount.shots_fired > previous:
			resumed = mount.rounds + mount.shots_fired - previous == remaining + payload
			break
	_check(delivered and paused and resumed and stock - game.warehouse.stock(Type.DRAGONFLY) >= payload,
		"loader delivery suspends fire and restores exactly its payload")
	print("ASTER T3 loader delivered=", delivered, " paused=", paused, " resumed=", resumed, " payload=", payload)

func _start_mix() -> void:
	_check(AudioServer.get_driver_name() == "CoreAudio", "audio driver")
	for bus: StringName in [&"Weapon", &"Turrets", &"Master"]:
		var tap := AudioEffectCapture.new()
		tap.buffer_length = 8.0
		AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), tap)
		taps[bus] = tap

func _end_mix(shots: int) -> void:
	var rifle_events: int = game.player.weapon_audio.metrics.cues.get(&"shot", 0)
	_check(shots > 0 and shots == rifle_events, "manual shots audible on the Weapon bus")
	print("ASTER T3 mix rifle shots=", shots, " rifle cues=", rifle_events, " turret cues=", game.turret_audio.metrics.cues)
	for bus in taps:
		var tap := taps[bus]
		var slot := AudioServer.get_bus_index(bus)
		var frames := tap.get_buffer(tap.get_frames_available())
		AudioServer.remove_bus_effect(slot, AudioServer.get_bus_effect_count(slot) - 1)
		var energy := 0.0
		var peak := 0.0
		for frame in frames:
			energy += frame.length_squared()
			peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
		_check(not frames.is_empty() and tap.get_discarded_frames() == 0 and peak > .0001 and (bus != &"Master" or peak < 1.0), "capture " + bus)
		print("ASTER T3 mix ", bus, " frames=", frames.size(), " peak_dbfs=", linear_to_db(peak),
			" rms_dbfs=", linear_to_db(sqrt(energy / maxf(1, 2 * frames.size()))))
