extends RefCounted

const K := AsterBug.Kind
const Roles := preload("res://scripts/legacy_roles.gd")
const DEPTH := 8.
const COUNT := 500
const ATTACK_Z := 61.
const RUN_IN := 6

# Immutable timing in physics steps. Every vertex includes the end of the
# preceding segment. The first segment is a hold inside the nest.
class Flight:
	var kind: AsterBug.Kind
	var nest: int
	var origin: Vector3
	var lane: float
	var passenger: bool
	var speed: float
	var start: float
	var eta: float
	var start_tick: int
	var points := PackedVector3Array()
	var ticks := PackedInt32Array()

	func redirect(index: int, point: Vector3, hz: int) -> void:
		var rest := points.slice(3)
		points.resize(3)
		ticks.resize(3)
		points[2] += point - origin
		points[0] = point
		points[1] = point
		nest = index
		origin = point
		for vertex in rest:
			leg(vertex, speed, hz)
		eta = float(start_tick + ticks[-1]) / hz

	func leg(point: Vector3, rate: float, hz: int) -> void:
		var offset := point - points[-1]
		var seconds := maxf(offset.length() / rate, absf(offset.y) / (7. if offset.y > 0. else AsterFlyingBug.DESCENT_SPEED))
		ticks.append(ticks[-1] + maxi(1, ceili(seconds * hz)))
		points.append(point)

var starts: Array[Flight] = []
var last_eta := 0.
var first_start := INF
var passengers := 0
var shafts := PackedVector3Array()

static func _kind(index: int, count := COUNT) -> AsterBug.Kind:
	if index < roundi(count * .52):
		return K.FLYER
	if index < roundi(count * .82):
		return K.KAMIKAZE
	if index < roundi(count * .94):
		return K.TRANSPORTER
	return K.THUNDERWING

static func _route(balance: AsterBalance, nests: PackedVector3Array, index: int, rng: RandomNumberGenerator, hz: int, count := COUNT) -> Flight:
	var f := Flight.new()
	f.kind = _kind(index, count)
	f.nest = index % nests.size()
	f.passenger = f.kind == K.TRANSPORTER
	var nest := nests[f.nest]
	f.origin = nest - Vector3.UP * DEPTH
	f.points.append(f.origin)
	f.ticks.append(0)
	f.points.append(f.origin)
	f.ticks.append(ceili(rng.randf_range(.18, .52) * hz))
	var altitude := balance.flyer_cruise_height - .64
	var climb := balance.flyer_speed
	match f.kind:
		K.KAMIKAZE:
			climb = balance.kamikaze_speed
			altitude = minf(altitude, Roles.LOW_FLIGHT - .64)
		K.TRANSPORTER:
			climb = balance.transporter_speed
			altitude += 3.
		K.THUNDERWING:
			climb = balance.anubis_stats[K.THUNDERWING - K.REAPER].y
			altitude = balance.thunderwing_altitude
	f.speed = climb * (.94 if f.passenger else 1.)
	f.leg(nest + Vector3(0, 4.1, -2.45), climb * AsterFlyingBug.LAUNCH_SPEED_FACTOR, hz)
	# Weave between launch sectors. Upper shelves reach Y=29 at Z=450.
	var jitter := rng.randf_range(-.8, 1.65)
	var ceiling := 32. + jitter + (8. if f.kind == K.THUNDERWING else 0.)
	var sector := rng.randi_range(-4, 4)
	f.lane = sector * 8.6 + rng.randf_range(-3.7, 3.7)
	f.leg(Vector3(lerpf(nest.x, f.lane, .31), ceiling, 515.), f.speed, hz)
	f.leg(Vector3(f.lane * 1.77 + rng.randf_range(-4., 4.), ceiling, 237.), f.speed, hz)
	f.leg(Vector3(f.lane * 1.31 + rng.randf_range(-4., 4.), maxf(20., altitude + jitter), 113.), f.speed, hz)
	f.leg(Vector3(f.lane, maxf(10.6, altitude + jitter), ATTACK_Z), f.speed, hz)
	# Continue to the bunker in the unopposed forecast. Combat AI may break
	# formation from ATTACK_Z onward for its own dive, delivery or bomb run.
	var gate := AsterTerrain.BUNKER_GATE
	var over := maxf(26., altitude + 1.)
	f.leg(Vector3(f.lane * .62, over, 23.), f.speed, hz)
	f.leg(Vector3(gate.x, over, gate.z), f.speed, hz)
	return f

# The authored shafts run west to east, and the visibility filter keeps
# that order. Give each active shaft a strip of the same canyon cross-section
# instead of aiming opposing columns across one another through the centre.
# Half-widths at Z515, 237, 113 and 61 follow the bend above the west ledge.
const APPROACH_HALF_WIDTHS := [106., 92., 65., 50.]
const APPROACH_CENTER := 4.

func _spread_approach(hz: int) -> void:
	var strips := mini(shafts.size(), starts.size())
	var sequence := PackedInt32Array()
	sequence.resize(strips)
	for f in starts:
		var ordinal := sequence[f.nest]
		sequence[f.nest] += 1
		# Keep the last arrival that determined eligibility for this forecast.
		if f.eta == last_eta:
			continue
		# A golden-ratio step fills the strip even over a short burst. Stagger
		# adjacent strips without consuming any of the wave's random draws.
		var fraction := fposmod(.5 + ordinal * .61803398875 + f.nest * .41421356237, 1.)
		var side := 2. * (f.nest + fraction) / strips - 1.
		var path := f.points
		var clock := f.ticks
		f.points = path.slice(0, 3)
		f.ticks = clock.slice(0, 3)
		for index in range(3, path.size()):
			var vertex := path[index]
			if index <= RUN_IN:
				vertex.x = APPROACH_CENTER + side * APPROACH_HALF_WIDTHS[index - 3]
			f.leg(vertex, f.speed, hz)
		# Release and ascent are already booked. Never raise speed or extend
		# the clear-weather window to fit a wider unopposed route.
		var arrival := float(f.start_tick + f.ticks[-1]) / hz
		if arrival <= last_eta:
			f.eta = arrival
		else:
			f.points = path
			f.ticks = clock

static func _earlier(a: Flight, b: Flight) -> bool:
	return a.start_tick < b.start_tick

func plan(game: Node, contact_in: float, key: int, available := PackedVector3Array(), count := COUNT) -> bool:
	starts.clear()
	passengers = 0
	last_eta = 0.
	var hz := maxi(1, roundi(Engine.physics_ticks_per_second / Engine.time_scale))
	var rng := RandomNumberGenerator.new()
	rng.seed = key
	var nests: PackedVector3Array = game.nests if available.is_empty() else available
	shafts = nests
	first_start = INF
	if count <= 0 or nests.is_empty():
		return false
	var next := PackedInt32Array()
	next.resize(nests.size())
	for i in count:
		var f := _route(game.balance, nests, i, rng, hz, count)
		var arrival := contact_in + rng.randf_range(-11., 9.)
		f.start_tick = maxi(0, ceili(arrival * hz) - f.ticks[-1])
		starts.append(f)
		passengers += int(f.passenger)
	starts.sort_custom(_earlier)
	var occupied := {}
	var spacing := ceili(.68 * hz)
	var top := PackedInt32Array()
	top.resize(nests.size())
	for f in starts:
		var tick := maxi(maxi(next[f.nest], f.start_tick), top[f.nest] - f.ticks[2])
		while occupied.has(tick):
			tick += 1
		occupied[tick] = true
		next[f.nest] = tick + spacing
		top[f.nest] = tick + f.ticks[2] + ceili(.48 * hz)
		f.start_tick = tick
		f.start = float(tick) / hz
		f.eta = float(tick + f.ticks[-1]) / hz
		last_eta = maxf(last_eta, f.eta)
	starts.sort_custom(_earlier)
	first_start = starts[0].start
	if not game.daylight.clear_through(last_eta):
		return false
	_spread_approach(hz)
	return true

func launch(flyer: AsterFlyingBug, f: Flight, ground: AsterBug = null, unopposed := false) -> void:
	assert(flyer.kind == f.kind and f.passenger == (ground != null))
	if ground != null:
		(flyer as AsterSpecialFlyer).carry_from_nest(ground)
	flyer.start_formation(f.points, f.ticks, f.points.size() - 1 if unopposed else RUN_IN)
