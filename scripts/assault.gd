class_name AsterAssault
extends Node

signal bug_defeated(position: Vector3, kind: AsterBug.Kind, source: Node3D)
signal intrusion_changed(active: bool)

const MEETING_Z := 60.0
const MIN_SPAWN_DISTANCE := 13.0
const SPACING := 1.68
const TANK_SPACING := 3.0
const AIR_SPACING := 2.6
const PLAYER_DIVE_LIMIT := 3
# The rear gallery ends at Z -24.33 and the east flight deck at X 36.62.
const BASE_REAR_Z := -24.5
const BASE_EAST_X := 36.7
const CELL_SIZE := 2.0
const DENSE_GROUND := 512
const NEIGHBORS: Array[Vector2i] = [
	Vector2i(-1, -1), Vector2i(-1, 0), Vector2i(-1, 1),
	Vector2i(0, -1), Vector2i(0, 0), Vector2i(0, 1),
	Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1),
]
const ENTRY_STEP := 1.0
const ENTRY_FLOOR_NORMAL := 0.74
# The first points guide bugs around the bends before the open desert.
const OPEN_ROUTE_POINTS := 2
const ROUTE_BRANCHES: Array[Vector2] = [
	Vector2(-8.2, -2.5), Vector2(-5.7, 5.2), Vector2(-3.4, -6.6),
	Vector2(3.8, 6.2), Vector2(5.9, -4.1), Vector2(8.6, 2.8),
]
const GROUND_SCREEN_OFFSETS: Array[Vector3] = [
	Vector3.ZERO, Vector3(-0.66, 1.16, 0), Vector3(0.66, 1.16, 0), Vector3(0, 1.16, -0.78),
]
var horde := preload("res://scripts/horde.gd").new()
var elapsed := 0.0
var regular_enabled := true
var enemies: Array[AsterBug] = []
var _thermal_material: ShaderMaterial
var flyer_count := 0
var guard_count := 0
var _guard_posts: Dictionary[int, AsterBug] = {}
var _guard_due: Dictionary[int, float] = {}
var _watch_check := 0.
var _tunnels: Array[AsterBug] = []
var _next_tunnel := 0.
var _callers: Array[AsterBug] = []
var supply_jammed: bool:
	get:
		var guard: AsterBug = _guard_posts.get(AsterBug.Kind.STARBREAKER)
		return is_instance_valid(guard) and guard.hp > 0. and guard.jamming
var _timer := 0.65
var _ground_timer := 0.65
var _group_left := 0
var _lead := -1
var _approach := Vector2.INF
var _rush_start := 0.0
var _rush_members := 0
var _lanes := PackedFloat32Array()
# X at MEETING_Z, ordinary distance and equivalent distances at both march rates.
var _route_costs: Array[PackedVector4Array] = []
var _grid_timer := 0.0
var _cells: Dictionary[Vector2i, Array] = {}
var _neighborhoods: Dictionary[Vector2i, Array] = {}
var _airborne: Array[AsterFlyingBug] = []
var _grid_has_tank := false
var _tank_neighborhoods: Dictionary[Vector2i, bool] = {}
var _dense_march := false
var _intrusion := false
var _cluster_frame := -1
var _cluster_radius_squared := 0.0
var _ground_clusters: Dictionary[AsterBug, int] = {}
var _game: Node
var _balance: AsterBalance
var _rng := RandomNumberGenerator.new()
var _flyer_rng := RandomNumberGenerator.new()
var _special_rng := RandomNumberGenerator.new()
var _warm_queue: Array = []
var _cave_cursor := 0
var _entry_choice := 0
var _checked_paths: Array[PackedVector3Array] = []
var _cave_routes: Array[PackedVector3Array] = []
var _cave_branches: Dictionary[int, Array] = {}
var _entry_box := BoxShape3D.new()
var _entry_query := PhysicsShapeQueryParameters3D.new()
var _super_tank_routes: Array[PackedVector3Array] = []
var _next_super_tank := 0.0
var _super_tank_routes_ready := false

func setup(game: Node) -> void:
	_game = game
	_balance = game.balance
	horde.setup(self)
	_entry_query.shape = _entry_box
	_entry_query.collision_mask = AsterArt.SPAWN_SCREEN
	# Offset independent reads to avoid a single burst of texture uploads.
	var opening := maxf(0.0, _balance.special_start - 10.0)
	_warm_queue = [
		[opening,AsterBug.Kind.SHOOTER],
		[opening+1,AsterBug.Kind.RAM],
		[opening+2,AsterBug.Kind.CATAPULT],
		[opening+3,AsterBug.Kind.KAMIKAZE],
		[opening+4,AsterBug.Kind.TRANSPORTER],
		[_balance.tank_start-5.0,AsterBug.Kind.TANK],
		[_balance.super_tank_first.x-5.0,AsterBug.Kind.SUPER_TANK],
	]
	_rng.randomize()
	_flyer_rng.randomize()
	_special_rng.randomize()
	_next_super_tank = _special_rng.randf_range(_balance.super_tank_first.x, _balance.super_tank_first.y)

func _exit_tree() -> void:
	AsterFaunaModels.finish_requests()

func ground_count() -> int:
	return enemies.size() - flyer_count - guard_count

func _regular_ground_cap() -> int:
	return clampi(_balance.active_limit, 1, AsterBalance.MAX_GROUND_CAP)

func _regular_flyer_cap() -> int:
	return mini(40, floori(_regular_ground_cap() * 0.5))

func ground_cap() -> int:
	return horde.ground_cap if horde.active else _regular_ground_cap()

func flyer_cap() -> int:
	return horde.flyer_cap if horde.active else _regular_flyer_cap()

func active_cap() -> int:
	return ground_cap() + flyer_cap()

func pressure() -> float:
	var hour := clampf(elapsed / maxf(1.0, _balance.assault_ramp_time), 0., 1.)
	# Make the first quarter matter but reserve half the growth for later.
	return lerpf(0., .40, hour * 4.) if hour < .25 else lerpf(.40, 1., (hour - .25) / .75)

func target_population(cap: int, flying := false) -> int:
	var opening := _balance.assault_opening_flyer_population if flying else _balance.assault_opening_population
	var growth := pow(pressure(), 1.55 if flying else _balance.assault_ground_growth)
	var base := mini(cap, AsterBalance.BASE_GROUND_CAP)
	var extra := 0.0
	if not flying and cap > base:
		var ramp := _balance.assault_ramp_time
		extra = (cap - base) * smoothstep(minf(300.0, ramp * 0.8), ramp, elapsed)
	return mini(cap, roundi(lerpf(opening, base, growth) + extra))

func spawn_interval() -> float:
	return lerpf(_balance.assault_opening_interval, _balance.assault_peak_interval, pressure())

func _physics_process(delta: float) -> void:
	if _game.lost:
		return
	elapsed += delta
	if _balance.anubis_enabled and elapsed >= _watch_check:
		_watch_check = elapsed + 1.
		_watch_hive()
	if not _warm_queue.is_empty() and elapsed >= _warm_queue[0][0]:
		AsterFaunaModels.request(_warm_queue.pop_front()[1])
	if _cave_cursor < AsterRedCanyon.ground_size():
		_prepare_cave(_game.get_world_3d())
	_grid_timer -= delta
	if _grid_timer <= 0.0:
		_grid_timer = 0.085
		_rebuild_grid()
	horde.tick()
	if not regular_enabled:
		return
	# A live Leviathan may use free regular slots during the departure lull.
	# Its recruits never consume event tickets or replace dead participants.
	if horde.active and _balance.horde_limit == AsterBalance.MAX_HORDE_CAP and elapsed >= _next_tunnel \
			and not _tunnels.is_empty() and horde.reinforcement_factor(false) <= 0.:
		_next_tunnel = elapsed + _balance.assault_follow_interval
		if ground_count() - horde.living.x < target_population(_regular_ground_cap()):
			_from_tunnel(AsterBug.Kind.GROUND)
	_timer -= delta
	if _timer <= 0.0:
		_timer = spawn_interval() if _spawn_wave(true) else 0.23
	_ground_timer -= delta
	if _ground_timer <= 0.0:
		if not _spawn_wave(false):
			_group_left = 0
			_ground_timer = 0.23
		else:
			_ground_timer = _ground_interval()

func _ground_interval() -> float:
	var peak := _balance.assault_ground_peak
	var pause := lerpf(_balance.assault_ground_interval, peak, pressure())
	if _group_left == 0:
		return pause
	var spacing := _balance.assault_member_interval
	# Another triple can use the same mouths once the first has left.
	if _rush_members % 3 == 0:
		return _balance.assault_follow_interval + _rng.randf_range(0.0, 0.12)
	return spacing

func _spawn_wave(flying: bool) -> bool:
	if flying and _game.daylight.storm_active():
		return false
	# The regular director never refills the horde's temporary quota.
	var cap := _regular_flyer_cap() if flying else _regular_ground_cap()
	var count := flyer_count if flying else ground_count()
	if horde.active and _balance.horde_limit == AsterBalance.MAX_HORDE_CAP:
		count -= horde.living[int(flying)]
	var slots := roundi(target_population(cap, flying) * horde.reinforcement_factor(flying)) - count
	if slots <= 0:
		return false
	if flying:
		var packet := 1 + roundi(pressure() * 6.0)
		return _spawn_flyers(mini(slots, _flyer_rng.randi_range(maxi(1, packet - 1), packet + 1)))
	if _group_left == 0:
		_group_left = mini(slots, _balance.assault_ground_group) - 1
		# Adjacent small refills can join the same sector without reserving slots.
		if elapsed - _rush_start > 5.0 or _rush_members >= _balance.assault_ground_group:
			_approach = Vector2.INF
		if not horde.active and _try_super_tank():
			return true
	else:
		_group_left -= 1
	return _spawn_ground(1)

func _spawn_ground(count: int) -> bool:
	var previous := _special_rng.state
	var kind := _reinforcement_kind(false)
	if count == 1 and kind in [AsterBug.Kind.GROUND, AsterBug.Kind.SHOOTER] and _from_tunnel(kind):
		return true
	var speed := _balance.ground_speed
	match kind:
		AsterBug.Kind.RAM:
			speed = _balance.ram_speed
		AsterBug.Kind.CATAPULT:
			speed = _balance.catapult_speed
		AsterBug.Kind.TANK:
			speed = _balance.tank_speed
	var profiles := PackedVector4Array()
	var routes := _scatter(count, speed, profiles)
	if routes.is_empty():
		_special_rng.state = previous
		return false
	var spawned := false
	for index in routes.size():
		var path := routes[index]
		if index > 0:
			kind = _reinforcement_kind(false)
		var offset := Vector2(_rng.randf_range(-1.7, 1.7), _rng.randf_range(0.0, 1.50))
		var bug := spawn_enemy(path[0], kind, offset)
		if bug != null:
			bug.set_entry_path(path.slice(1), _cave_throat_points(path))
			if kind == AsterBug.Kind.GROUND or kind == AsterBug.Kind.SHOOTER:
				var target := _approach.y + (elapsed - _rush_start) * 0.82 + _rng.randf_range(-0.32, 0.32)
				set_march_rate(bug, profiles[index], target)
			_rush_members += 1
			spawned = true
	return spawned

func set_march_rate(bug: AsterBug, profile: Vector4, target: float) -> void:
	var needed := (target - elapsed) * _balance.ground_speed
	var fraction := clampf((profile.z - needed) / maxf(0.001, profile.z - profile.w), 0.0, 1.0)
	bug.march_scale = lerpf(AsterBalance.MARCH_SLOW, AsterBalance.MARCH_FAST, fraction)

func _cave_throat_points(path: PackedVector3Array) -> int:
	var open_valley := path[0].z - AsterRedCanyon.CAVE_THROAT_DEPTH
	for index in range(1, path.size()):
		if path[index].z <= open_valley:
			return index - 1
	return path.size() - 1

func _try_super_tank() -> bool:
	if elapsed < _next_super_tank or not _game.daylight.special_waves_available():
		return false
	for bug in enemies:
		if bug.kind == AsterBug.Kind.SUPER_TANK:
			return false
	var world: World3D = _game.get_world_3d()
	if not _super_tank_routes_ready:
		_build_super_tank_routes(world)
	var eye: Vector3 = _game.player.eye.global_position
	const SCREENS: Array[Vector3] = [Vector3(0, 1.6, 0), Vector3(-1.3, 2.5, 0), Vector3(1.3, 2.5, 0)]
	for route in _super_tank_routes:
		if not _clear_of_swarm(route[0], []) or not _is_screened(world, eye, route[0], SCREENS):
			continue
		var giant := spawn_enemy(route[0], AsterBug.Kind.SUPER_TANK)
		if giant == null:
			return false
		giant.set_entry_path(route.slice(1))
		_next_super_tank = elapsed + _special_rng.randf_range(_balance.super_tank_interval.x, _balance.super_tank_interval.y)
		_game.notify("В долине замечен сверхтанк")
		return true
	return false

func _build_super_tank_routes(world: World3D) -> void:
	_super_tank_routes_ready = true
	var route := _ground_route(AsterRedCanyon.heavy_route())
	if _entry_is_clear(world, route, 1.82, 1.22):
		_super_tank_routes.append(route)

func _wave_kind(flying: bool) -> AsterBug.Kind:
	var ramp := _balance.air_special_ramp_time if flying else _balance.special_ramp_time
	var progress := smoothstep(_balance.special_start, maxf(_balance.special_start + 1.0, ramp), elapsed)
	if progress <= 0.0:
		return AsterBug.Kind.FLYER if flying else AsterBug.Kind.GROUND
	if flying:
		if not _game.daylight.special_waves_available() or _special_rng.randf() >= _balance.air_special_chance * progress:
			return AsterBug.Kind.FLYER
		return AsterBug.Kind.KAMIKAZE if _special_rng.randf() < _balance.kamikaze_share else AsterBug.Kind.TRANSPORTER
	var tank_weight := smoothstep(_balance.tank_start, _balance.tank_start + 105.0, elapsed) * 0.85
	var other_weight := 2.0 + tank_weight
	if _game.daylight.special_waves_available() and _special_rng.randf() < _balance.special_peak_chance * progress * other_weight / (1.0 + other_weight):
		var roll := _special_rng.randf() * other_weight
		if roll < 1.0:
			return AsterBug.Kind.RAM
		return AsterBug.Kind.CATAPULT if roll < 2.0 else AsterBug.Kind.TANK
	return AsterBug.Kind.SHOOTER if _special_rng.randf() < _balance.shooter_share else AsterBug.Kind.GROUND

func set_thermal(material: ShaderMaterial) -> void:
	_thermal_material = material
	for bug in enemies:
		if is_instance_valid(bug) and bug.hp > 0.0:
			bug.set_thermal(material)

func _reinforcement_kind(flying: bool) -> AsterBug.Kind:
	if _balance.anubis_enabled and elapsed >= _balance.anubis_start and _game.daylight.special_waves_available():
		if flying:
			if _special_rng.randf() < _balance.thunderwing_share * lerpf(.55, 1.25, pressure()):
				return AsterBug.Kind.THUNDERWING
		elif _special_rng.randf() < _balance.anubis_ground_share * lerpf(.55, 1.25, pressure()):
			match _special_rng.randi_range(0, 7):
				0: return AsterBug.Kind.LEVIATHAN
				1, 2: return AsterBug.Kind.STORMCALLER
				3, 4: return AsterBug.Kind.SCAVENGER
				_: return AsterBug.Kind.BURROWER
	return _wave_kind(flying)

func _watch_hive() -> void:
	var player: AsterPlayer = _game.player
	if not player.alive or player.global_position.z < _game.nests[0].z - _balance.hive_notice - 120.:
		return
	for kind: AsterBug.Kind in [AsterBug.Kind.REAPER, AsterBug.Kind.STARBREAKER]:
		if _guard_posts.has(kind) or elapsed < _guard_due.get(kind, 0.):
			continue
		var path := AsterRedCanyon.route(5 if kind == AsterBug.Kind.REAPER else 6)
		var post := mini(_cave_throat_points(path) + 2, path.size() - 1)
		if path[post].distance_to(player.global_position) > _balance.hive_notice or not _clear_of_swarm(path[0], []):
			continue
		var guard := spawn_enemy(path[0], kind)
		if guard != null:
			guard.set_entry_path(path.slice(1, post + 1), post)

func _from_tunnel(kind: AsterBug.Kind) -> bool:
	for mouth in _tunnels:
		if mouth.hp <= 0. or not mouth.tunnel_open:
			continue
		var point: Vector3 = mouth.rig.socket("Maw") - mouth.global_basis.z * 1.8
		point.y = AsterTerrain.surface_height(point.x, point.z) + .06
		if not _clear_of_swarm(point, [], mouth) or not _entry_is_clear(_game.get_world_3d(), PackedVector3Array([point]), .55, .57, AsterArt.SPAWN_SCREEN):
			continue
		if spawn_enemy(point, kind) != null:
			mouth.tunnel_sent += 1
			if horde.active:
				horde.tunnel_recruits += 1
			_game.dust.artillery(point, 1.1)
			return true
	return false

static func make_bug(kind: AsterBug.Kind) -> AsterBug:
	var bug: AsterBug
	match kind:
		AsterBug.Kind.GROUND:
			bug = AsterBug.new()
		AsterBug.Kind.FLYER:
			bug = AsterFlyingBug.new()
		AsterBug.Kind.KAMIKAZE, AsterBug.Kind.TRANSPORTER:
			bug = AsterSpecialFlyer.new()
		AsterBug.Kind.THUNDERWING:
			bug = preload("res://scripts/thunderwing.gd").new()
		AsterBug.Kind.REAPER, AsterBug.Kind.BURROWER, AsterBug.Kind.STARBREAKER, AsterBug.Kind.LEVIATHAN, AsterBug.Kind.STORMCALLER, AsterBug.Kind.SCAVENGER:
			bug = preload("res://scripts/anubis_ground.gd").new()
		_:
			bug = AsterSpecialBug.new()
	return bug

func spawn_enemy(point: Vector3, kind: AsterBug.Kind = AsterBug.Kind.GROUND, formation_offset := Vector2.ZERO) -> AsterBug:
	var flying := kind in [AsterBug.Kind.FLYER, AsterBug.Kind.KAMIKAZE, AsterBug.Kind.TRANSPORTER, AsterBug.Kind.THUNDERWING]
	var guard := kind == AsterBug.Kind.REAPER or kind == AsterBug.Kind.STARBREAKER
	var count := flyer_count if flying else ground_count()
	var cap := flyer_cap() if flying else ground_cap()
	if guard and _guard_posts.has(kind):
		return null
	if not guard and (count >= cap or enemies.size() - guard_count >= active_cap() or (flying and _game.daylight.storm_active())):
		return null
	var bug := make_bug(kind)
	_game.add_child(bug)
	point.y = maxf(point.y, AsterTerrain.surface_height(point.x, point.z) + (0.67 if flying else 0.025))
	bug.global_position = point
	bug.setup(_game, kind, formation_offset)
	if _thermal_material != null:
		bug.set_thermal(_thermal_material)
	bug.died.connect(_remove_enemy)
	enemies.append(bug)
	_cluster_frame = -1
	if flying:
		flyer_count += 1
	elif guard:
		_guard_posts[kind] = bug
		guard_count += 1
	elif kind == AsterBug.Kind.LEVIATHAN:
		_tunnels.append(bug)
	elif kind == AsterBug.Kind.STORMCALLER:
		_callers.append(bug)
	return bug

func ground_flyers_in_storm() -> void:
	for bug in enemies.duplicate():
		if bug is AsterFlyingBug:
			bug.ground_in_storm()

func _spawn_flyers(count: int) -> bool:
	var nests: PackedVector3Array = _game.nests
	var first := _flyer_rng.randi_range(0, nests.size() - 1)
	var spawned := 0
	for attempt in range(nests.size()):
		var point := nests[(first + attempt) % nests.size()]
		if not _clear_of_swarm(point, []):
			continue
		var flyer := spawn_enemy(point, _reinforcement_kind(true)) as AsterFlyingBug
		if flyer == null:
			break
		flyer.launch_from_nest()
		spawned += 1
		if spawned == count:
			break
	return spawned > 0

func _remove_enemy(bug: AsterBug) -> void:
	if enemies.has(bug):
		enemies.erase(bug)
		if bug.horde_number != 0:
			horde.removed(bug)
		_cluster_frame = -1
		if bug is AsterFlyingBug:
			flyer_count -= 1
		elif bug.kind == AsterBug.Kind.REAPER or bug.kind == AsterBug.Kind.STARBREAKER:
			_guard_posts.erase(bug.kind)
			guard_count -= 1
			_guard_due[bug.kind] = elapsed + _balance.guard_restore
			if bug.awards_kill:
				bug_defeated.emit(bug.global_position, bug.kind, bug.killed_by)
			return
		elif bug.kind == AsterBug.Kind.LEVIATHAN:
			_tunnels.erase(bug)
		elif bug.kind == AsterBug.Kind.STORMCALLER:
			_callers.erase(bug)
		if enemies.size() == guard_count:
			_group_left = 0
			_ground_timer = _balance.assault_clear_delay
			_timer = maxf(_timer, _balance.assault_clear_delay)
		if bug.awards_kill:
			bug_defeated.emit(bug.global_position, bug.kind, bug.killed_by)

func _scatter(count: int, speed := 0.0, profiles := PackedVector4Array()) -> Array[PackedVector3Array]:
	var routes: Array[PackedVector3Array] = []
	var eye: Vector3 = _game.player.eye.global_position
	var world: World3D = _game.get_world_3d()
	if count <= 0:
		return routes
	while _cave_cursor < AsterRedCanyon.ground_size():
		_prepare_cave(world)
	var available: Array[int] = []
	for index in _cave_routes.size():
		var point := _cave_routes[index][0]
		if _clear_of_swarm(point, routes) and _is_screened(world, eye, point):
			available.append(index)
	if available.is_empty():
		return routes
	if speed <= 0.0:
		speed = _balance.ground_speed
	# Rotate the lead across the valley. No reservation survives a blocked exit.
	if _approach == Vector2.INF:
		if _lead < 0:
			# Start with room to form up on both sides of the lead.
			var margin := available.size() / 4
			_lead = available[_rng.randi_range(margin, available.size() - margin - 1)]
		else:
			var step := maxi(1, _cave_routes.size() / 3)
			_lead = (_lead + step + _rng.randi_range(-1, 1)) % _cave_routes.size()
		while not available.has(_lead):
			_lead = (_lead + 1) % _cave_routes.size()
		var first := _route_costs[_lead][0]
		_rush_start = elapsed
		_rush_members = 0
		_lanes.clear()
		_approach = Vector2(first.x, elapsed + (first.z + first.w) * 0.5 / _balance.ground_speed)
	var infantry := is_equal_approx(speed, _balance.ground_speed)
	while routes.size() < count and not available.is_empty():
		var best := INF
		var selected := -1
		var branch := 0
		for index in available:
			var costs := _route_costs[index]
			for i in costs.size():
				var path := costs[i]
				var error := absf(elapsed + path.y / speed - _approach.y)
				if infantry:
					# Unreachable time is more costly than a slightly wider sector.
					var eta := _approach.y - _rush_start
					error = absf(eta - clampf(eta, path.w / speed, path.z / speed))
				var cost := absf(path.x - _approach.x) + error * speed + _rng.randf_range(0.0, 3.0)
				for lane in _lanes:
					cost += maxf(0.0, 3.6 - absf(path.x - lane)) * 3.5
				if cost < best:
					best = cost
					selected = index
					branch = i
		var route: PackedVector3Array = _cave_branches[selected][branch]
		available.erase(selected)
		if routes.is_empty() or _clear_of_swarm(route[0], routes):
			routes.append(route)
			profiles.append(_route_costs[selected][branch])
			if _lanes.size() < _balance.assault_ground_group:
				_lanes.append(_route_costs[selected][branch].x)
	return routes

func _prepare_cave(world: World3D) -> void:
	# Validate one authored path or its open branches per physics tick.
	# All 12 × 3 steps finish before the first release at tick 39.
	if _entry_choice < 2:
		var candidate := _cave_route(_cave_cursor, _entry_choice)
		_entry_choice += 1
		if _entry_is_clear(world, candidate, 0.72):
			_checked_paths.append(candidate)
		return
	var alternatives := _checked_paths
	_checked_paths = []
	_entry_choice = 0
	_cave_cursor += 1
	if alternatives.is_empty():
		return
	var route := alternatives[0]
	var branches := _branch_cave_route(world, route)
	if alternatives.size() == 2:
		branches.append(alternatives[1])
	var costs := PackedVector4Array()
	for path in branches:
		costs.append(_route_profile(path))
	_route_costs.append(costs)
	_cave_branches[_cave_routes.size()] = branches
	_cave_routes.append(route)

func _route_profile(path: PackedVector3Array) -> Vector4:
	var exit_z := path[0].z - AsterRedCanyon.CAVE_THROAT_DEPTH
	var result := Vector4.ZERO
	for index in range(1, path.size()):
		var start := path[index - 1]
		var end := path[index]
		if end.z < MEETING_Z and start.z > MEETING_Z:
			end = start.lerp(end, (start.z - MEETING_Z) / (start.z - end.z))
		var length := AsterArt.horizontal(end - start).length()
		var weight := AsterBalance.march_weight((start.z + end.z) * 0.5, exit_z)
		result.x = end.x
		result.y += length
		result.z += length / lerpf(1.0, AsterBalance.MARCH_SLOW, weight)
		result.w += length / lerpf(1.0, AsterBalance.MARCH_FAST, weight)
		if end.z <= MEETING_Z + 0.001:
			break
	return result

func _branch_cave_route(world: World3D, original: PackedVector3Array) -> Array[PackedVector3Array]:
	var variants: Array[PackedVector3Array] = [original]
	var branch_index := original.size() - OPEN_ROUTE_POINTS
	for offset in ROUTE_BRANCHES:
		var candidate := original.duplicate()
		candidate[branch_index] += Vector3(offset.x, 0, offset.y)
		candidate[branch_index + 1] += Vector3(-offset.y * 0.72, 0, offset.x * 0.16)
		if _entry_is_clear(world, candidate.slice(branch_index - 1), 0.98, 0.89):
			# Widen the existing branch earlier, taper back to its authored
			# endpoints. Reject blocked shoulders, keeping the certified centre.
			var first := branch_index - 1
			while first > 0 and original[first].z < 128.0:
				first -= 1
			var lane := candidate.duplicate()
			for i in range(first + 1, branch_index):
				var z := original[i].z
				var width := smoothstep(42.0, 61.0, z) * (1.0 - smoothstep(87.0, 128.0, z))
				lane[i].x += offset.x * 0.62 * width
				lane[i].y = AsterTerrain.surface_height(lane[i].x, z) + 0.06
			if _entry_is_clear(world, lane.slice(first), 0.98, 0.89):
				candidate = lane
			variants.append(candidate)
	return variants

func _cave_route(index: int, variation := 0) -> PackedVector3Array:
	return _ground_route(AsterRedCanyon.route(index, variation))

func _ground_route(route: PackedVector3Array) -> PackedVector3Array:
	for index_route in range(route.size()):
		var point := route[index_route]
		point.y = AsterTerrain.surface_height(point.x, point.z) + 0.06
		route[index_route] = point
	return route

func _entry_is_clear(world: World3D, route: PackedVector3Array, clearance := 0.55, ray_height := 0.57, obstacle_mask := AsterArt.SPAWN_SCREEN) -> bool:
	var lift := Vector3.UP * ray_height
	var previous := route[0]
	var step := _entry_floor(world, previous, Vector3.ZERO)
	if step == Vector3.INF:
		return false
	for index in range(1, maxi(2, route.size())):
		var goal := route[index] if index < route.size() else previous + Vector3.FORWARD * 5.0
		var travel := AsterArt.horizontal(goal - previous)
		var direction := travel.normalized()
		var width := direction.cross(Vector3.UP) * clearance
		var left := lift - width
		var right := lift + width
		var intervals := maxi(1, ceili(travel.length() / ENTRY_STEP))
		# In the open valley one empty volume can certify all three lanes.
		# Always test the floor, including the slope at each original sample.
		var bounds := AABB()
		var clear := false
		if obstacle_mask == AsterArt.SPAWN_SCREEN and intervals >= 6:
			bounds = AABB(previous, Vector3.ZERO).expand(goal).grow(2.0)
			_entry_box.size = bounds.grow(clearance + ray_height + 0.1).size
			_entry_query.transform = Transform3D(Basis.IDENTITY, bounds.get_center())
			clear = world.direct_space_state.intersect_shape(_entry_query, 1).is_empty()
		for sample in range(1, intervals + 1):
			var next := _entry_floor(world, previous.lerp(goal, float(sample) / intervals), direction)
			if next == Vector3.INF:
				return false
			if clear and bounds.has_point(step) and bounds.has_point(next):
				step = next
				continue
			if not AsterArt.ray(world, step + left, next + left, obstacle_mask).is_empty() \
					or not AsterArt.ray(world, step + lift, next + lift, obstacle_mask).is_empty() \
					or not AsterArt.ray(world, step + right, next + right, obstacle_mask).is_empty():
				return false
			step = next
		previous = goal
	return true

func rock_detour(at: Vector3, goal: Vector3, normal: Vector3, clearance: float) -> PackedVector3Array:
	var world: World3D = _game.get_world_3d()
	var forward := AsterArt.horizontal(goal - at).normalized()
	var tangent := normal.cross(Vector3.UP).normalized()
	if tangent.dot(forward) < 0.0:
		tangent = -tangent
	var lift := maxf(0.57, clearance * 0.78)
	for distance: float in [3.6, 6.8, 11.0]:
		for side: float in [1.0, -1.0]:
			var corner := at + normal * (clearance + 0.52) + tangent * (distance * side)
			var beyond := corner + forward * (distance + 1.9)
			var route := PackedVector3Array([at, corner, beyond])
			if _entry_is_clear(world, route, clearance, lift, AsterArt.SOLID):
				return route.slice(1)
	# A side probe can start inside a rock when the beetle is already touching it.
	for away: Vector3 in [-forward, normal]:
		var retreat := at + away * (clearance + 1.45)
		retreat.y = AsterTerrain.surface_height(retreat.x, retreat.z)
		if not AsterArt.ray(world, at + Vector3.UP * lift, retreat + Vector3.UP * lift, AsterArt.SOLID).is_empty():
			continue
		var side_step := forward.cross(Vector3.UP)
		for distance: float in [3.6, 6.8, 11.0]:
			for side: float in [1.0, -1.0]:
				var corner := retreat + side_step * (distance * side)
				var beyond := corner + forward * (distance + 2.3)
				if _entry_is_clear(world, PackedVector3Array([retreat, corner, beyond]), clearance, lift, AsterArt.SOLID):
					return PackedVector3Array([retreat, corner, beyond])
	return PackedVector3Array()

func _entry_floor(world: World3D, point: Vector3, direction: Vector3) -> Vector3:
	point.y = AsterTerrain.surface_height(point.x, point.z)
	var floor_hit := AsterArt.ray(world, point + Vector3.UP * 0.6, point + Vector3.DOWN * 0.24, AsterArt.SOLID)
	if floor_hit.is_empty() or floor_hit.position.y > point.y + 0.14:
		return Vector3.INF
	var normal: Vector3 = floor_hit.normal
	if normal.y < ENTRY_FLOOR_NORMAL and normal.dot(direction) < -0.08:
		return Vector3.INF
	return floor_hit.position

func _cell(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / CELL_SIZE), floori(point.z / CELL_SIZE))

# Spatial sweep for both artillery families. The order of the caller's
# candidates stays intact so equal scores still favour the first live bug.
static func cluster_sizes(positions: PackedVector3Array, radius_squared: float) -> PackedInt32Array:
	var counts := PackedInt32Array()
	counts.resize(positions.size())
	counts.fill(1)
	if positions.size() >= 192 and radius_squared > 0.:
		# Visit each pair once. XZ cells reject distant pairs only.
		# The final check still uses all three coordinates and a strict radius.
		var size := sqrt(radius_squared) * 1.000001
		var bins := {}
		for i in positions.size():
			var p := positions[i]
			var key := Vector2i(floori(p.x / size), floori(p.z / size))
			for delta in NEIGHBORS:
				var members: Variant = bins.get(key + delta)
				if members != null:
					for j: int in members:
						if p.distance_squared_to(positions[j]) < radius_squared:
							counts[i] += 1
							counts[j] += 1
			if not bins.has(key):
				bins[key] = []
			bins[key].append(i)
		return counts
	var by_x: Array[Vector2] = []
	for index in range(positions.size()):
		by_x.append(Vector2(positions[index].x, index))
	by_x.sort()
	var radius := sqrt(radius_squared)
	for left in range(by_x.size()):
		var index := int(by_x[left].y)
		var point := positions[index]
		for right in range(left + 1, by_x.size()):
			if by_x[right].x - point.x >= radius:
				break
			var neighbor := int(by_x[right].y)
			if point.distance_squared_to(positions[neighbor]) < radius_squared:
				counts[index] += 1
				counts[neighbor] += 1
	return counts

func ground_clusters(candidates: Array, radius_squared: float) -> Dictionary[AsterBug, int]:
	var live_roster := is_same(candidates, enemies)
	var frame := Engine.get_physics_frames()
	if live_roster and _cluster_frame == frame and _cluster_radius_squared == radius_squared:
		return _ground_clusters
	var ground: Array[AsterBug] = []
	var positions := PackedVector3Array()
	for bug: AsterBug in candidates:
		if is_instance_valid(bug) and bug.is_rocket_target():
			ground.append(bug)
			positions.append(bug.global_position)
	var counts := cluster_sizes(positions, radius_squared)
	var result: Dictionary[AsterBug, int] = {}
	for index in range(ground.size()):
		result[ground[index]] = counts[index]
	if live_roster:
		_cluster_frame = frame
		_cluster_radius_squared = radius_squared
		_ground_clusters = result
	return result

static func _in_base(bug: AsterBug, at: Vector3) -> bool:
	if bug.hp <= 0.0 or bug.state == &"carried" or bug.state == &"transport_fall":
		return false
	if at.z < BASE_REAR_Z or at.x < -AsterTerrain.FRONT_HALF_WIDTH or at.x > BASE_EAST_X:
		return false
	# The curved side sections are ahead of the centre gate. A ground bug
	# chasing the operator back out can still have the old "inside" state.
	if not AsterCanyonFortress.behind_inner_wall(at):
		return false
	# Enemies pursuing the player and passengers landing in the yard need not
	# have switched to the bunker route. Ignore high overflights and the airlock.
	if bug.is_airborne():
		return at.y < AsterCommandLift.FLOOR_Y or bug.state == &"dive"
	var deck := 10.184 * AsterRedCanyon.SOURCE_SCALE if at.x > 4.68 else AsterTerrain.BUNKER_GATE.y
	return bug.state == &"inside" or bug.state == &"ramp" or at.y >= deck - 0.5 \
		or (absf(at.x) <= 1.4 and at.z < AsterTerrain.FRONT_Z - 0.5)

func _rebuild_grid() -> void:
	_cells.clear()
	_neighborhoods.clear()
	_airborne.clear()
	_grid_has_tank = false
	_tank_neighborhoods.clear()
	_dense_march = ground_count() >= DENSE_GROUND
	var flight_positions := PackedVector3Array()
	# The grid pass is synchronous. Preserve source order on ties and
	# evaluate each field once, even when thousands of actors share it.
	var clouds: Array[AsterBug] = []
	var centers := PackedVector3Array()
	var cores := PackedFloat64Array()
	for source in _callers:
		if source.veil_radius > 0.:
			clouds.append(source)
			centers.append(source.global_position)
			cores.append(source.veil_core_squared())
	var intruder := false
	for bug in enemies:
		var at := bug.global_position
		if bug.state == &"burrowing":
			continue
		if not _callers.is_empty():
			bug.veil_source = null
			var nearest := INF
			for i in clouds.size():
				var distance_sq := at.distance_squared_to(centers[i])
				if distance_sq < cores[i] and distance_sq < nearest:
					nearest = distance_sq
					bug.veil_source = clouds[i]
		if not intruder and at.z < AsterTerrain.FLANK_PASS_Z:
			intruder = _in_base(bug, at)
		if bug is AsterFlyingBug and bug.state != &"launch":
			bug.air_drift = Vector3.ZERO
			_airborne.append(bug)
			flight_positions.append(at)
		var cell := _cell(at)
		if (_dense_march or not _grid_has_tank) and bug.is_tank():
			_grid_has_tank = true
			if _dense_march:
				# Exactly the same set of query cells as _nearby, including
				# stale membership until the next regular grid rebuild.
				for offset in NEIGHBORS:
					_tank_neighborhoods[cell - offset] = true
		var occupants: Variant = _cells.get(cell)
		if occupants == null:
			var first_occupant: Array[AsterBug] = [bug]
			_cells[cell] = first_occupant
		else:
			occupants.append(bug)
	if intruder != _intrusion:
		_intrusion = intruder
		intrusion_changed.emit(intruder)
	if flight_positions.size() >= 96:
		_separate_aircraft(flight_positions)
		return
	for index in range(_airborne.size()):
		var first := _airborne[index]
		var at := flight_positions[index]
		for neighbor in range(index + 1, _airborne.size()):
			var distance_sq := at.distance_squared_to(flight_positions[neighbor])
			if distance_sq >= AIR_SPACING * AIR_SPACING:
				continue
			var distance := sqrt(distance_sq)
			var offset := flight_positions[neighbor] - at
			var away := -offset / distance if distance > 0.01 else Vector3.RIGHT
			var separation := away * (2.7 * (1.0 - distance / AIR_SPACING))
			first.air_drift += separation
			var second := _airborne[neighbor]
			second.air_drift -= separation

# Sphere broad phase in XZ, with the original pair order per actor.
# Scanning the small roster directly costs less than building this index.
func _separate_aircraft(positions: PackedVector3Array) -> void:
	var size := positions.size()
	var bins: Dictionary[Vector2i, Array] = {}
	var nearby: Array[int] = []
	for j in size:
		var at := positions[j]
		var key := Vector2i(floori(at.x / AIR_SPACING), floori(at.z / AIR_SPACING))
		nearby.clear()
		for offset in NEIGHBORS:
			var group: Variant = bins.get(key + offset)
			if group != null:
				for i: int in group:
					if positions[i].distance_squared_to(at) < AIR_SPACING * AIR_SPACING:
						nearby.append(i)
		nearby.sort()
		var second := _airborne[j]
		for i in nearby:
			var offset := at - positions[i]
			var distance := sqrt(offset.length_squared())
			var away := -offset / distance if distance > 0.01 else Vector3.RIGHT
			var separation := away * (2.7 * (1.0 - distance / AIR_SPACING))
			_airborne[i].air_drift += separation
			second.air_drift -= separation
		if not bins.has(key):
			bins[key] = []
		bins[key].append(j)

func can_dive_at_player() -> bool:
	var diving := 0
	for bug in _airborne:
		if is_instance_valid(bug) and bug.state == &"dive" and bug._victim == _game.player:
			diving += 1
			if diving >= PLAYER_DIVE_LIMIT:
				return false
	return true

# Cache membership only, in the same x/z and spawn order used for steering.
# Actors can move, die or cross cells between grid updates.
func _nearby(cell: Vector2i) -> Array[AsterBug]:
	var cached: Variant = _neighborhoods.get(cell)
	if cached != null:
		return cached
	var nearby: Array[AsterBug] = []
	for offset in NEIGHBORS:
		var occupants: Variant = _cells.get(cell + offset)
		if occupants != null:
			nearby.append_array(occupants)
	_neighborhoods[cell] = nearby
	return nearby

func spacing_velocity(bug: AsterBug, direction: Vector3) -> Vector3:
	var at := bug.global_position
	var cell := _cell(at)
	var nearby := _nearby(cell)
	if nearby.is_empty() or (nearby.size() == 1 and nearby[0] == bug):
		return direction
	var lateral := Vector3(-direction.z, 0, direction.x)
	var steer := 0.0
	var brake := 0.0
	# Most horde cells contain only light actors. Reject distant pairs
	# before dispatching any neighbour methods, preserving traversal order.
	var tank := bug.is_tank()
	var mixed := not tank and _grid_has_tank and (not _dense_march or _tank_neighborhoods.has(cell))
	var limit := TANK_SPACING * TANK_SPACING if tank or mixed else SPACING * SPACING
	for other in nearby:
		if other == bug or not is_instance_valid(other) or other.hp <= 0.0:
			continue
		var offset := other.global_position - at
		if absf(offset.y) > 0.8:
			continue
		offset.y = 0.0
		var distance_sq := offset.length_squared()
		if distance_sq >= limit:
			continue
		var clearance := TANK_SPACING if tank else SPACING
		if mixed:
			if other.is_tank():
				clearance = TANK_SPACING
			elif distance_sq >= SPACING * SPACING:
				continue
		var distance := sqrt(distance_sq)
		var closeness := 1.0 - distance / clearance
		var across := offset.dot(lateral)
		var ahead := offset.dot(direction)
		# For directly aligned neighbors, opposite choices open up the column.
		var side := signf(across) if absf(across) > 0.16 else (1.0 if bug.get_instance_id() < other.get_instance_id() else -1.0)
		steer -= side * closeness
		if ahead > 0.0:
			brake = maxf(brake, closeness * (1.0 - absf(across) / clearance))
	return direction * (1.0 - brake * 0.53) + lateral * clampf(steer, -0.63, 0.63)

func _is_screened(world: World3D, eye: Vector3, point: Vector3, offsets: Array[Vector3] = GROUND_SCREEN_OFFSETS) -> bool:
	if not _game.player.alive:
		return true
	return screened_from_camera(world, eye, point, offsets)

func screened_from_camera(world: World3D, eye: Vector3, point: Vector3, offsets: Array[Vector3] = GROUND_SCREEN_OFFSETS) -> bool:
	if eye.distance_squared_to(point) < MIN_SPAWN_DISTANCE * MIN_SPAWN_DISTANCE:
		return false
	var windows: Array[RID] = _game.command_lift.window_bodies
	for offset in offsets:
		if AsterArt.ray(world, eye, point + offset, AsterArt.SOLID | AsterArt.SPAWN_SCREEN | AsterArt.HIVE_SCREEN, false, windows).is_empty():
			return false
	return true

func _clear_of_swarm(point: Vector3, routes: Array[PackedVector3Array], origin: AsterBug = null) -> bool:
	for route in routes:
		if route[0].distance_squared_to(point) < 5.0:
			return false
	for bug in enemies:
		if bug != origin and bug.global_position.distance_squared_to(point) < 4.4:
			return false
	return true
