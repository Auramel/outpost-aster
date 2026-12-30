extends RefCounted

# A lane is a surveyed corridor in an existing cave, never a new spawn in the valley.
const Kind = AsterBug.Kind
class Lane:
	var mouth: int
	var path: PackedVector3Array
	var next := 0.
	var issued := 0

class Ticket:
	var kind: int
	var due: float
	var mouth: int
	var target: float

var lanes: Array[Lane] = []
var orders: Array[Ticket] = []
var cursor := 0
var _survey := 0
var _next_retry := 0.
var _random := RandomNumberGenerator.new()
var _by_mouth: Array[Array] = []
var _roster := PackedInt32Array()
var _first := INF
var _last := -INF
var peak := 0

func survey(a: AsterAssault) -> void:
	if _survey == 0:
		a._register_valley()
	var count := a._cave_routes.size()
	if _survey >= count * 3:
		return
	var index := _survey % count
	var offset: float = [0., -2.30, 2.30][_survey / count]
	_survey += 1
	var lane := Lane.new()
	lane.mouth = index
	var base := a._cave_routes[index]
	var last := mini(a._cave_throat_points(base) + 12, base.size() - 1)
	lane.path = base.slice(0, last + 1)
	if offset != 0.:
		for i in lane.path.size():
			var along := base[mini(i+1, last)] - base[maxi(0, i-1)]
			lane.path[i] += along.cross(Vector3.UP).normalized() * offset * (1. - smoothstep(last-12., last, i))
		if not a._entry_is_clear(a._game.get_world_3d(), lane.path, .70):
			return
	lanes.append(lane)
	if _by_mouth.size() <= index:
		_by_mouth.append([])
	_by_mouth[index].append(lane)

func lead(a: AsterAssault) -> float:
	var seconds := 0.
	for profiles in a._route_costs:
		seconds = maxf(seconds, profiles[0].w / a._balance.tank_speed)
	return seconds + 38.

func _speed(b: AsterBalance, kind: int) -> float:
	match kind:
		Kind.TANK: return b.tank_speed
		Kind.RAM: return b.ram_speed
		Kind.CATAPULT: return b.catapult_speed
		Kind.GROUND, Kind.SHOOTER: return b.ground_speed
	return b.anubis_stats[kind - Kind.REAPER].y

static func roster(b: AsterBalance, count: int, random: RandomNumberGenerator) -> PackedInt32Array:
	var result := PackedInt32Array()
	for kind in b.front_weights:
		# Passengers are already reserved. Round specialists exactly as in
		# HQ-14 and give all remaining tickets to foot soldiers.
		var slots := mini(count - result.size(), roundi(count * b.front_weights[kind]))
		for i in slots:
			result.append(kind)
	while result.size() < count:
		result.append(Kind.GROUND)
	assert(result.size() == count)
	for i in range(count - 1, 0, -1):
		var j := random.randi_range(0, i)
		var temp := result[j]
		result[j] = result[i]
		result[i] = temp
	return result

func plan_wave(a: AsterAssault, contact: float, count: int, key: int) -> void:
	_random.seed = key
	cursor = 0
	peak = 0
	_first = INF
	_last = -INF
	orders.clear()
	for lane in lanes:
		lane.next = 0.
		lane.issued = 0
	var b := a._balance
	_roster = roster(b, count, _random)
	var caves := a._cave_routes.size()
	for i in count:
		var t := Ticket.new()
		t.kind = _roster[i]
		t.mouth = i % caves
		var cost := a._route_costs[t.mouth][0]
		var speed := _speed(b,t.kind)
		# Offset pockets of several adjacent exits. The fastest departures start
		# later, overtaking slower marchers on independently validated branches.
		var crest := sin(t.mouth * 1.57 + floori(i / (caves * 9.))) * 2.2
		var spread := 25. * (float(i) / count - .5)
		t.target = contact - 36. / speed + spread + crest + _random.randf_range(-1., 1.)
		t.due = t.target - lerpf(cost.z, cost.w, .68) / speed
		orders.append(t)
	orders.sort_custom(func(x: Ticket, y: Ticket) -> bool: return x.due < y.due)
	_next_retry = 0.

func dispatch(h, now: float) -> void:
	if now < _next_retry:
		return
	var a: AsterAssault = h._assault
	var sent := 0
	while cursor < orders.size() and orders[cursor].due <= now and sent < a._balance.front_per_tick:
		var t := orders[cursor]
		var selected: Lane
		for i in range(3 * _by_mouth.size()):
			var alternatives := _by_mouth[(t.mouth + i / 3) % _by_mouth.size()]
			if i % 3 >= alternatives.size():
				continue
			var lane: Lane = alternatives[i % 3]
			if lane.next > now or (t.kind == Kind.TANK and lane.path[0] != a._cave_routes[lane.mouth][0]):
				continue
			if not h._available(lane.path[0]):
				lane.next = now + .085
				continue
			selected = lane
			break
		if not selected:
			_next_retry = now + .032
			return
		var mouth = h._mouths[selected.mouth]
		var branch: int = h._branch(mouth, t.target)
		var path: PackedVector3Array = mouth.paths[branch].duplicate()
		# Only splice the shifted section into routes sharing the same throat.
		if path.size() < selected.path.size() or not path[selected.path.size()-1].is_equal_approx(selected.path[-1]):
			branch = 0
			path = mouth.paths[0].duplicate()
		for j in selected.path.size():
			path[j] = selected.path[j]
		var offset := Vector2(_random.randf_range(-2.2, 2.2), _random.randf_range(0., 1.6))
		var speed := _speed(a._balance, t.kind)
		var profile: Vector4 = mouth.costs[branch]
		var rate := a.march_rate(profile, t.target, speed)
		if a.native_match != null:
			if not a.native_match.send_ground(t.kind, path, a._cave_throat_points(path), offset, rate, true):
				return
		else:
			var bug := a.spawn_enemy(path[0], t.kind, offset)
			if not bug:
				return
			bug.set_entry_path(path.slice(1), a._cave_throat_points(path))
			speed = bug._speed
			bug.march_scale = a.march_rate(profile, t.target, speed)
			h._register(bug)
		selected.next = now + maxf(.44,2.18/speed)
		selected.issued += 1
		cursor += 1
		sent += 1
		peak = maxi(peak,sent)
		_first = minf(_first,now)
		_last = now
