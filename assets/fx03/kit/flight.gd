## Адаптер отрисовки уже существующего Round. Никогда не записывать позу обратно в физику.
extends RefCounted
const Flash = preload("flash.gd")
const MODELS := [
	preload("ammo/t4.glb"), preload("ammo/t4_cluster.glb"),
	preload("ammo/t5.glb"), preload("ammo/t5_he.glb")
]
const LIMIT := 16
const NEAR_SQ := 30.0 * 30.0
const JOIN := 7.0
const ROCKET_LENGTH := .78
const SHELL_LENGTH := .56
const TRAIL_STEP := .14
const TRAIL_STOP := 1.15
const ENGINE := 4
const TRACER := 5
var _batches: Array[MultiMesh] = []
var _counts := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _drawn := 0

## После Flash.prepare(Burst.ATLAS). Координаты мировые, корень с единичной трансформацией.
func setup(root: Node3D, tracer: Script) -> void:
	assert(_batches.is_empty() and Flash.engine != null)
	for i in MODELS.size():
		var model: Node = MODELS[i].instantiate()
		var child := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var mesh := child.mesh
		model.free()
		var material := mesh.surface_get_material(0) as StandardMaterial3D
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = false
		_batch(root, mesh, "Fx03Body%d" % i)
	_batch(root, Flash.engine, "Fx03Motor")
	_batch(root, tracer.build(1.0, .0924), "Fx03Tracer", true)

func _batch(root: Node3D, mesh: Mesh, label: String, colored := false) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colored
	mm.mesh = mesh
	mm.instance_count = LIMIT
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.multimesh = mm
	root.add_child(node)
	_batches.append(mm)

## origin — нос, −Z — касательная. Т4 выходит вдоль оси стартовой ячейки.
## После 7 м и на всём пути Т5 поза в точности следует физике.
static func pose(rocket: bool, point: Vector3, direction: Vector3, traveled: float,
		marker_point := Vector3.ZERO, marker_axis := Vector3.ZERO) -> Transform3D:
	var axis := direction.normalized()
	var nose := point
	if rocket and traveled < JOIN and marker_point.is_finite() and marker_axis.is_finite() \
			and not marker_axis.is_zero_approx():
		var start := marker_axis.normalized()
		var guide := marker_point + start * traveled
		var u := clampf((traveled - ROCKET_LENGTH) / (JOIN - ROCKET_LENGTH), 0.0, 1.0)
		var weight := u * u * (3.0 - 2.0 * u)
		var slope := 6.0 * u * (1.0 - u) / (JOIN - ROCKET_LENGTH)
		var tangent := start.lerp(axis, weight) + (point - guide) * slope
		if not tangent.is_zero_approx():
			axis = tangent.normalized()
		nose = guide.lerp(point, weight)
	if axis.is_zero_approx():
		axis = Vector3.FORWARD
	return Transform3D(Basis.looking_at(axis, Vector3.RIGHT if absf(axis.y) >= .98 else Vector3.UP), nose)

## После успешного шага ещё живой ракеты и прибавления step к flight_age.
## Отказ вне кадра или нехватка квоты пропускают пробу навсегда.
static func offer_trail(bullet, delta: float, budget: RefCounted, distance_sq: float, visible: bool) -> bool:
	if delta <= 0.0 or bullet.flight_age > TRAIL_STOP:
		return false
	bullet.trail_left -= delta
	if bullet.trail_left > .00001:
		return false
	bullet.trail_left = TRAIL_STEP + fmod(minf(0.0, bullet.trail_left), TRAIL_STEP)
	if bullet.traveled <= ROCKET_LENGTH or not visible:
		return false
	return budget.request(true, distance_sq, true)

func begin() -> void:
	_counts.fill(0)
	_drawn = 0

## Вызов только для уже учтённого в MAX_TRACERS выстрела после пропуска нулевого пути.
## false означает один обычный заострённый трассер, без второй копии модели.
func push(rocket: bool, special: bool, shot: Transform3D, traveled: float, age: float,
		tint: Color, distance_sq: float) -> bool:
	if distance_sq > NEAR_SQ or _drawn >= LIMIT or traveled <= .001:
		return false
	var kind := (0 if rocket else 2) + int(special)
	var length := ROCKET_LENGTH if rocket else SHELL_LENGTH
	var rotation := shot.basis * Basis(Vector3.RIGHT, -PI * .5)
	var center := shot.origin + shot.basis.z * (.5 * length)
	_batches[kind].set_instance_transform(_counts[kind], Transform3D(rotation, center))
	_counts[kind] += 1
	_drawn += 1
	var room := traveled - length
	if room <= .001:
		return true
	var tail := shot.origin + shot.basis.z * length
	if rocket:
		var burn := minf(room, lerpf(.82, .40, smoothstep(0.0, .42, age)))
		var flame := shot.basis.scaled_local(Vector3(1.0, 1.0, burn))
		_batches[ENGINE].set_instance_transform(_counts[ENGINE], Transform3D(flame, tail))
		_counts[ENGINE] += 1
	else:
		var trail := minf(room, 2.15 * (1.36 if special else 1.0) - length)
		var width := 1.66 if special else 1.0
		var streak := shot.basis.scaled_local(Vector3(width, width, trail))
		var pivot := tail + shot.basis.z * (.5 * trail)
		_batches[TRACER].set_instance_transform(_counts[TRACER], Transform3D(streak, pivot))
		_batches[TRACER].set_instance_color(_counts[TRACER], tint)
		_counts[TRACER] += 1
	return true

## Даже при пустом списке выстрелов, чтобы последний снаряд не зависал в воздухе.
func finish() -> void:
	for i in _batches.size():
		_batches[i].visible_instance_count = _counts[i]
