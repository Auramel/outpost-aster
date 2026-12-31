extends RefCounted

# Scenario inputs and scene adapters. Live units, pose and attacks stay in the pool.
const K = AsterBug.Kind
const ALL := [K.GROUND, K.SHOOTER, K.RAM, K.TANK, K.CATAPULT, K.STORMCALLER,
	K.SUPER_TANK, K.REAPER, K.STARBREAKER]
const GUARDS := [K.REAPER, K.STARBREAKER]
const TYPES := K.STORMCALLER + 1
var kinds := PackedInt32Array()
var capacities := PackedInt32Array()
var replacements := PackedInt32Array()
var stats := []
var air := preload("res://scripts/swarm_air.gd").new()
var roles := preload("res://scripts/swarm_roles.gd").new()
var events := {}
var live_match := false
var storm := false
var breach := false
var posts := false
var arrival := false
var lost_hp := 0.
var reserve_slots := 0
var post_returns := 0

func configure(args: PackedStringArray, balance: AsterBalance, key: int) -> bool:
	var option := args.find("--ground-kind")
	breach = "--ground-breach" in args
	posts = "--ground-posts" in args
	arrival = "--ground-arrival" in args
	storm = breach or "--ground-horde" in args or "--ground-all" in args
	kinds = air.configure(args, balance, key)
	if option < 0 and "--air-kind" in args and not air.active:
		return false
	if air.active:
		storm = false
	elif storm:
		# Same apportionment, round() and Fisher–Yates order as the front director.
		var random := RandomNumberGenerator.new()
		random.seed = key
		kinds = preload("res://scripts/horde_ground.gd").roster(balance, air.trial_size(args), random)
		if "--ground-all" in args:
			kinds.append_array(PackedInt32Array([K.SUPER_TANK, K.REAPER, K.STARBREAKER]))
	elif "--ground-squad" in args:
		kinds = PackedInt32Array(ALL)
	elif posts:
		kinds = PackedInt32Array(GUARDS)
	elif arrival:
		kinds.append(K.SUPER_TANK)
	elif option >= 0:
		if option + 1 >= args.size() or not args[option + 1].is_valid_int() or int(args[option + 1]) not in ALL:
			return false
		kinds.append(int(args[option + 1]))
	capacities.resize(TYPES)
	for k in kinds:
		capacities[k] += 1
	return true

func prepare(game: Node, pool: AsterSwarmMarch, view: Node, damage: RefCounted, maintained: bool) -> bool:
	var models := []
	models.resize(TYPES)
	stats.resize(TYPES)
	var limits := capacities.duplicate()
	for k in TYPES:
		if not capacities[k]:
			continue
		# One temporary off-tree R2 template per asset, including collision metadata.
		var model := AsterAssault.make_bug(k)
		model.setup(game, k, Vector2.ZERO)
		models[k] = model
		var data := roles.describe(game, model)
		data.merge(damage.describe(game, model))
		if model is AsterFlyingBug:
			air.template(game, model, data)
		else:
			var family := AsterBugMovementAudio.step_group(k)
			data["step_range"] = AsterBugMovementAudio.STEP_PROFILE[family].z
			data["step_spacing"] = AsterBugMovementAudio.STEP_SPACING[family]
			data["min_step"] = AsterBugMovementAudio.MIN_STEP_SPEED
		var height := .64
		match k:
			K.TANK, K.SUPER_TANK: height = 1.04 * model._tank_scale
			K.REAPER: height = 1.8
			K.STARBREAKER, K.THUNDERWING: height = 1.
			K.STORMCALLER: height = .8
		data.merge({"hp":model.max_hp, "speed":model._speed, "aim_y":height})
		var parts := PackedInt32Array()
		for part in model._parts:
			parts.append(part.organ)
		data["organs"] = parts
		var keys := PackedStringArray()
		for organ in model._organs:
			keys.append(model.rig.organ_key(organ) if model.rig else "")
		data["keys"] = keys
		stats[k] = data
		if maintained or k in GUARDS or k == K.SUPER_TANK:
			limits[k] *= 2
	var ok := pool.species(kinds, stats) and bool(view.setup_species(game, kinds.size(), pool, models, limits))
	for model in models:
		if model != null:
			model.free()
	return ok

func start(game: Node, pool: AsterSwarmMarch) -> void:
	roles.setup(game, pool)
	game.assault.flyer_count = 0
	if air.active:
		air.bind_layout(pool)
		for k in air.FLYING:
			game.assault.flyer_count += capacities[k]
		air.initial = game.assault.flyer_count
	if live_match:
		reserve_slots = kinds.size()
		game.assault.flyer_count = 0
		air.initial = 0
		pool.open_roster()
	elif posts or arrival:
		# Capacity only. Admission still requires the live director to approve
		# a clear entrance, player distance, cooldown and night conditions.
		reserve_slots = kinds.size()
		pool.hold_entries()
	else:
		game.assault.guard_count = capacities[K.REAPER] + capacities[K.STARBREAKER]

func admitted() -> void:
	if reserve_slots > 0:
		reserve_slots -= 1
	else:
		post_returns += 1

func defeated(game: Node, id: int, k: int, maintained: bool) -> void:
	lost_hp += stats[k].hp
	game.bug_movement_audio._ground_tracks.erase(id)
	if k in air.FLYING:
		game.assault.flyer_count -= 1
	if k in GUARDS:
		game.assault.guard_count -= 1
		game.assault._guard_due[k] = game.assault.elapsed + game.balance.guard_restore
	if maintained:
		replacements.append(k)

func dispatch(game: Node, pool: AsterSwarmMarch, event: Dictionary) -> void:
	if event.type not in ["egg", "quill", "rock"] and pool.resolve(event.id) < 0:
		return
	var tag: String = event.type
	events[tag] = events.get(tag, 0) + 1
	match tag:
		"quill", "rock":
			var shot := AsterBugProjectile.new()
			game.add_child(shot)
			if tag == "rock":
				shot.launch_rock(game, null, event.from, event.to, event.id)
			else:
				shot.launch_quill(game, null, event.from, event.to, event.id)
		"egg":
			var egg := AsterBugProjectile.new()
			game.add_child(egg)
			egg.launch_egg(game, event.id, event.from, air.egg_meshes[event.egg], event.value)
		"air_hit", "ram":
			if is_instance_id_valid(event.target):
				var target := instance_from_id(event.target)
				if target != null and target.has_method(&"damage"):
					target.damage(event.value, event.penetration)
					if not target is AsterPlayer:
						game.dust.impact(event.to)
		"impact":
			game.dust.impact(event.from)
		"plume":
			game.dust.impact(event.from)
			game.dust.history.mark(event.from, .72)
		"dig":
			game.dust.artillery(event.from, event.value)
		"charging":
			game.notify("Звездобой заряжает орудие · поразите накопитель")
