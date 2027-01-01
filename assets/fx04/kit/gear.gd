## FX-04. World accents for confirmed operator events only.
## One additive, depth-tested MultiMesh. Its origin is the world origin.
extends RefCounted

const LIMIT := 96
const BEAM_TIME := .13
const CHIP_TIME := .115
const FRAG_TIME := .23
const PULSE_TIME := .275

class Accent:
	var age := INF
	var at := Vector3.ZERO
	var axes := Basis.IDENTITY
	var pulse := false
	var radius := 0.0

var _batch := MultiMesh.new()
var _used := 0
var _beam_age := INF
var _count := 0
var _main := false
var _origin := Vector3.ZERO
var _points := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var _chip := Accent.new()
var _stab := false
var _armor := false
var _impacts: Array[Accent] = [Accent.new(), Accent.new()]

func setup(root: Node3D) -> void:
	assert(_batch.mesh == null)
	_batch.transform_format = MultiMesh.TRANSFORM_3D
	_batch.use_colors = true
	_batch.mesh = _ribbon()
	_batch.instance_count = LIMIT
	_batch.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.name = "Fx04Gear"
	node.multimesh = _batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	root.add_child(node)
	node.top_level = true
	node.global_transform = Transform3D.IDENTITY

## Preserve the distinction between the selected target and area-only work.
## Return the number of drawable contacts, never a gameplay success flag.
func repair(origin: Vector3, contacts: PackedVector3Array, primary_worked: bool) -> int:
	release()
	if not origin.is_finite():
		return 0
	_origin = origin
	track(contacts, primary_worked)
	if _count > 0:
		_beam_age = 0.0
	return _count

## Refresh the endpoints of a live pulse without restarting its clock.
func track(contacts: PackedVector3Array, primary_worked: bool) -> void:
	_main = false
	_count = 0
	for i in mini(contacts.size(), 3 if primary_worked else 2):
		var hit := contacts[i]
		if not hit.is_finite() or _origin.distance_squared_to(hit) < .0001:
			continue
		if i == 0 and primary_worked:
			_main = true
		_points[_count] = hit
		_count += 1

func repairing() -> bool:
	return _count > 0

func release() -> void:
	_count = 0
	_main = false
	_beam_age = INF

## Emit once on a real K-9 contact. right is the camera's world-space X.
func blade(point: Vector3, normal: Vector3, right: Vector3, stab: bool, armored: bool) -> void:
	if not point.is_finite() or not right.is_finite() or not _valid(normal):
		return
	var n := normal.normalized()
	var x := right.slide(n).normalized()
	if x.is_zero_approx():
		x = _basis(n).x
	_chip.at = point + n * .008
	_chip.axes = Basis(x, n.cross(x), n)
	_chip.age = 0.0
	_stab = stab
	_armor = armored

## Call once after the existing impact. Saturation sheds only this extra accent.
func grenade(point: Vector3, normal: Vector3, pulse: bool, radius: float) -> bool:
	if not point.is_finite() or not _valid(normal) or not is_finite(radius) or radius <= 0.0:
		return false
	for hit in _impacts:
		if hit.age != INF:
			continue
		hit.at = point + normal.normalized() * .075
		hit.axes = _basis(normal.normalized())
		hit.radius = minf(radius, 8.0)
		hit.pulse = pulse
		hit.age = 0.0
		return true
	return false

## Supply an updated RM-4 tip, or INF when the tool is inactive.
func tick(delta: float, tip_world: Vector3, sustained := false) -> void:
	if _count == 0 and _chip.age == INF and _impacts[0].age == INF and _impacts[1].age == INF:
		if _used:
			_used = 0
			_batch.visible_instance_count = 0
		return
	var dt := maxf(delta, 0.0)
	_used = 0
	if _count:
		_beam_age += dt
		if not tip_world.is_finite() or (_beam_age >= BEAM_TIME and not sustained):
			release()
		else:
			_origin = tip_world
			if sustained:
				_beam_age = fmod(_beam_age, BEAM_TIME)
			_repair_pass(_beam_age / BEAM_TIME, sustained)
	if _chip.age != INF:
		_chip.age += dt
		if _chip.age < CHIP_TIME:
			_blade_pass(_chip.age / CHIP_TIME)
		else:
			_chip.age = INF
	for hit in _impacts:
		if hit.age == INF:
			continue
		hit.age += dt
		if hit.pulse and hit.age < PULSE_TIME:
			_pulse_pass(hit, hit.age / PULSE_TIME)
		elif not hit.pulse and hit.age < FRAG_TIME:
			_frag_pass(hit, hit.age / FRAG_TIME)
		else:
			hit.age = INF
	if _used != _batch.visible_instance_count:
		_batch.visible_instance_count = _used

func reset() -> void:
	release()
	_chip.age = INF
	for hit in _impacts:
		hit.age = INF
	_used = 0
	_batch.visible_instance_count = 0

func _repair_pass(t: float, sustained: bool) -> void:
	var gain := 1.0 if sustained else 1.0 - smoothstep(.60, 1.0, t)
	var head := .08 + .9 * smoothstep(0.0, .78, t)
	var muzzle := false
	for i in _count:
		var hit := _points[i]
		var offset := hit - _origin
		if offset.length_squared() < .0001:
			continue
		var d := offset.normalized()
		var central := _main and i == 0
		var cyan := Color(.12, .80, 1.0) if central else Color(.11, .38, .68)
		var width := .023 if central else .013
		if not muzzle:
			# One emitter for all branches. Even a very short beam stays inside the contact.
			var end := _origin + d * minf(.041, offset.length())
			_line(_origin, end, .057, Color(.46, .94, 1.0), gain * .74)
			muzzle = true
		_line(_origin, hit, width * 1.9, cyan, .26 * gain)
		_line(_origin, hit, width * .54, cyan, .89 * gain)
		_line(_origin + offset * maxf(0.0, head - .12), _origin + offset * head,
				width * .85, Color(.76, 1.0, 1.0) if central else cyan, gain)
		var at := hit - d * .007
		var axes := _basis(d)
		var scale := .048 if central else .028
		for j in (4 if central else 2):
			var a := j * 2.4 + t * .38 + i
			var out := (axes.x * cos(a) + axes.y * sin(a) - d * .42) * scale
			_line(at, at + out * (.68 + t), width * .48, Color(.45, .90, 1.0) if central else cyan, gain)

func _blade_pass(t: float) -> void:
	var n := _chip.axes.z
	var x := _chip.axes.x
	var y := _chip.axes.y
	var amber := Color(1.0, .66, .23) if _armor else Color(.58, .36, .12)
	var origin := _chip.at
	var gain := 1.0 - smoothstep(.13, 1.0, t)
	for j in (3 if _stab else 5):
		var a := j * TAU / 3.0 if _stab else 2.38 + .29 * j
		var spark := x * cos(a) + y * sin(a)
		var travel := spark * (.046 if _stab else .12) + n * (.086 if _stab else .045)
		travel *= .76 + .11 * (j % 4)
		var lead := origin + travel * (.26 + .74 * t) + Vector3.DOWN * (.026 * t * t)
		_line(lead - travel * (.26 - .17 * t), lead, .006, amber, gain)

func _frag_pass(hit: Accent, t: float) -> void:
	var axes := hit.axes
	var gain := 1.0 - smoothstep(.26, .99, t)
	for j in 12:
		var a := j * 2.39996
		var plane := axes.x * cos(a) + axes.y * sin(a)
		var flight := (plane + axes.z * (.12 + (j % 5) * .19)).normalized()
		var length := hit.radius * (.31 + .052 * (j % 6))
		var tip := hit.at + flight * length * (.1 + .90 * t) + Vector3.DOWN * (.24 * t * t)
		_line(tip - flight * length * (.10 - .057 * t), tip, .037, Color(1.0, .48, .105), gain)

func _pulse_pass(hit: Accent, t: float) -> void:
	var axes := hit.axes
	var gain := 1.0 - smoothstep(.32, 1.0, t)
	var r := hit.radius * (.10 + .62 * t * (2.0 - t))
	var center := hit.at + axes.z * (.13 + .24 * t)
	var start := center + axes.x * r
	for i in 32:
		var a := TAU * float(i + 1) / 32.0
		var end := center + (axes.x * cos(a) + axes.y * sin(a)) * r
		_line(start, end, .093 - t * .059, Color(.16, .79, 1.0), gain)
		start = end

func _line(a: Vector3, b: Vector3, width: float, color: Color, strength: float) -> void:
	var d := b - a
	if _used >= LIMIT or d.length_squared() < .00000001 or strength < .002:
		return
	color.a = strength
	var frame := _basis(d.normalized()).scaled_local(Vector3(width, width, d.length()))
	_batch.set_instance_transform(_used, Transform3D(frame, a))
	_batch.set_instance_color(_used, color)
	_used += 1

static func _valid(v: Vector3) -> bool:
	return v.is_finite() and v.length_squared() > .00000001

static func _basis(z: Vector3) -> Basis:
	var x := (Vector3.UP if absf(z.y) < .98 else Vector3.RIGHT).cross(z).normalized()
	return Basis(x, z.cross(x), z)

## Two intersecting soft-edged ribbons, +Z from 0 to 1. No billboard pass.
static func _ribbon() -> ArrayMesh:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	for side in [Vector3.RIGHT, Vector3.UP]:
		for sign_ in [-.5, .5]:
			for uv in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE,
					Vector2.ZERO, Vector2.ONE, Vector2.DOWN]:
				st.set_color(Color(1.0, 1.0, 1.0, 1.0 - uv.x))
				st.add_vertex(side * (uv.x * sign_) + Vector3.BACK * uv.y)
	st.index()
	return st.commit()
