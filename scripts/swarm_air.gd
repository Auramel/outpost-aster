extends RefCounted

const FRONTAGE := preload("res://scripts/swarm_frontage.gd")

# Scenario inputs only. The pool owns all movement, pairing and releases.
const K := AsterBug.Kind
const Air := preload("res://scripts/horde_air.gd")
const Formation := preload("res://scripts/horde_ground.gd")
const FLYING := [K.FLYER, K.KAMIKAZE, K.TRANSPORTER, K.THUNDERWING]
var active := false
var heavy := false
var steady := false
var landing := false
var weather := false
var nests := false
var starts := {}
var approach_lanes := PackedFloat32Array()
var cargo := {}
var egg_meshes: Array[Mesh] = []
var casualties := 0
var launches := 0
var last_revision := 0
var storm := false
var initial := 0
var wave_size := 1500

static func trial_size(args: PackedStringArray, fallback := 1500) -> int:
	var i := args.find("--trial-size")
	if i < 0 or i + 1 >= args.size():
		return fallback
	return clampi(int(args[i + 1]), AsterSettings.MIN_HORDE_SIZE, AsterSettings.MAX_HORDE_SIZE)

func configure(args: PackedStringArray, b: AsterBalance, key: int) -> PackedInt32Array:
	var roster := PackedInt32Array()
	var index := args.find("--air-kind")
	nests = "--air-nests" in args
	steady = "--air-steady" in args
	landing = "--air-breach" in args
	weather = "--air-storm" in args
	heavy = steady or landing or weather or "--air-all" in args or "--air-mixed" in args or "--air-500" in args
	var rng := RandomNumberGenerator.new()
	rng.seed = key
	if heavy:
		var alone := "--air-500" in args
		wave_size = trial_size(args)
		var total := Air.COUNT if alone else roundi(wave_size / 3.)
		var passengers := roundi(total * .94) - roundi(total * .82)
		if not alone:
			# 940 march from caves at the default size. Each reserved passenger is a distinct slot.
			roster = Formation.roster(b, wave_size - total - passengers, rng)
		var flyers := PackedInt32Array()
		for i in total:
			flyers.append(Air._kind(i, total))
		for i in range(flyers.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var saved := flyers[i]
			flyers[i] = flyers[j]
			flyers[j] = saved
		roster.append_array(flyers)
		if not alone:
			_pair(roster)
		if "--air-all" in args:
			roster.append_array(PackedInt32Array([K.SUPER_TANK, K.REAPER, K.STARBREAKER]))
	elif nests or "--air-squad" in args:
		roster = PackedInt32Array(FLYING)
		_pair(roster)
	elif index >= 0:
		if index + 1 >= args.size() or int(args[index + 1]) not in FLYING:
			return roster
		roster.append(int(args[index + 1]))
		_pair(roster)
	active = not roster.is_empty()
	return roster

func _pair(roster: PackedInt32Array) -> void:
	for i in roster.size():
		if roster[i] == K.TRANSPORTER:
			cargo[i] = roster.size()
			roster.append(K.GROUND)

func place(game: Node, roster: PackedInt32Array, points: PackedVector3Array, close: bool, key: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = key
	var b: AsterBalance = game.balance
	var count := 0
	for kind in roster:
		count += int(kind in FLYING)
	if heavy and not landing:
		approach_lanes.resize(roster.size())
	var order := 0
	for i in roster.size():
		var kind := roster[i]
		if kind not in FLYING:
			if i >= wave_size:
				var side := float(i - wave_size - 1) * 5.
				points[i] = Vector3(side, AsterTerrain.surface_height(side, 26.) + .025, 26.)
			continue
		if nests:
			var first: int = [0, 260, 410, 470][order]
			var flight := Air._route(b, game.nests, first, rng, 60)
			if flight.nest != order % game.nests.size():
				flight.redirect(order % game.nests.size(), game.nests[order % game.nests.size()] - Vector3.UP * Air.DEPTH, 60)
			starts[i] = flight
			points[i] = flight.origin
		else:
			# The timed fight begins at the approach, after departure. Full
			# nest routes are a separate scenario, with actual launch clocks.
			var x := (order - (count - 1) * .5) * 4.2
			var z := 103. if close else 36.
			var y := b.flyer_cruise_height - .64
			if kind == K.KAMIKAZE:
				y = minf(y, AsterFlyingBug.Roles.LOW_FLIGHT - .64)
			elif kind == K.TRANSPORTER:
				y += 3.
			elif kind == K.THUNDERWING:
				y = b.thunderwing_altitude
			if heavy:
				var lateral := rng.randf_range(-1., 1.)
				var row := float(order / FRONTAGE.FILES)
				var speed := b.kamikaze_speed if kind == K.KAMIKAZE else b.flyer_speed
				# Twenty-five flyers per row. Larger stress loads extend
				# the column behind the same vanguard at Z 61.
				z = Air.ATTACK_Z + row * speed + rng.randf_range(-.25, .25) * (1. if row == 0. else speed)
				if landing and kind == K.TRANSPORTER:
					z = 26. + row * 2.85
				x = FRONTAGE.lane(order, z, lateral, true)
				if not landing:
					approach_lanes[i] = FRONTAGE.approach(x, z, AsterAssault.MEETING_Z)
				y += rng.randf_range(-.8, 1.65)
			elif close:
				y = AsterTerrain.surface_height(x, z) + (4.4 if kind == K.TRANSPORTER else 3.6)
			points[i] = Vector3(x, maxf(y, AsterTerrain.surface_height(x,z) + 1.7), z)
		order += 1
	for i in cargo:
		points[cargo[i]] = points[i] - Vector3.UP * 1.43

func deploy(pool: AsterSwarmMarch) -> bool:
	for i in starts:
		var f: Air.Flight = starts[i]
		var passenger := pool.handle(cargo[i]) if cargo.has(i) else 0
		if not pool.formation(pool.handle(i), f.points, f.ticks, Air.RUN_IN, f.lane, passenger):
			return false
	for i in cargo:
		if not starts.has(i) and not pool.embark(pool.handle(i), pool.handle(cargo[i])):
			return false
	return true

func classic(bugs: Array[AsterBug]) -> void:
	for i in approach_lanes.size():
		if bugs[i] is AsterFlyingBug:
			(bugs[i] as AsterFlyingBug).horde_lane = approach_lanes[i]
	for i in cargo:
		(bugs[i] as AsterSpecialFlyer).carry_from_nest(bugs[cargo[i]])
	for i in starts:
		var f: Air.Flight = starts[i]
		var flyer := bugs[i] as AsterFlyingBug
		flyer.horde_lane = f.lane
		flyer.start_formation(f.points, f.ticks, Air.RUN_IN)

func template(game: Node, model: AsterFlyingBug, data: Dictionary) -> void:
	active = true
	var family := AsterBugMovementAudio.flight_group(model.kind)
	data.merge(preload("res://scripts/swarm_flight.gd").describe(game, model), true)
	if not approach_lanes.is_empty():
		data["approach_lanes"] = true
	data.merge({"wing_loss":game.balance.wing_speed_loss, "air_fall":model._fall_time,
		"air_audible":AsterBugMovementAudio.FLIGHT_PROFILE[family].z})
	if model.kind == K.THUNDERWING:
		egg_meshes.clear()
		for i in preload("res://scripts/thunderwing.gd").EGGS:
			egg_meshes.append(model.rig.egg_mesh(i))

func bind_layout(pool: AsterSwarmMarch) -> void:
	var lines := PackedVector3Array()
	for j in AsterCanyonFortress.MAIN_BAY_EDGES.size():
		var x := AsterRedCanyon.authored(Vector3(AsterCanyonFortress.MAIN_BAY_EDGES[j],0,0)).x
		if j == 3:
			lines.append(Vector3(x, AsterTerrain.FRONT_Z, 0))
		else:
			var at := AsterRedCanyon.authored(AsterCanyonFortress.MAIN_BAY_CONTACTS[j+1])
			var slope := -tan(float(AsterCanyonFortress.MAIN_BAY_HEADINGS[j+1]))
			lines.append(Vector3(x, at.z - slope * at.x, slope))
	pool.air_layout(lines, Vector4(-AsterTerrain.FRONT_HALF_WIDTH, AsterAssault.BASE_EAST_X,
		AsterAssault.BASE_REAR_Z, AsterCommandLift.FLOOR_Y))
