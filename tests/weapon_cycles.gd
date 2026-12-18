extends SceneTree

# --fixed-fps 30 / 60 / 120 for the four-gun run. Use --hd or --wide for
# the console only, or --mix with CoreAudio and no fixed FPS for the mix.
const GAME := preload("res://scenes/outpost.tscn")
const Type = AsterTurretTuning.Type
const Path = AsterTurretTuning.Path
const Support = AsterTurretTuning.SupportPath
const Reload := [30, 28, 26, 23, 19, 15]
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
	if console:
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
	game.combat_points = 20000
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
	_check(card.caption.text == "Перезарядка (с)" and panel._scroll.get_global_rect().grow(1.0).encloses(initial), "visible reload card")
	for rank in range(Reload.size()):
		panel.refresh()
		var labels := card.readout
		var next := str(Reload[rank + 1]) if rank < 5 else "—"
		_check(labels[0].text == str(Reload[rank]) and labels[1].text == next and labels[2].text == "15"
			and card.get_global_rect().is_equal_approx(initial), "current, next, maximum at rank " + str(rank))
		if rank == 5:
			break
		var funds: int = game.combat_points
		card.button.pressed.emit()
		_check(game.combat_points == funds - Prices[rank] and tuning.remaining(Support.RELOAD) == Times[rank]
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
	print("ASTER T5 RELOAD viewport=", root.size, " card=", initial, " rank=", tuning.upgrade_level(Support.RELOAD))
	game.set_tuning(false)
	var battery: AsterDreadnoughtBattery = game.barrage
	var tank: AsterBug = game.assault.spawn_enemy(Vector3(-12, 0, 72), AsterBug.Kind.TANK)
	tank.set_physics_process(false)
	for index in [1, 2]:
		var site: AsterTurretSite = game.get_node("DREADNOUGHT_%02d" % index)
		site.begin()
		site.repair(game.balance.construction_work[site.type])
		battery.tick(.25, [tank])
		battery.tick(1.61, [tank])
		battery.tick(.25, [])
		_check(site.dreadnought.tuning == tuning and battery.cooldown == 15.0 and game.warehouse.held_barrage() == 0,
			"interrupted firing series uses rank five with " + str(index) + " guns")
		battery.tick(14.99, [])
		_check(not battery.can_engage(), "full tuned pause")
		battery.tick(.02, [])
		_check(battery.can_engage(), "tuned battery ready")

func _sustained_fire(mix: bool) -> void:
	var mounts: Array[AsterTurret] = game.turrets
	var tuning := mounts[0].tuning
	for rank in range(Rates.size()):
		if rank > 0:
			tuning.apply_upgrade(Path.RATE)
		_check(is_equal_approx(tuning.firing_rate(), Rates[rank]), "T3 rate rank " + str(rank))
	tuning.apply_upgrade(Path.SPECIAL_AMMO)
	_check(Engine.physics_ticks_per_second == 60 and mounts.size() == 4 and tuning.penetration() == 9.0
		and tuning.damage() == 7.0 and tuning.stat(Path.RANGE) == 64.0, "four FRAG mounts, stock range, damage and penetration")
	var flyer: AsterBug = game.assault.spawn_enemy(Vector3(0, 36, 27), AsterBug.Kind.FLYER)
	flyer.set_physics_process(false)
	flyer.hp = 1000000.0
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
	for tick in ticks:
		await physics_frame
		tracers = maxi(tracers, game.ballistics._round_mesh.visible_instance_count)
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
	flyer._lose_flight()
	flyer._resume_ground_assault()
	var stopped := mount.shots_fired
	for tick in 15:
		await physics_frame
	_check(mount.shots_fired == stopped, "landing interrupts the burst")
	var second: AsterBug = game.assault.spawn_enemy(Vector3(0, 36, 27), AsterBug.Kind.FLYER)
	second.set_physics_process(false)
	second.hp = 1000000.0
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
