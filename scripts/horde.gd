extends RefCounted

# A contact is timed at the outer wall. All departure times use the same
# simulation clock as the siege, including during death and respawn.
signal released(bug: AsterBug)

const Kind := AsterBug.Kind
# The hive has a clear shaft below each nest. Use its screened interior
# so the view over the gate does not funnel the whole wave into one exit.
const NEST_DEPTH := 8.0
const SHOULDERS := [-3.0, 3.0, -6.0, 6.0, -10.0, 10.0, -14.0, 14.0]

class Mouth:
	var paths: Array[PackedVector3Array] = []
	var costs := PackedVector4Array()
	var first := 0.0
	var next := 0.0

var contact := INF
var active := false
var number := 0
var launched := Vector3i.ZERO
var ground_cap := 0
var flyer_cap := 0
var _assault: AsterAssault
var _balance: AsterBalance
var _rng := RandomNumberGenerator.new()
var _mouths: Array[Mouth] = []
var _shoulder := 0
var _meeting := INF
var _ground_start := INF
var _air_start := INF
var _air_next := INF
var _ground_left := 0
var _shooters_left := 0
var _air_left := 0
var _warned := false
var _alarm_at := INF
var _sounding := false
var _alive := 0
var _lanes: Array[Vector2] = []
var _recovery := -INF

func setup(assault: AsterAssault) -> void:
	_assault = assault
	_balance = assault._balance
	_rng.randomize()
	contact = _interval()

func _interval() -> float:
	var bounds := _balance.horde_interval
	return _rng.randf_range(bounds.x, bounds.y)

# Deterministic fixtures can replace the next contact before the first tick.
func schedule(at: float, key: int) -> void:
	_rng.seed = key
	contact = at
	_ground_start = INF
	_air_start = INF

func tick() -> void:
	var now := _assault.elapsed
	if contact == INF:
		return
	if _ground_start == INF:
		if _assault._cave_cursor < AsterRedCanyon.ground_size():
			return
		_plan()
	if now < _ground_start:
		if now >= _ground_start - _balance.horde_lull:
			_prepare_shoulder()
		return
	if not active:
		_begin()
	if now >= contact + _balance.horde_duration:
		active = false
		_alarm_at = INF
		_sounding = false
		_assault._game.environment_audio.set_horde_alert(false)
		_recovery = now
		contact += _interval()
		_ground_start = INF
		_air_start = INF
		return
	if not _warned and now >= contact - _balance.horde_warning:
		_warned = true
		if _alive > 0:
			_assault._game.notify("Орда на подходе! До штурма около %d с" % roundi(contact - now))
	# Count from an actual departure, not the scheduled attack or a blocked exit.
	if not _sounding and _alive > 0 and now + .000001 >= _alarm_at:
		_sounding = true
		_assault._game.environment_audio.set_horde_alert(true)
	if _ground_left > 0 and now < _ground_start + _balance.horde_ground_window:
		_release_ground(now)
	if now + .000001 >= _air_next and now < _air_start + _balance.horde_air_window:
		_release_air(now)

# The quiet interval must leave the hive before the horde does. Fresh
# regular packets restart from the current quota, with no deferred departures.
func reinforcement_factor(flying: bool) -> float:
	var now := _assault.elapsed
	var start := _air_start if flying else _ground_start
	var lull := _balance.horde_lull
	if now >= start:
		return 0.0
	if now > start - 2.0 * lull:
		return 1.0 - smoothstep(start - 2.0 * lull, start - lull, now)
	return smoothstep(0.0, _balance.horde_duration, now - _recovery)

func _plan() -> void:
	if _mouths.is_empty():
		for i in _assault._cave_routes.size():
			var mouth := Mouth.new()
			mouth.paths.assign(_assault._cave_branches[i])
			mouth.costs = _assault._route_costs[i].duplicate()
			_mouths.append(mouth)
	var speed := _balance.ground_speed
	_meeting = contact - _balance.horde_wall_distance / speed - _balance.horde_march_delay
	for mouth in _mouths:
		mouth.first = _meeting - mouth.costs[0].z / speed + _rng.randf_range(-0.9, 0.9)
		mouth.next = mouth.first
		_ground_start = minf(_ground_start, mouth.first)
	# The flight is shorter. Estimate launch and climb separately from cruise.
	for point: Vector3 in _assault._game.nests:
		_air_start = minf(_air_start, contact - _flight(point))
	_ground_start = minf(_ground_start, _air_start)

func _flight(point: Vector3) -> float:
	var wall := Vector3(0, point.y, AsterAssault.MEETING_Z - _balance.horde_wall_distance)
	var climb := NEST_DEPTH / (_balance.flyer_speed * AsterFlyingBug.LAUNCH_SPEED_FACTOR)
	return point.distance_to(wall) / _balance.flyer_speed + 1.4 + climb

# Extend only the last open part of the authored path. Certify one shoulder
# per tick. The original ground routes remain untouched for ordinary waves.
func _prepare_shoulder() -> void:
	if _shoulder >= SHOULDERS.size() * _mouths.size():
		return
	var mouth := _mouths[_shoulder % _mouths.size()]
	var offset: float = SHOULDERS[_shoulder / _mouths.size()]
	_shoulder += 1
	var route := mouth.paths[0].duplicate()
	var first := route.size() - 1
	while first > 0 and route[first].z < 128.0:
		first -= 1
	for i in range(first + 1, route.size() - 1):
		var z := route[i].z
		var envelope := smoothstep(35.0, 58.0, z) * (1.0 - smoothstep(82.0, 128.0, z))
		route[i].x += envelope * offset
		route[i].y = AsterTerrain.surface_height(route[i].x, z) + 0.06
	if _assault._entry_is_clear(_assault._game.get_world_3d(), route.slice(first), 0.98, 0.89):
		mouth.paths.append(route)
		mouth.costs.append(_assault._route_profile(route))

func _begin() -> void:
	number += 1
	active = true
	_warned = false
	_alarm_at = INF
	_sounding = false
	_alive = 0
	launched = Vector3i.ZERO
	_lanes.clear()
	var mix := _balance.horde_composition
	var air := _assault._regular_flyer_cap()
	var regular := _assault._regular_ground_cap()
	var limit := clampi(_balance.horde_limit, regular + air, AsterBalance.MAX_HORDE_CAP)
	flyer_cap = clampi(mix.z, air, limit - regular)
	ground_cap = limit - flyer_cap
	# Freeze each roster once, at its own departure. Casualties never earn
	# extra tickets, including airborne losses in a storm.
	_ground_left = maxi(0, ground_cap - (_assault.enemies.size() - _assault.flyer_count))
	_shooters_left = roundi(float(ground_cap * mix.y) / maxi(1, mix.x + mix.y))
	for bug in _assault.enemies:
		if bug.kind == Kind.SHOOTER:
			_shooters_left -= 1
	_shooters_left = clampi(_shooters_left, 0, _ground_left)
	_air_left = -1
	_air_next = _air_start

func _release_ground(now: float) -> void:
	var due: Mouth
	for mouth in _mouths:
		if mouth.next <= now and (not due or mouth.next < due.next):
			due = mouth
	if not due:
		return
	var point := due.paths[0][0]
	if not _available(point):
		due.next = now + _balance.assault_member_interval
		return
	var seconds := _balance.horde_exit_interval
	due.next = now + _rng.randf_range(seconds.x, seconds.y)
	var target := _meeting + (now - due.first) * 0.64 + _rng.randf_range(-0.75, 0.75)
	var branch := _branch(due, target)
	var path := due.paths[branch]
	var shooter := _rng.randi_range(1, _ground_left) <= _shooters_left
	var offset := Vector2(_rng.randf_range(-1.7, 1.7), _rng.randf_range(0.0, 1.5))
	var bug := _assault.spawn_enemy(point, Kind.SHOOTER if shooter else Kind.GROUND, offset)
	if not bug:
		return
	bug.set_entry_path(path.slice(1), _assault._cave_throat_points(path))
	_assault.set_march_rate(bug, due.costs[branch], target)
	_ground_left -= 1
	_shooters_left -= int(shooter)
	launched[int(shooter)] += 1
	_register(bug)

func _register(bug: AsterBug) -> void:
	if _alive == 0:
		_alarm_at = _assault.elapsed + _balance.horde_alert_delay
	bug.horde_number = number
	_alive += 1
	released.emit(bug)

func removed(bug: AsterBug) -> void:
	if not active or bug.horde_number != number:
		return
	_alive -= 1
	if _alive == 0:
		_alarm_at = INF
		if _sounding:
			_sounding = false
			_assault._game.environment_audio.set_horde_alert(false)

func _branch(mouth: Mouth, target: float) -> int:
	# Spread each pocket around the neighbouring lanes' predicted Z60
	# crossings. Bound the history independently of the size of the horde.
	var best := INF
	var choice := 0
	for i in mouth.costs.size():
		var lane := Vector2(mouth.costs[i].x, target)
		var cost := _rng.randf_range(0.0, 2.0)
		for other in _lanes:
			cost += maxf(0.0, 4.0 - absf(lane.x - other.x)) * maxf(0.0, 1.5 - absf(lane.y - other.y))
		if cost < best:
			best = cost
			choice = i
	_lanes.append(Vector2(mouth.costs[choice].x, target))
	if _lanes.size() > 48:
		_lanes.pop_front()
	return choice

func _available(point: Vector3) -> bool:
	var game: Node = _assault._game
	return _assault._clear_of_swarm(point, []) and _assault.screened_from_camera(game.get_world_3d(), game.player.eye.global_position, point)

# Separation can push a walker down a bank beside the original lane.
# Only try another certified route after a failed local obstacle detour.
func rejoin(point: Vector3, clearance: float, blocked_goal: Vector3) -> PackedVector3Array:
	var world: World3D = _assault._game.get_world_3d()
	var nearest := 14.0 * 14.0
	var result := PackedVector3Array()
	for mouth in _mouths:
		var route := mouth.paths[0]
		for i in range(route.size() - 1, 0, -1):
			var at := route[i]
			if at.z > point.z + 6.0:
				break
			var distance := point.distance_squared_to(at)
			if distance >= nearest or distance < 1.0 or at.distance_squared_to(blocked_goal) < 1.0:
				continue
			if _assault._entry_is_clear(world, PackedVector3Array([point, at]), clearance, 0.65, AsterArt.SOLID):
				nearest = distance
				result = route.slice(i)
	return result

func _release_air(now: float) -> void:
	if _air_left < 0:
		_air_left = maxi(0, flyer_cap - _assault.flyer_count)
	if _air_left == 0:
		_air_next = INF
		return
	# A storm consumes its departure slots. Never catch up in a burst.
	_air_next = now + _balance.horde_launch_interval
	if _assault._game.daylight.storm_active():
		_air_left -= 1
		return
	var best := INF
	var nest := Vector3.INF
	var target := contact + launched.z * _balance.horde_launch_interval
	for point: Vector3 in _assault._game.nests:
		var error := absf(now + _flight(point) - target) + _rng.randf_range(0.0, 1.0)
		var inside := point - Vector3.UP * NEST_DEPTH
		if error < best and _available(inside):
			best = error
			nest = inside
	if nest == Vector3.INF:
		return
	var flyer := _assault.spawn_enemy(nest, Kind.FLYER) as AsterFlyingBug
	if flyer:
		flyer.horde_lane = _rng.randf_range(-_balance.horde_flight_spread, _balance.horde_flight_spread)
		flyer.launch_from_nest(NEST_DEPTH)
		_air_left -= 1
		launched.z += 1
		_register(flyer)
