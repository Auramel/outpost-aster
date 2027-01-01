extends Node3D
## Vertical launch from the fleet deck, powered orbit and return to the same berth.
## Keep assignment separate from flight state so a redirect survives landing and service.

const Config := preload("res://scripts/fleet_config.gd")
const Models := preload("res://scripts/fleet_models.gd")
const AIRFRAME_LAYER := 1 << 16
enum Phase { BERTH, CLIMB, TRANSIT, PATROL, HOME, DESCENT, REFUEL }
var sand := preload("res://scripts/drone_weather.gd").new()
var title := "БР-03"
var hp := 100.
var max_hp := 100.
var _service: CollisionObject3D

func attack_position() -> Vector3:
	return global_position

func closest_point(point: Vector3) -> Vector3:
	return global_position + (point - global_position).limit_length(.47)

func damage(amount: float, _penetration: float) -> void:
	hp = maxf(1., hp - amount)

func repair(amount: float) -> bool:
	if hp >= max_hp or amount <= 0.:
		return false
	hp = minf(max_hp, hp + amount)
	return true

var phase := Phase.BERTH
var destination := Vector2.INF
var fuel := Config.PATROL_TIME
var service_left := 0.0
var acquired := false
var motion := Vector3.ZERO
var storm := false
var offset := Vector2.ZERO
var _angle := 0.0
var _rig: Node3D
var _azimuth: Node3D
var _sensor: Node3D
var _anchor: Node3D
var _turn := 0.0

func setup(deck: Node3D) -> void:
	name = "CommanderScout"
	_service = AsterArt.collider(self, Vector3(1.7, .85, 1.7), Vector3.ZERO, 0, self, true)
	position = Config.SCOUT_BERTH
	Models.berth(deck, Config.SCOUT_BERTH - Vector3.UP * .98, 4.65, 4.70, Models.Kind.SCOUT)
	_anchor = Node3D.new()
	add_child(_anchor)
	_rig = Models.build(_anchor, Models.Kind.SCOUT)
	for part: MeshInstance3D in _rig.find_children("*", "MeshInstance3D", true, false):
		part.layers = AIRFRAME_LAYER
	AsterOperatorSurface.scout(self)
	_azimuth = _rig.get_node("Azimuth")
	_sensor = _azimuth.get_node("Sensor")
	hide()

func status() -> String:
	if sand.down:
		return "Аварийная посадка · РМ-4 / КСМ"
	if not acquired:
		return "Нет в парке"
	match phase:
		Phase.CLIMB: return "Взлёт"
		Phase.TRANSIT: return "Выход на точку"
		Phase.PATROL: return "Патруль"
		Phase.HOME: return "Возврат · буря" if storm else "Возврат на базу"
		Phase.DESCENT: return "Посадка"
		Phase.REFUEL: return "Заправка   %s" % AsterUI.timer(service_left)
	return "Задержан · буря" if storm else "На площадке"

func buy() -> void:
	acquired = true
	show()

func assign(at: Vector2) -> void:
	destination = at
	offset = Vector2.ZERO
	if phase in [Phase.TRANSIT, Phase.PATROL]:
		_set_course()
	elif phase == Phase.BERTH and not storm:
		phase = Phase.CLIMB

func _set_course() -> void:
	phase = Phase.TRANSIT
	var radial := Vector2(position.x, position.z) - destination
	_angle = radial.angle() if radial.length_squared() > .001 else 0.0

func engine_running() -> bool:
	return acquired and phase not in [Phase.BERTH, Phase.REFUEL]

func airborne() -> bool:
	return phase in [Phase.TRANSIT, Phase.PATROL] or (phase == Phase.HOME and position.y > Config.PATROL_HEIGHT - 1)

func _fly_to(goal: Vector3, speed: float, delta: float) -> bool:
	var heading := AsterArt.horizontal(goal - position)
	if heading.length_squared() > .001:
		var course := atan2(-heading.x, -heading.z)
		var prev := rotation.y
		rotation.y = rotate_toward(prev, course, delta * 2.45)
		_turn = clampf(angle_difference(prev, rotation.y) / delta, -.84, .84)
	position = position.move_toward(goal, delta * sand.speed(goal - position, speed))
	return position.is_equal_approx(goal)

func tick(delta: float, in_storm: bool) -> void:
	storm = in_storm and Config.RECALL_IN_STORM
	if not acquired or delta <= 0.0:
		return
	var offline := sand.down
	if "game" in get_parent() and sand.update(self, get_parent().game, delta, engine_running()):
		if not offline or not _service.collision_layer:
			_service.set_deferred(&"collision_layer", AsterArt.SERVICE_POINT)
		motion = Vector3.ZERO
		return
	if _service.collision_layer:
		_service.set_deferred(&"collision_layer", 0)
	var before := position
	if phase in [Phase.CLIMB, Phase.TRANSIT, Phase.PATROL]:
		if phase != Phase.CLIMB:
			fuel = maxf(0.0, fuel - delta)
		if fuel <= 0.0 or storm:
			phase = Phase.DESCENT if phase == Phase.CLIMB else Phase.HOME
	var base := Config.SCOUT_BERTH
	var overhead := Vector3(base.x, Config.PATROL_HEIGHT, base.z)
	if phase == Phase.PATROL:
		_angle = fposmod(_angle + delta * Config.PATROL_SPEED / Config.PATROL_RADIUS, TAU)
	var orbit := destination + Vector2.from_angle(_angle) * Config.PATROL_RADIUS
	var route := Vector3(orbit.x, Config.PATROL_HEIGHT, orbit.y)
	_turn = 0.0
	match phase:
		Phase.BERTH:
			if not storm and destination.is_finite():
				phase = Phase.CLIMB
		Phase.CLIMB:
			if _fly_to(overhead, Config.CLIMB_SPEED, delta):
				_set_course()
		Phase.TRANSIT:
			if _fly_to(route, Config.TRAVEL_SPEED, delta):
				phase = Phase.PATROL
		Phase.PATROL:
			_fly_to(route, Config.PATROL_SPEED, delta)
		Phase.HOME:
			if _fly_to(overhead, Config.TRAVEL_SPEED, delta):
				phase = Phase.DESCENT
		Phase.DESCENT:
			rotation.y = rotate_toward(rotation.y, 0.0, delta * 2.2)
			if _fly_to(base, Config.CLIMB_SPEED, delta):
				phase = Phase.REFUEL
				service_left = Config.REFUEL_TIME
		Phase.REFUEL:
			service_left = maxf(0.0, service_left - delta)
			if service_left <= 0.0:
				fuel = Config.PATROL_TIME
				phase = Phase.BERTH
	motion = (position - before) / delta
	_anchor.rotation.z = move_toward(_anchor.rotation.z, _turn * .41, delta * .88)
	if not airborne():
		_azimuth.rotation.y = rotate_toward(_azimuth.rotation.y, 0.0, delta * 3)
		_sensor.rotation.x = move_toward(_sensor.rotation.x, 0.0, delta * 2)

func aim(camera: Camera3D, zoom: float) -> void:
	if not airborne():
		return
	var here := Vector2(position.x, position.z)
	# Limit the transit look-ahead before adding the operator's ground offset.
	var focus := here + (destination - here).limit_length(Config.PATROL_RADIUS) + offset
	var target := Vector3(focus.x, AsterTerrain.surface_height(focus.x, focus.y), focus.y)
	# The body banks independently. Resolve the world look ray in the mount's frame.
	var direction := _rig.to_local(target) - _azimuth.position
	_azimuth.rotation.y = atan2(direction.x, direction.z)
	_sensor.rotation.x = atan2(-direction.y, Vector2(direction.x, direction.z).length())
	camera.global_position = _sensor.to_global(Vector3(0, 0, .239))
	# Level the image against world up, independent of orbit heading and bank.
	# Hold the last heading if a new destination falls directly under the lens.
	var up := Vector3.UP
	if AsterArt.horizontal(target - camera.global_position).length_squared() < .0001:
		up = AsterArt.horizontal(camera.global_basis.y).normalized()
		if up.is_zero_approx():
			up = Vector3.FORWARD
	camera.look_at(target, up)
	camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(Config.SENSOR_FOV * .5)) / zoom))
