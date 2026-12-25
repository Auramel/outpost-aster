extends SceneTree

# Run in a fresh headless instance. No economy, save or upgrade commands.
const Catalog = preload("res://scripts/weapon_tuning.gd")
const Operator = preload("res://scripts/operator_config.gd")
const Ammo = preload("res://scripts/personal_ammo.gd")
const Game = preload("res://scripts/game.gd")
const K = Catalog.Kind
const P = Catalog.P
const T = preload("res://scripts/turret_tuning.gd")
const Kind = AsterBug.Kind
const CENTER := Vector3(0, 40, 90)
const STEP := 1.5
var game: Node
var b: AsterBalance
var profiles: Array[Dictionary] = []
var targets: Array[Dictionary] = []
var groups: Array[Dictionary] = []
var errors: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	if i < 0 or i + 1 >= args.size():
		printerr("Expected --out res://.tools/tmp/hq7-matrix/matrix.json")
		quit(2)
		return
	var path := ProjectSettings.globalize_path(args[i + 1]).simplify_path()
	if not path.begins_with(ProjectSettings.globalize_path("res://.tools/tmp/")) or not path.ends_with(".json"):
		printerr("Expected a JSON path inside res://.tools/tmp/")
		quit(2)
		return
	game = preload("res://scenes/outpost.tscn").instantiate()
	b = game.balance.duplicate()
	game.balance = b
	root.add_child(game)
	current_scene = game
	game.process_mode = Node.PROCESS_MODE_DISABLED
	await physics_frame
	seed(601)
	_personal()
	for model in T.Type.size():
		for maximum in [false, true]:
			for special in [false, true]:
				_turret(model, maximum, special)
	_profile("mine", "Мина", b.mine_damage, b.mine_penetration, 0., 1, 0., b.mine_radius, "ground")
	_profile("orbital", "Орбитальный удар", 0., 0., b.orbital_cooldown, 0, 0., b.orbital_radius)
	for kind in Kind.size():
		_target(kind)
	for p in profiles:
		_group(p, Kind.FLYER if p.domain == "air" else Kind.GROUND)
		if p.radius > 0 and p.domain != "air":
			_group(p, Kind.TANK)
			if p.id != "mine":
				_group(p, Kind.FLYER)
	var result := {"version":1, "min_fraction":AsterDamage.MIN_FRACTION, "profiles":profiles, "targets":targets, "groups":groups,
		"spacing":STEP, "burn":[b.incendiary_tick_damage, b.incendiary_tick_period, b.incendiary_duration],
		"orbital_delay":AsterOrbitalStrike.FLIGHT_TIME, "errors":errors}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(result, "\t", true, true))
		file.close()
	else:
		errors.append("Cannot write " + path)
	current_scene = null
	game.free()
	for frame in 3:
		await process_frame
	print("ASTER MATRIX profiles=", profiles.size(), " species=", targets.size(), " groups=", groups.size(), " errors=", errors)
	quit(int(not errors.is_empty()))

func _profile(id: String, title: String, damage: float, pen: float, gap: float, capacity: int,
		reload_time: float, radius := 0., domain := "any") -> Dictionary:
	var p := {"id":id, "name":title, "damage":damage, "pen":pen, "gap":gap, "capacity":capacity,
		"reload":reload_time, "radius":radius, "domain":domain, "pellets":1, "lot":capacity,
		"salvo":1, "pause":gap, "reach":0., "reserve":0, "payload":T.Payload.STANDARD, "effect":""}
	profiles.append(p)
	return p

func _personal() -> void:
	for id in K.size():
		var tuning = AsterRifleTuning.new() if id == K.RIFLE else Catalog.new(b, id)
		if id == K.RIFLE:
			tuning.setup(b)
		for special in [false, true]:
			if special and id >= K.KNIFE:
				continue
			tuning.enhanced = special
			var key := String(Catalog.IDS[id]) + ("+" if special else "")
			var label := String(Catalog.NAMES[id]) + (" +" if special else "")
			var gap := Catalog.THROW_TIME if id >= K.FRAG else 1. / float(tuning.stat(P.RATE))
			var delay: float = b.rifle_reload if id == K.RIFLE else (Catalog.RELOAD[id] if id < K.KNIFE else 0.)
			var capacity := Catalog.GRENADE_LIMIT if id >= K.FRAG else roundi(tuning.stat(P.MAGAZINE))
			var p := _profile(key, label, tuning.stat(P.DAMAGE), tuning.stat(P.PENETRATION), gap,
				capacity, delay, tuning.stat(Catalog.RADIUS))
			p.reach = tuning.stat(P.RANGE)
			p.reserve = roundi(tuning.stat(P.RESERVE))
			p.pellets = Catalog.PELLETS if id == K.SHOTGUN else 1
			if special:
				p.effect = Ammo.NAMES[id]
	var hmg := _profile("hmg", "КП-12", Operator.HMG_DAMAGE, Operator.HMG_PENETRATION,
		1. / Operator.HMG_RATE, Operator.HMG_CAPACITY, Operator.HMG_RELOAD)
	hmg.reach = Operator.HMG_RANGE
	hmg.reserve = Operator.HMG_RESERVE

func _upgrade(tuning: AsterTuning, path: int) -> void:
	for level in tuning.level_cap(path):
		if not tuning.apply_upgrade(path):
			errors.append("Upgrade failed %d/%d" % [path, level])
			break

func _turret(model: AsterTurretTuning.Type, maximum: bool, special: bool) -> void:
	var gun := T.new(b, model)
	var drone := AsterDroneTuning.new(b)
	for path in gun.path_count():
		var enabled := special if path == T.Path.SPECIAL_AMMO else maximum
		if enabled:
			_upgrade(gun, path)
	if maximum:
		_upgrade(drone, AsterDroneTuning.Path.RELOAD)
		_upgrade(drone, AsterDroneTuning.Path.PAYLOAD)
	var support := model == T.Type.DREADNOUGHT
	var capacity := roundi(gun.stat(T.SupportPath.CAPACITY if support else T.Path.CAPACITY))
	var lot := mini(capacity, drone.payload_for(model))
	var gap := 0.
	var radius := 0.
	if support:
		gap = gun.stat(T.SupportPath.RELOAD)
		radius = gun.stat(T.SupportPath.BLAST_RADIUS)
	elif model == T.Type.BULBA:
		gap = Game.ROCKET_LAUNCH_GAP
		radius = gun.rocket_radius()
	else:
		gap = 1. / gun.firing_rate()
		if gun.payload() == T.Payload.FRAGMENTATION:
			radius = b.fragmentation_radius
	var key := "Т-%d %s%s" % [model + 1, "макс" if maximum else "база", "+" if special else ""]
	var domain: String = ["any", "ground", "air", "ground", "ground"][model]
	var p := _profile(key, key, gun.damage(), gun.penetration(), gap, capacity,
		drone.reload_time(float(lot) / capacity), radius, domain)
	p.lot = lot
	p.model = int(model)
	p.maximum = maximum
	p.special = special
	p.installed = 0
	p.sites = 0
	for site: AsterTurretSite in game.turret_sites:
		if site.type == model:
			p.sites += 1
			p.installed += int(is_instance_valid(site.turret) or is_instance_valid(site.dreadnought))
	p.reach = gun.stat(T.Path.RANGE)
	p.payload = gun.payload()
	p.effect = T.Payload.keys()[gun.payload()] if special else ""
	if model == T.Type.BULBA:
		p.salvo = roundi(gun.stat(T.BulbaPath.SALVO_SIZE))
		p.pause = gun.stat(T.BulbaPath.SALVO_PAUSE)

func _spawn(kind: AsterBug.Kind) -> AsterBug:
	var bug := AsterAssault.make_bug(kind)
	game.add_child(bug)
	bug.global_position = CENTER
	bug.setup(game, kind, Vector2.ZERO)
	return bug

func _target(kind: AsterBug.Kind) -> void:
	var bug := _spawn(kind)
	var target := {"name":AsterHUD.BUG_NAMES[kind], "hp":bug.hp, "air":bug.is_airborne(),
		"armor":bug.body_armor(), "zones":{}, "hits":{}, "organs":[]}
	for z in bug._zone_armor.size():
		target.zones[AsterDamage.Zone.keys()[z]] = bug._zone_armor[z]
	for p in profiles:
		var net := AsterDamage.after_armor(p.damage, bug.body_armor(), p.pen)
		target.hits[p.id] = bug.hp if p.id == "orbital" else net * p.pellets
	var seen := {}
	for i in bug._organs.size():
		var organ := bug._organs[i]
		var zone: String = AsterDamage.Zone.keys()[organ.zone]
		var name: String = bug.rig.organ_key(organ) if bug.rig != null else zone
		var key := [name, organ.max_hp, organ.visuals.size()]
		if seen.has(key):
			continue
		seen[key] = true
		var probe := _spawn(kind)
		var hp := organ.max_hp
		var before := _status(probe)
		probe.damage(hp * .5, Vector3.INF, Vector3.UP, INF, i)
		var half := _status(probe)
		probe.damage(probe._organs[i].hp, Vector3.INF, Vector3.UP, INF, i)
		var after := _status(probe)
		var hits := {}
		for p in profiles:
			if p.radius == 0. or p.payload == T.Payload.FRAGMENTATION:
				hits[p.id] = AsterDamage.after_armor(p.damage, bug._zone_armor[organ.zone], p.pen)
		target.organs.append({"name":name, "index":i, "zone":zone, "hp":hp, "hits":hits,
			"before":before, "half":half, "after":after, "left":probe._organs[i].hp})
		probe.free()
	var rifle := profiles[0]
	bug.damage(rifle.damage, Vector3.INF, Vector3.UP, rifle.pen)
	target.rifle_loss = target.hp - bug.hp
	if not is_equal_approx(float(target.rifle_loss), minf(target.hp, target.hits[rifle.id])):
		errors.append("Body damage " + target.name)
	targets.append(target)
	bug.free()

func _status(bug: AsterBug) -> Dictionary:
	var s := {"hp":bug.hp, "legs":bug._leg_speed_factor(), "tail":bug._tail_disabled,
		"power":bug._power * (b.claw_damage_factor if bug._tail_disabled else 1.)}
	for key in ["_throw_disabled", "_quills_disabled", "_grips_disabled", "_blocked",
			"_wing_speed_factor", "veil_radius", "tunnel_open", "_missing"]:
		if key in bug:
			s[key] = bug.get(key)
	return s

func _group(p: Dictionary, kind: AsterBug.Kind) -> void:
	var bugs: Array[AsterBug] = []
	for i in 9:
		var bug := _spawn(kind)
		var offset := Vector3(i % 3 - 1, 0, floori(i / 3.) - 1) * STEP
		bug.global_position += CENTER + offset - bug.hit_point()
		game.assault.enemies.append(bug)
		bugs.append(bug)
	var direct := bugs[4]
	var hp := direct.hp
	if p.id == "mine":
		game.support._detonate(CENTER)
	elif p.id == "orbital":
		game.orbital.cooldown = 0.
		game.orbital.point = Vector2.INF
		if game.orbital.start(Vector2(CENTER.x, CENTER.z)):
			game.orbital._impact(0)
		else:
			errors.append("Orbital start")
	elif p.radius > 0 and p.payload != T.Payload.FRAGMENTATION:
		game.artillery_impact(CENTER, Vector3.UP, p.damage, p.radius, not String(p.id).begins_with("Т-5"), p.pen, p.payload)
	else:
		for pellet in p.pellets:
			direct.damage(p.damage, Vector3.INF, Vector3.UP, p.pen)
		var glanced: bool = AsterDamage.after_armor(p.damage, direct.body_armor(), p.pen) <= p.damage * AsterDamage.MIN_FRACTION
		if p.payload != T.Payload.STANDARD:
			game.special_round_impact(p.payload, CENTER, Vector3.UP, p.damage, p.pen, direct, glanced, null)
	var immediate := hp - direct.hp
	if direct._burn_left > 0.:
		direct._tick_burn(direct._burn_left)
	var losses := []
	var dead := 0
	var total := 0.
	for bug in bugs:
		losses.append(hp - bug.hp)
		total += hp - bug.hp
		dead += int(bug.hp <= 0.)
		game.assault.enemies.erase(bug)
		bug.free()
	if not is_equal_approx(immediate, minf(hp, targets[kind].hits[p.id])):
		errors.append("Group center " + p.id)
	groups.append({"id":p.id, "kind":kind, "losses":losses, "immediate":immediate, "total":total, "dead":dead})
