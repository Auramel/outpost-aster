extends SceneTree

# --headless --fixed-fps 60 --script tests/siege_natural.gd -- --automated
# --mode passive|hmg|max --seed 71 --runs 1 --seconds 3600 --sample 30
# --out res://.tools/tmp/hq7-natural/match.jsonl [--no-orders] [--socket 0]
# Each line stands alone. All counters are cumulative except interval timing.
const Scene := preload("res://scenes/outpost.tscn")
const Operator := preload("res://scripts/operator_config.gd")
const HMG := preload("res://scripts/manual_hmg.gd")
const KINDS := AsterBug.Kind
var args := OS.get_cmdline_user_args()
var game: Node
var assault: AsterAssault
var key := 0
var mode := ""
var socket := 0
var step := 0
var limit := 0
var stride := 0
var orders := false
var file: FileAccess
var started := 0
var costs := PackedFloat32Array()
var counts := {}
var by_kind := {}
var earned := {}
var tracked := {}
var focus: AsterBug
var peak := 0
var next_board := 0
var previous_alive := true
var previous_storm := false
var previous_wave := false
var errors := 0

func _arg(flag: String, fallback: String) -> String:
	var index := args.find(flag)
	return args[index + 1] if index >= 0 and index + 1 < args.size() else fallback

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	mode = _arg("--mode", "passive")
	socket = int(_arg("--socket", "0"))
	var first := int(_arg("--seed", "71"))
	var runs := int(_arg("--runs", "1"))
	limit = roundi(60. * float(_arg("--seconds", "3600")))
	stride = roundi(60. * float(_arg("--sample", "30")))
	orders = mode == "hmg" and "--no-orders" not in args
	var path := _arg("--out", "")
	if not path.is_absolute_path():
		path = "res://" + path
	path = ProjectSettings.globalize_path(path).simplify_path()
	var prefix := ProjectSettings.globalize_path("res://.tools/tmp/").trim_suffix("/") + "/"
	if mode not in ["passive", "hmg", "max"] or socket < 0 or socket >= Operator.HMG_SOCKETS.size() \
			or not path.begins_with(prefix) or not path.ends_with(".jsonl") or "--automated" not in args \
			or Engine.physics_ticks_per_second != 60 or runs < 1 or limit < 1 or stride < 1:
		printerr("Invalid siege_natural args. See tests/siege_natural.gd")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	AsterSettings.config_path = path.get_basename() + ".cfg"
	file = FileAccess.open(path, FileAccess.WRITE)
	if not file:
		printerr("Could not write ", path)
		quit(2)
		return
	for run in runs:
		key = first + run
		await _match()
		if errors:
			break
	file.close()
	quit(int(errors > 0))

func _match() -> void:
	step = 0
	peak = 0
	next_board = 2
	previous_alive = true
	previous_storm = false
	previous_wave = false
	focus = null
	tracked.clear()
	costs.clear()
	by_kind.clear()
	earned.clear()
	counts = {"income":0, "personal":0, "personal_income":0, "bonus":0, "orders":0,
		"shots":0, "boards":0, "deaths":0, "ksm_lost":0, "courier_lost":0, "retired_deliveries":0,
		"first_kill":-1., "first_shot":-1., "first_breach":-1., "max_drift":0., "peak_tick_ms":0.}
	seed(key)
	game = Scene.instantiate()
	game.balance = game.balance.duplicate()
	root.add_child(game)
	current_scene = game
	assault = game.assault
	if "--strategy" in args and DisplayServer.get_name() == "headless":
		# Enable the real CPU atlas in this fixture. There is no terrain
		# shader in the dummy renderer, so this is not a GPU measurement.
		var history: RefCounted = game.dust.history
		history._image = Image.create(history.SIZE.x, history.SIZE.y, false, Image.FORMAT_RGBA8)
		history._texture = ImageTexture.create_from_image(history._image)
	if mode == "max":
		game.set_test_base()
	_seed_match()
	if "--cycles" in args and mode == "max":
		# Explicit durability fixture. Only the interval, opening clear
		# window and reserves are overridden. Real discharges and damage.
		game.set_test_funds()
		game.daylight._storm_wait = 355.
		game.daylight._clear_duration = 355.
		game.balance.first_front = Vector2(365.,365.)
		game.balance.late_front = game.balance.first_front
		assault.horde.schedule(310., key)
	assault.bug_defeated.connect(_kill)
	for section: AsterStructure in game.walls:
		section.destroyed.connect(_breach)
	game.warehouse.shipment_arrived.connect(_arrived)
	var initial: int = game.combat_points
	_log("start", {"seconds":limit / 60., "sample":stride / 60., "orders":orders, "socket":socket,
		"remote_orders_and_direct_boarding":mode == "hmg", "test_base":mode == "max",
		"funds":initial, "kinds":KINDS.keys(), "ammo":AsterSupply.Ammo.keys(),
		"godot":Engine.get_version_info().string, "renderer":DisplayServer.get_name(),
		"cpu":OS.get_processor_name(), "args":Array(args), "horde_limit":game.balance.horde_limit,
		"first_horde":assault.horde.contact, "first_storm":game.daylight._storm_wait,
		"first_super_tank":assault._next_super_tank})
	started = Time.get_ticks_usec()
	_sample("initial", initial)
	var prev := Time.get_ticks_usec()
	while step < limit and not game.lost:
		await physics_frame
		# physics_frame is emitted before node physics, including the first tick.
		if assault.elapsed <= 0. and not game.lost:
			prev = Time.get_ticks_usec()
			continue
		step += 1
		var now := Time.get_ticks_usec()
		var ms := (now - prev) * .001
		prev = now
		costs.append(ms)
		counts.peak_tick_ms = maxf(counts.peak_tick_ms, ms)
		peak = maxi(peak, assault.enemies.size())
		counts.max_drift = maxf(counts.max_drift, absf(game.daylight.elapsed - assault.elapsed))
		_events()
		if game.lost:
			break
		if step % 60 == 0:
			_track_fleet()
			if mode == "max" and "--cycles" in args and game.player.alive:
				if assault.horde.active and assault.horde.contact - assault.elapsed <= 28. and assault.enemies.size() >= 350:
					game.tuning_open = true
					game.terminal_page = AsterTuningPanel.Page.MAP
					game.purchase_orbital(Vector2(0, 157))
					game.set_tuning(false)
				if game.core.hp < game.core.max_hp * .7:
					game.tuning_open = true
					game.terminal_page = AsterTuningPanel.Page.MAP
					game.purchase_recovery()
					game.set_tuning(false)
		if mode == "hmg" and game.player.alive:
			_operate()
			if orders and step % 300 == 0:
				_order()
		if step % stride == 0 and step < limit:
			_sample("sample", initial)
	if game.kills != _sum_kills() or (mode == "hmg" and limit >= 120 and counts.boards == 0):
		errors += 1
		printerr("Kill ledger mismatch or HMG unavailable, seed ", key)
	_sample("end", initial)
	print("NATURAL seed=", key, " mode=", mode, " t=", assault.elapsed, " lost=", game.lost,
		" reason=", game.loss_reason, " kills=", game.kills, " shots=", counts.shots, " errors=", errors)
	focus = null
	current_scene = null
	game.free()
	for i in 10:
		await process_frame
		OS.delay_msec(20)
	_log("cleanup", _memory())

func _seed_match() -> void:
	# Redraw each randomized initial delay from its production distribution.
	assault._rng.seed = key
	assault._flyer_rng.seed = key + 1
	assault._special_rng.seed = key + 2
	var bounds: Vector2 = game.balance.super_tank_first
	assault._next_super_tank = assault._special_rng.randf_range(bounds.x, bounds.y)
	var day: AsterDaylight = game.daylight
	day._weather_rng.seed = key + 3
	bounds = game.balance.first_storm_delay
	day._storm_wait = day._weather_rng.randf_range(bounds.x, bounds.y)
	day._clear_duration = day._storm_wait
	assault.horde._rng.seed = key + 4
	assault.horde.contact = assault.horde._interval()
	var index := 0
	for gun in game.turrets + game.dreadnoughts + game.player.emplacements:
		gun.fault.rng.seed = key + 100 + index
		index += 1
	_track_fleet()

func _track_fleet() -> void:
	for bot in game.engineering.robots + game.ammo_fleet.drones:
		var id: int = bot.get_instance_id()
		if not tracked.has(id):
			bot.sand._rng.seed = key + 200 + tracked.size()
			tracked[id] = true
			bot.destroyed.connect(_lost_bot)

func _lost_bot(bot: Node3D) -> void:
	if bot is AsterEngineer:
		counts.ksm_lost += 1
	else:
		counts.courier_lost += 1
		counts.retired_deliveries += bot.flights_completed
	_log("robot_lost", {"name":bot.title})

func _events() -> void:
	if previous_alive != game.player.alive:
		previous_alive = game.player.alive
		counts.deaths += int(not previous_alive)
		_log("respawn" if previous_alive else "death", {"lives":game.points})
	if previous_storm != game.daylight.storm_active():
		previous_storm = game.daylight.storm_active()
		_log("weather", {"storm":previous_storm, "duration":game.daylight.storm_countdown().x})
	if previous_wave != assault.horde.active:
		previous_wave = assault.horde.active
		_log("wave", _wave())

func _kill(_point: Vector3, kind: AsterBug.Kind, source: Node3D) -> void:
	if game.lost:
		return
	var reward: int = game.last_kill_income
	var name: String = KINDS.keys()[kind]
	by_kind[name] = by_kind.get(name, 0) + 1
	earned[name] = earned.get(name, 0) + reward
	counts.income += reward
	if counts.first_kill < 0.:
		counts.first_kill = assault.elapsed
	if source == game.player:
		counts.personal += 1
		counts.personal_income += reward
	var interval: int = game.balance.kill_bonus_interval
	if interval > 0 and game.kills % interval == 0:
		counts.bonus += game.balance.kill_bonus_combat_points

func _sum_kills() -> int:
	var total := 0
	for amount in by_kind.values():
		total += int(amount)
	return total

func _arrived(kind: int, qty: int) -> void:
	_log("shipment", {"kind":kind, "qty":qty})

func _order() -> void:
	# Delegate to the same charged operations as the terminal. No free stock,
	# acceleration, terminal flags, station overrides or changes to BO.
	var before: int = game.combat_points
	if before <= 0:
		return
	var item := ""
	var qty := 1
	if "--strategy" in args:
		var path := AsterPlayerTuning.Path.STORM
		if game.player.operator_tuning.upgrade_level(path) == 0:
			if game._pay_upgrade(game.player.operator_tuning, true, path):
				_record_order("seal", before)
			return
		var budget: int = game.balance.orbital_price
		if assault.horde.active and assault.enemies.size() >= 500 and assault.horde.contact - assault.elapsed <= 28. and before >= budget:
			# Model terminal use remotely. Same weather, cooldown and BO checks.
			game.tuning_open = true
			game.terminal_page = AsterTuningPanel.Page.MAP
			var fired: bool = game.purchase_orbital(Vector2(0, 157))
			if game.tuning_open:
				game.set_tuning(false)
			if fired:
				_record_order("orbital", before)
				return
		if assault.elapsed > 500. and before < budget + 1000 and not assault.horde.finished:
			return
	var stock: AsterSupply = game.warehouse
	if game.engineering.population() == 0:
		if game._queue_robot(game.engineering):
			item = "ksm"
	elif game.ammo_fleet.population() == 0:
		if game._queue_robot(game.ammo_fleet):
			item = "courier"
	elif stock.fleet_ready:
		var lowest := .3
		var choice := -1
		for i in AsterTurretTuning.Type.size():
			var ratio := float(stock.stock(i) + stock.reserved(i)) / stock.capacity(i)
			if ratio < lowest and stock.reserved(i) == 0:
				choice = i
				lowest = ratio
		if choice >= 0:
			qty = mini(stock.affordable(choice, before), ceili(stock.capacity(choice) * .45))
			if qty > 0 and game._order_ammo(choice, qty):
				item = AsterSupply.Ammo.keys()[choice]
	if item.is_empty() and game.engineering.population() < 3 and game._queue_robot(game.engineering):
		item = "ksm"
	if item.is_empty() and game.ammo_fleet.population() < 3 and game._queue_robot(game.ammo_fleet):
		item = "courier"
	if item.is_empty() and "--develop" in args:
		item = _develop()
	if not item.is_empty():
		_record_order(item, before, qty)

func _record_order(item: String, before: int, qty := 1) -> void:
	var spent: int = before - game.combat_points
	counts.orders += spent
	_log("purchase", {"item":item, "qty":qty, "spent":spent, "funds":game.combat_points})

# Simulate a remote request at most once per 5 seconds. Payments and
# construction delays use the same commands as the two terminal pages.
func _develop() -> String:
	var building := 0
	for site: AsterTurretSite in game.turret_sites:
		building += int(site.building)
	if building < 2:
		for family in [3, 2, 1, 0, 4]:
			for site: AsterTurretSite in game.turret_sites:
				if site.type == family and site.can_order() and game._order_site(site):
					return site.title
	var protection: AsterPlayerTuning = game.player.operator_tuning
	if game._pay_upgrade(protection, true, AsterPlayerTuning.Path.STORM):
		return "seal"
	for level in range(1, 6):
		for family in [3, 2, 0, 1, 4]:
			var tuning: AsterTurretTuning = game.turret_tunings[family]
			for path in tuning.path_count():
				if tuning.upgrade_level(path) < level and game._pay_upgrade(tuning, true, path):
					return "T%d.%d" % [family + 1, path]
	return ""

func _operate() -> void:
	var gun: HMG = game.player.emplacements[socket]
	if not gun.occupied:
		if step >= next_board:
			next_board = step + 180
			if gun.board():
				counts.boards += 1
				focus = null
				_log("board", {"socket":socket})
		return
	if gun.fault.severity or gun.rounds == 0:
		if gun.fault.remaining <= 0. and gun.reload_left <= 0. and step % 15 == 0:
			gun.load_from_stock()
		return
	if gun.reload_left > 0.:
		return
	if step % 15 == 0:
		focus = _select(gun)
	if not is_instance_valid(focus) or focus.hp <= 0.:
		return
	var eye := gun.camera.global_position
	var aim := AsterBallistics.intercept(eye, focus.hit_point(), focus.velocity, AsterBallistics.OPERATOR_SPEEDS[&"hmg"])
	var local := gun.global_basis.inverse() * eye.direction_to(aim)
	var yaw := atan2(-local.x, -local.z)
	var pitch := asin(clampf(local.y, -1., 1.))
	var error := Vector2(angle_difference(yaw, gun.fork.rotation.y), gun.cradle.rotation.x - pitch)
	gun.look(error.limit_length(.035), Operator.HMG_MAGNIFICATION)
	if error.length() < .013 and gun.trigger(true):
		counts.shots += 1
		if counts.first_shot < 0.:
			counts.first_shot = assault.elapsed

func _select(gun: HMG) -> AsterBug:
	var eye := gun.camera.global_position
	var basis := gun.global_basis.inverse()
	var reach: float = game.daylight.visual_range(Operator.HMG_RANGE, false)
	var nearest := reach * reach
	var selected: AsterBug
	var width := tan(deg_to_rad(Operator.HMG_YAW))
	for bug in assault.enemies:
		var delta := bug.hit_point() - eye
		var distance := delta.length_squared()
		if distance >= nearest or not bug.turret_visible():
			continue
		var local := basis * delta
		if local.z >= 0. or absf(local.x) > -local.z * width:
			continue
		var pitch := rad_to_deg(atan2(local.y, Vector2(local.x, local.z).length()))
		if pitch < -Operator.HMG_DOWN or pitch > Operator.HMG_UP:
			continue
		if not AsterArt.ray(game.get_world_3d(), eye, eye + delta, HMG.MASK).is_empty():
			continue
		nearest = distance
		selected = bug
	return selected

func _breach(section: AsterStructure) -> void:
	if counts.first_breach < 0.:
		counts.first_breach = assault.elapsed
	_log("breach", {"section":section.title, "gate":section.is_gate, "outwork":section.is_outwork})

func _wave() -> Dictionary:
	var event = assault.horde
	return {"number":event.number, "active":event.active, "contact":event.contact if is_finite(event.contact) else null,
		"issued":[event.issued.x, event.issued.y], "living":[event.living.x, event.living.y],
		"losses":[event.losses.x, event.losses.y], "background":[event.background.x, event.background.y]}

func _garrison() -> Dictionary:
	var shots := [0, 0, 0, 0, 0]
	var rounds := [0, 0, 0, 0, 0]
	var installed := [0, 0, 0, 0, 0]
	var jammed := 0
	var empty := 0
	var rebuilding := 0
	for gun in game.turrets + game.dreadnoughts:
		var model: int = gun.tuning.type
		installed[model] += 1
		shots[model] += gun.shots_fired
		rounds[model] += gun.rounds
		jammed += int(gun.fault.severity != 0)
		empty += int(gun.rounds == 0)
		if gun is AsterTurret and gun.rebuilding:
			rebuilding += 1
	var jobs := 0
	var work := 0
	var down := 0
	for robot: AsterEngineer in game.engineering.robots:
		jobs += int(robot.assignment != null)
		work += int(robot.working)
		down += int(robot.sand.down)
	var flights := 0
	var deliveries: int = counts.retired_deliveries
	var landed := 0
	var cargo := 0
	for drone: AsterAmmoDrone in game.ammo_fleet.drones:
		flights += int(drone.flight != AsterAmmoDrone.Flight.PARKED)
		deliveries += drone.flights_completed
		landed += int(drone.sand.down)
		cargo += drone.payload
	var hp := 0.
	var cap := 0.
	var broken := []
	for wall: AsterStructure in game.walls:
		hp += wall.hp
		cap += wall.max_hp
		if not wall.blocking:
			broken.append(wall.title)
	return {"installed":installed, "shots":shots, "rounds":rounds, "jammed":jammed, "empty":empty,
		"rebuilding":rebuilding, "core":game.core.hp, "outer_gate":game.outer_gate.hp,
		"walls":hp, "max_walls":cap, "open":broken, "ksm":game.engineering.robots.size(),
		"ksm_queue":game.engineering.orders.size(), "assigned":jobs, "working":work, "ksm_down":down,
		"couriers":game.ammo_fleet.drones.size(), "courier_queue":game.ammo_fleet.orders.size(),
		"couriers_down":landed, "active_flights":flights, "deliveries":deliveries, "payload":cargo}

func _memory() -> Dictionary:
	return {"static_bytes":OS.get_static_memory_usage(), "objects":int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes":int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"orphans":int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"resources":int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))}

func _timing() -> Dictionary:
	var cost := (Time.get_ticks_usec() - started) * .000001
	var result := _memory()
	result.wall_seconds = cost
	result.simulation_ratio = assault.elapsed / maxf(.000001, cost)
	var size := costs.size()
	if size > 0:
		costs.sort()
		var total := 0.
		for ms in costs:
			total += ms
		result.interval_ticks = size
		result.avg_ms = total / size
		result.p95_ms = costs[ceili(.95 * size) - 1]
		result.p99_ms = costs[ceili(.99 * size) - 1]
		result.max_ms = costs[-1]
		costs.clear()
	return result

func _sample(kind: String, initial: int) -> void:
	var ink := -1
	if game.dust.history._image != null:
		var atlas: Image = game.dust.history._image
		var bytes := atlas.get_data()
		ink = bytes.size() - bytes.count(0)
	var stock := []
	var incoming := []
	for i in AsterSupply.Ammo.size():
		stock.append(game.warehouse.stock(i))
		incoming.append(game.warehouse.reserved(i))
	var composition := {}
	var near := 0
	for bug in assault.enemies:
		var id: int = bug.kind
		composition[id] = composition.get(id, 0) + 1
		near += int(bug.global_position.z <= game.outer_gate.global_position.z + 20.)
	var gun: HMG = game.player.emplacements[socket]
	var spent: int = initial + counts.income - game.combat_points
	_log(kind, {"lost":game.lost, "reason":game.loss_reason, "limited":kind == "end" and not game.lost,
		"hp":game.player.hp, "lives":game.points, "alive":game.player.alive, "respawn_left":game.respawn_left,
		"kills":game.kills, "killed_by_kind":by_kind, "income_by_kind":earned,
		"funds":game.combat_points, "spent":spent, "other_net_spent":spent - counts.orders,
		"stock":stock, "incoming":incoming, "supply_jammed":game.warehouse.interdicted,
		"counts":counts, "mounted":gun.occupied, "hmg_rounds":gun.rounds, "hmg_reserve":gun.reserve,
		"ground":assault.ground_count(), "air":assault.flyer_count, "guards":assault.guard_count,
		"peak":peak, "composition":composition, "near_gate_z_plus_20":near,
		"pressure":assault.pressure(), "interval":assault.spawn_interval(),
		"target_ground":assault.target_population(assault._regular_ground_cap()),
		"target_air":assault.target_population(assault._regular_flyer_cap(), true),
		"weather":game.daylight.storm_strength, "phase":game.daylight.phase_title(),
		"storm":game.daylight.storm_active(), "wave":_wave(), "garrison":_garrison(),
		"perf":_timing(), "errors":errors, "atlas_nonzero":ink, "tracks":game.dust.history.deposited})
	file.flush()

func _log(kind: String, data: Dictionary) -> void:
	data.event = kind
	data.seed = key
	data.mode = mode
	data.step = step
	if is_instance_valid(assault):
		data.t = assault.elapsed
	file.store_line(JSON.stringify(data))
