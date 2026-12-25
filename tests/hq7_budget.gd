extends SceneTree
# Diagnostic only. Load the live economy once, then model independent ledgers.
# --headless --fixed-fps 60 --script tests/hq7_budget.gd -- --automated --out <project-local.json>
const K := AsterBug.Kind
const T := preload("res://scripts/turret_tuning.gd")
const A := AsterSupply.Ammo
const Mine := preload("res://scripts/perimeter.gd")
const Ammo := preload("res://scripts/personal_ammo.gd")
const Weapons := preload("res://scripts/weapon_tuning.gd")
const Air := preload("res://scripts/horde_air.gd")
const Ground := preload("res://scripts/horde_ground.gd")
const SEEDS := [720314, 81573, 937117]
const SHARES := [0, 10, 30]
const MINUTES := 65
const POINT := Vector3(0., 0., 44.)
var game: Node
var b: AsterBalance
var director: AsterAssault
var sky: AsterDaylight
var failures := 0
var checks := 0
var starting := [0,0,0,0,0]
var full := [0,0,0,0,0]
var mine_count := 0
var lead := 0.
var denominator := 1

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _max(t: AsterTuning) -> void:
	for path in t.path_count():
		t._levels[path] = t.level_cap(path)

func _catalog() -> Dictionary:
	var branches := []
	var total := 0
	var rebate := 0
	var personal := 0
	for tune: AsterTuning in game._tunings:
		var name := String(tune.get_script().resource_path).get_file().get_basename()
		if tune is AsterTurretTuning:
			name = T.Type.keys()[tune.type]
		elif tune == game.ammo_fleet.station_tuning:
			name = "drone_station"
		elif tune == game.engineering.station_tuning:
			name = "engineer_station"
		var armory: bool = tune is AsterTurretTuning or tune == game.player.operator_tuning or tune == game.player.repair_tuning
		for path in tune.path_count():
			var rank := tune.upgrade_level(path)
			var steps := []
			for level in range(rank, tune.level_cap(path)):
				tune._levels[path] = level
				var cost := tune.upgrade_price(path)
				var seconds := tune.upgrade_time(path)
				_check(cost > 0 and seconds > 0., name + str(path))
				total += cost
				if armory:
					rebate += clampi(b.combat_upgrade_rebate, 0, cost)
				steps.append([cost, seconds])
			tune._levels[path] = rank
			if not steps.is_empty():
				branches.append({"group":name,"path":path,"levels_bo_seconds":steps})
	for id in Weapons.Kind.KNIFE:
		personal += Weapons.PRICES[id]
	var assembly := 0
	for site: AsterTurretSite in game.turret_sites:
		full[site.type] += 1
		if site.can_order():
			assembly += b.construction_prices[site.type]
		else:
			starting[site.type] += 1
	mine_count = Mine.survey(game.engineering).size()
	var gear := Ammo.PRICE * Weapons.Kind.KNIFE
	return {"tuning":branches,"gross_tuning_bo":total,"armory_rebate_bo":rebate,
		"fielded":starting,"sites":full,"empty_mounts_bo":assembly,"mount_prices":Array(b.construction_prices),
		"mount_work":Array(b.construction_work),"personal_special_ammo_bo":gear,"weapon_basket_bo":personal,
		"upgrade_and_build_bo":total-rebate+assembly+gear+personal,
		"mine_slots":mine_count,"mine_bo":Mine.PRICE,"initial_field_bo":mine_count*Mine.PRICE,
		"orbital_bo":b.orbital_price,"salvo_bo":b.salvo_price,"recovery_bo":b.recovery_price}

func _service() -> Dictionary:
	game.combat_points = 0
	var sites := 0
	for site: AsterTurretSite in game.turret_sites:
		if site.can_order():
			game.engineering._pay_for_construction(site, 1.)
			sites += 1
	var build: int = game.combat_points
	_check(build == sites * b.manual_construction_points, "manual construction")
	var restored := 0.
	for wall: AsterStructure in game.walls:
		game.engineering._pay_for_repair(wall, wall.max_hp)
		restored += wall.max_hp
	var repair: int = game.combat_points - build
	_check(repair == floori(restored / b.repair_hp_per_point), "repair pool")
	for wall: AsterStructure in game.walls:
		game.engineering._pay_for_repair(wall, wall.max_hp)
	for site: AsterTurretSite in game.turret_sites:
		if site.can_order():
			game.engineering._pay_for_construction(site, 1.)
	_check(game.combat_points == build + repair, "no double credit")
	return {"empty_sites_once_bo":build,"walls_hp":restored,"walls_once_bo":repair,
		"hp_per_bo":b.repair_hp_per_point,"manual_site_bo":b.manual_construction_points}

func _reset() -> void:
	game.kills = 0
	game.combat_points = 0
	game._reward_remainder = 0

func _payouts(maxed: bool) -> Array:
	if maxed:
		_max(game.economy_tuning)
	var rows := []
	for kind in K.size():
		var pair := b.kill_reward(kind)
		var values := []
		for player in [false,true]:
			_reset()
			game._award_kill(POINT, kind, game.player if player else null)
			var units: int = game.combat_points * denominator + game._reward_remainder
			if b.kill_bonus_interval == 1:
				units -= b.kill_bonus_combat_points * denominator
			values.append(units)
		_check(values[0] > 0 and values[1] >= values[0], "payout " + str(kind))
		rows.append({"kind":K.keys()[kind],"base":pair.x,"bounty":pair.y,"auto_bo":float(values[0])/denominator,
			"player_bo":float(values[1])/denominator,"units":values})
	return rows

func _credit(roster: Array, rows: Array, share: int, trial_seed: int, verify := false) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = trial_seed
	var units := 0
	var personal := 0
	if verify:
		_reset()
	for kind: int in roster:
		var manual := rng.randi_range(0,99) < share
		units += rows[kind].units[int(manual)]
		personal += int(manual)
		if verify:
			game._award_kill(POINT, kind, game.player if manual else null)
	var bonus := 0
	if b.kill_bonus_interval > 0:
		bonus = floori(float(roster.size()) / b.kill_bonus_interval) * b.kill_bonus_combat_points
	var reward := floori(float(units) / denominator) + bonus
	if verify:
		_check(game.combat_points == reward and game.kills == roster.size(), "runtime reward carry")
	return {"units":units,"kills":roster.size(),"personal":personal,"bonus":bonus,"bo":reward}

func _logistics(maxed: bool) -> Dictionary:
	var warehouse := AsterSupply.new(b)
	var drone := AsterDroneTuning.new(b)
	var reloader := AsterEngineeringTuning.new(b, true, true)
	var engineer := AsterEngineeringTuning.new(b, true)
	if maxed:
		for tuning: AsterTuning in [warehouse,warehouse.transport,drone,reloader,engineer]:
			_max(tuning)
	var sku := []
	for kind in A.size():
		var count := warehouse.capacity(kind)
		var lot := mini(count, b.ammo_lots[kind].x)
		var entry := {"id":A.keys()[kind],"capacity":count,"initial_stock":game.warehouse.stock(kind),
			"lot":lot,"lot_bo":warehouse.price(kind,lot),"fill_bo":warehouse.price(kind,count),
			"orbital_flights":ceili(float(count)/warehouse.transport.load_limit(kind)),
			"fill_seconds_unqueued":warehouse.booking_delay(kind,count)}
		if kind < T.Type.size():
			var gun := T.new(b, kind)
			if maxed:
				_max(gun)
			var clip := roundi(gun.stat(T.SupportPath.CAPACITY if kind == T.Type.DREADNOUGHT else T.Path.CAPACITY))
			var rate := gun.firing_rate()
			if kind == T.Type.DREADNOUGHT:
				rate = 1. / gun.stat(T.SupportPath.RELOAD)
			elif kind == T.Type.BULBA:
				rate = gun.stat(T.BulbaPath.SALVO_SIZE) / gun.stat(T.BulbaPath.SALVO_PAUSE)
			var payload := drone.payload_for(kind)
			var rounds := ceili(rate * 60.)
			entry.merge({"magazine":clip,"payload":payload,"nominal_rounds_min":rounds,
				"nominal_bo_min":warehouse.price(kind,rounds),"sorties_per_mag":ceili(float(clip)/payload)})
		sku.append(entry)
	var d := roundi(reloader.stat(AsterEngineeringTuning.Station.PRICE))
	var e := roundi(engineer.stat(AsterEngineeringTuning.Station.PRICE))
	return {"ammo":sku,"drone_bo":d,"engineer_bo":e,"lost_pair_bo":d+e,
		"fleet_expansion_bo":d*(b.drone_limit-b.drone_initial_count)+e*(b.engineer_limit-b.engineer_initial_count),
		"pair_production_s":[reloader.stat(AsterEngineeringTuning.Station.PRODUCTION),engineer.stat(AsterEngineeringTuning.Station.PRODUCTION)]}

func _roster(mixed: bool, trial_seed: int) -> Array:
	var walker := Ground.new()
	var result := []
	if mixed:
		var flight := Air.new()
		flight.plan(game,lead,trial_seed)
		for f in flight.starts:
			result.append(f.kind)
			if f.passenger:
				result.append(K.GROUND)
	walker.plan_wave(director,lead,1500-result.size(),trial_seed)
	for ticket in walker.orders:
		result.append(ticket.kind)
	_check(result.size() == 1500 and not result.has(K.SUPER_TANK), "roster")
	return result

func _counts(roster: Array) -> Dictionary:
	var counts := {}
	for kind: int in roster:
		var name: String = K.keys()[kind]
		counts[name] = counts.get(name,0) + 1
	return counts

func _hordes(rows: Array) -> Array:
	var tests := []
	for mixed in [false,true]:
		var roster := _roster(mixed,SEEDS[0])
		var variants := []
		for share: int in SHARES:
			var income := _credit(roster,rows,share,SEEDS[0],true)
			var stress := roster.duplicate()
			if mixed:
				# Sensitivity only. Unopposed ETA selection prevents losses en route.
				stress = roster.filter(func(kind: int) -> bool: return kind not in [K.FLYER,K.KAMIKAZE,K.THUNDERWING,K.TRANSPORTER])
			var survivors := _credit(stress,rows,share,SEEDS[0])
			variants.append({"personal_pct":share,"all_killed":income,"all_air_lost_stress":survivors})
		tests.append({"mixed":mixed,"composition":_counts(roster),"variants":variants})
	return tests

# Scenario clock. Approximate regular traffic by one turnover of the
# director's target population per approach, with an explicit kill delay.
# No map navigation, DPS, attrition to installations or human survival model.
func _timeline(key: int) -> Dictionary:
	sky._weather_rng.seed = key
	sky._storm_left = 0.
	sky._storm_wait = sky._weather_rng.randf_range(b.first_storm_delay.x,b.first_storm_delay.y)
	sky._clear_duration = sky._storm_wait
	sky.elapsed = 0.
	director.elapsed = 0.
	director._special_rng.seed = key + 1
	director._rng.seed = key + 2
	director.horde._rng.seed = key + 3
	var rng := RandomNumberGenerator.new()
	rng.seed = key + 4
	var contact: float = director.horde._interval()
	var giant := rng.randf_range(b.super_tank_first.x,b.super_tank_first.y)
	var tick := 1. / Engine.physics_ticks_per_second
	var pressure := []
	var events := []
	var weather := []
	var kills := {}
	var missed := {}
	var regular := []
	var planned := false
	var storms := 0
	var flow := [0.,0.]
	var lost_air := 0
	for second in MINUTES * 60:
		director.elapsed = second
		sky.elapsed = second
		var storm := sky.storm_active()
		weather.append(storm)
		if storm:
			storms += 1
		if not planned and second >= contact - lead:
			planned = true
			var air := Air.new()
			var ticket_seed := rng.randi()
			var mixed := air.plan(game, contact - second, ticket_seed)
			var roster := _roster(mixed,ticket_seed)
			var due := ceili(contact + 25.)
			var lost := []
			if mixed:
				for f in air.starts:
					if f.eta + 25. >= sky._storm_wait:
						roster.erase(f.kind)
						lost.append(f.kind)
			if not kills.has(due):
				kills[due] = []
			kills[due].append_array(roster)
			if not missed.has(due):
				missed[due] = []
			missed[due].append_array(lost)
			events.append({"freeze":second,"contact":contact,"mixed":mixed,"budget_at":due,
				"last_eta":second+air.last_eta,"storm_in":0. if storm else sky._storm_wait,
				"paid":roster.size(),"weather_losses":_counts(lost)})
		if planned and second >= contact + b.horde_duration:
			planned = false
			contact = second + director.horde._interval()
		var quiet := second >= contact - b.front_lull_lead
		if not quiet and second >= giant and sky.special_waves_available():
			var due := second + 420
			if not kills.has(due):
				kills[due] = []
			kills[due].append(K.SUPER_TANK)
			regular.append(K.SUPER_TANK)
			giant = second + rng.randf_range(b.super_tank_interval.x,b.super_tank_interval.y)
		var ground := director.target_population(director._regular_ground_cap())
		var flying := director.target_population(director._regular_flyer_cap(),true)
		if second % 300 == 0:
			pressure.append({"seconds":second,"pressure":director.pressure(),"ground":ground,"air":flying,
				"packet_pause":director._ground_interval(),"air_interval":director.spawn_interval()})
		if not quiet:
			for mode in 2:
				if mode == 1 and storm:
					continue
				var target := flying if mode else ground
				var delay := 83 if mode else 145
				var ceiling := (1. + roundi(director.pressure() * 6.)) / director.spawn_interval() if mode else b.assault_ground_group / director._ground_interval()
				flow[mode] += minf(float(target) / delay,ceiling)
				while flow[mode] >= 1.:
					flow[mode] -= 1.
					var kind := director._reinforcement_kind(mode == 1)
					regular.append(kind)
					var due := second + delay
					if mode and not sky.clear_through(delay):
						due = second + ceili(sky._storm_wait)
						if not missed.has(due):
							missed[due] = []
						missed[due].append(kind)
						lost_air += 1
					else:
						if not kills.has(due):
							kills[due] = []
						kills[due].append(kind)
		for frame in Engine.physics_ticks_per_second:
			sky._advance_weather(tick)
	return {"weather":weather,"kills":kills,"missed":missed,"pressure":pressure,"hordes":events,
		"storm_seconds":storms,"regular_roster":_counts(regular),"regular_air_grounded":lost_air}

func _ledger(data: Dictionary, tier: Dictionary, share: int, key: int, profile: String) -> Dictionary:
	var maxed := profile != "opening"
	var duty := .95 if profile == "stress" else .18
	var guns := full if maxed else starting
	var warehouse := AsterSupply.new(b)
	if maxed:
		_max(warehouse)
		_max(warehouse.transport)
		warehouse.fill_for_test()
	else:
		for kind in A.size():
			warehouse.take(kind, warehouse.stock(kind)-game.warehouse.stock(kind))
	var rows: Array = tier.payouts
	var service: Dictionary = tier.service
	var burn := [0.,0.,0.,0.,0.,0.]
	var used := [0,0,0,0,0,0]
	var short := [0,0,0,0,0,0]
	var marks := []
	var kills := 0
	var manual := 0
	var units := 0
	var bonus := 0
	var spent := 0
	var lost_units := 0
	var lost_count := 0
	var ordered := 0
	var overhead := 0
	var postponed := 0
	var trips := 0
	for second in MINUTES * 60:
		var income := _credit(data.kills.get(second,[]),rows,share,key + second)
		var loss := _credit(data.missed.get(second,[]),rows,share,key + second)
		lost_count += loss.kills
		lost_units += loss.units
		units += income.units
		kills += income.kills
		manual += income.personal
		if b.kill_bonus_interval > 0:
			bonus = floori(float(kills)/b.kill_bonus_interval)*b.kill_bonus_combat_points
		var gross := floori(float(units)/denominator)+bonus
		warehouse.fleet_ready = not data.weather[second]
		warehouse.advance_orders(1.)
		for event in data.hordes:
			if second == event.budget_at:
				var rebuild: int = service.lost_pair_bo + ceili(mine_count * .5) * Mine.PRICE
				if gross - spent - overhead >= rebuild:
					overhead += rebuild
				else:
					postponed += rebuild
		for i in 6:
			if i == A.RIFLE:
				burn[i] += income.personal * 8
			elif second >= 83:
				burn[i] += service.ammo[i].nominal_rounds_min * guns[i] * duty / 60.
			var requested := floori(burn[i])
			burn[i] -= requested
			var actual := warehouse.take(i,requested)
			used[i] += actual
			short[i] += requested - actual
			if warehouse.stock(i) < warehouse.capacity(i)*.45 and warehouse.reserved(i) == 0 and warehouse.fleet_ready:
				var quantity := warehouse.affordable(i,gross-spent-overhead)
				if quantity > 0:
					spent += warehouse.order(i,quantity,gross-spent-overhead)
					ordered += ceili(float(quantity)/warehouse.transport.load_limit(i))
		if (second+1) % 300 == 0:
			var stocks := []
			trips = 0
			for i in 6:
				stocks.append(warehouse.stock(i))
				if i < A.RIFLE:
					trips += ceili(float(used[i])/service.ammo[i].payload)
			marks.append({"minute":(second+1)/60.,"kills":kills,"personal":manual,"series_bo":bonus,
				"gross_bo":gross,"supply_bo":spent,"replacement_bo":overhead,"unfunded_replacements_bo":postponed,
				"remaining_bo":gross-spent-overhead,"stock":stocks,"used":used.duplicate(),"missing":short.duplicate(),
				"orbital_loads_ordered":ordered,"drone_sorties_floor":trips})
			_check(gross >= spent + overhead, "cash constraint")
	var saved_bonus := 0
	if b.kill_bonus_interval > 0:
		saved_bonus = floori(float(kills+lost_count)/b.kill_bonus_interval)*b.kill_bonus_combat_points - bonus
	var foregone := floori(float(units+lost_units)/denominator)-floori(float(units)/denominator)+saved_bonus
	return {"profile":profile,"player_pct":share,"weather_deaths":lost_count,"foregone_bo":foregone,
		"potential_drone_sorties":trips,"snapshots":marks}

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args or not "--out" in args:
		quit(2)
		return
	var output := ProjectSettings.globalize_path(args[args.find("--out")+1]).simplify_path()
	if not output.begins_with(ProjectSettings.globalize_path("res://")) or not output.ends_with(".json"):
		printerr("Use --out res://.tools/tmp/hq7-econ/work/before.json or an equivalent project path")
		quit(2)
		return
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file")+1]
	RenderingServer.render_loop_enabled = false
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.player.set_physics_process(false)
	director = game.assault
	director.set_physics_process(false)
	b = game.balance
	sky = game.daylight
	denominator = 200 * b.kill_income_scale.y
	await physics_frame
	while director._cave_cursor < AsterRedCanyon.ground_size():
		director._prepare_cave(game.get_world_3d())
	lead = Ground.new().lead(director)
	var report := {"source":"isolated game APIs + cash flow sensitivity model, no combat simulation",
		"assumptions":["No F5/F6. Opening roster vs all mounts and max tariffs vs 95% stress. Max profiles start equipped at no charge.",
		"Fixed 18% nominal fire duty after 83 s. A-02 spends eight cartridges per personal kill. No ammo feedback on kills.",
		"Target turnover 145 s ground / 83 s air. Special boss reaches after 420 s. Director pressure, species draws and weather use project APIs.",
		"All targets paid except weather deaths. Horde priced at contact+25 s; air lost if storm by individual ETA+25 s.",
		"After each horde replace one drone, one engineer and half perimeter if affordable. Reorder below 45% stock.",
		"Direct manual construction and repair awards are separate probes. No survival time, defeat or net reinvestment inferred."],
		"lead":lead,"catalog":_catalog(),"manual":_service(),"tiers":{},"runs":[]}
	for tag in ["opening","maximum"]:
		var rows := _payouts(tag == "maximum")
		report.tiers[tag] = {"payouts":rows,"service":_logistics(tag=="maximum"),"hordes":_hordes(rows)}
	for key: int in SEEDS:
		var data := _timeline(key)
		var runs := []
		for profile in ["opening","maximum","stress"]:
			var tier: Dictionary = report.tiers.opening if profile == "opening" else report.tiers.maximum
			for share: int in SHARES:
				runs.append(_ledger(data,tier,share,key,profile))
		for field in ["kills","missed","weather"]:
			data.erase(field)
		data["seed"] = key
		data["ledgers"] = runs
		report.runs.append(data)
	report["checks"] = checks
	report["failures"] = failures
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		failures += 1
	else:
		file.store_string(JSON.stringify(report,"\t",true,true))
		file.close()
	print("HQ7 BUDGET checks=",checks," failures=",failures," output=",output)
	current_scene = null
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(12)
	quit(int(failures > 0))
