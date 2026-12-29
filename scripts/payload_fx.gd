extends RefCounted

# Cosmetic only. Both batches share a fixed budget and never enter physics.
const Ribbon = preload("res://assets/fx04/kit/gear.gd")
const LIMIT := 224
const GOLD := Color("#ffb954")
const STEEL := Color("#a3cee6")

class Piece:
	var start: Vector3
	var speed: Vector3
	var color: Color
	var size: float
	var life: float
	var age: float
	var glowing: bool
	var trail := false

class Ember:
	var handle := 0
	var bug: AsterBug
	var local: Vector3
	var axis: Vector3
	var smoke := 0.0
	var age := 0.0

var _pieces: Array[Piece] = []
var _active := 0
var _embers: Array[Ember] = []
var _swarm: AsterSwarmMarch
var _glow := MultiMesh.new()
var _solid := MultiMesh.new()
var _light_count := 0
var _chip_count := 0
var _phase := 0.0

func setup(root: Node3D) -> void:
	var shard := SurfaceTool.new()
	shard.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shard.set_material(mat)
	shard.set_color(Color.WHITE)
	var ends := [Vector3(-.6, 0, -.2), Vector3(.35, -.15, -.5), Vector3(.28, .27, -.16), Vector3(.12, 0, .8)]
	for i in [0,1,2, 0,3,1, 1,3,2, 2,3,0]:
		shard.add_vertex(ends[i])
	shard.generate_normals()
	_mount(root, _solid, shard.commit(), "PayloadChips")
	_mount(root, _glow, Ribbon._ribbon(), "PayloadFire")

func _mount(root: Node3D, batch: MultiMesh, mesh: Mesh, label: String) -> void:
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	batch.instance_count = LIMIT
	batch.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.multimesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	root.add_child(node)
	node.top_level = true
	node.global_transform = Transform3D.IDENTITY

func ignite(bug: AsterBug, at: Vector3, normal: Vector3) -> void:
	if bug._burn_left <= 0.0:
		return
	var ember: Ember
	for item in _embers:
		if item.bug == bug:
			ember = item
			break
	if ember == null:
		if _embers.size() >= 24:
			_embers.pop_front()
		ember = Ember.new()
		ember.bug = bug
		_embers.append(ember)
	ember.local = bug._look.to_local(at)
	ember.axis = bug._look.global_basis.inverse() * normal

func ignite_swarm(pool: AsterSwarmMarch, handle: int) -> void:
	_swarm = pool
	for item in _embers:
		if item.handle == handle:
			return
	if _embers.size() >= 24:
		_embers.pop_front()
	var ember := Ember.new()
	ember.handle = handle
	_embers.append(ember)

func _fire(fx: Node3D, dt: float) -> void:
	var poses := PackedVector3Array()
	if _swarm != null and not _embers.is_empty():
		var handles := PackedInt64Array()
		for item in _embers:
			handles.append(item.handle)
		poses = _swarm.embers(handles)
	for i in range(_embers.size()-1, -1, -1):
		var ember := _embers[i]
		var point: Vector3
		var axis: Vector3
		var velocity: Vector3
		if ember.handle:
			axis = poses[i * 3 + 1]
			if axis.is_zero_approx():
				_embers.remove_at(i)
				continue
			point = poses[i * 3]
			velocity = poses[i * 3 + 2]
		else:
			var bug := ember.bug
			if not is_instance_valid(bug) or bug.hp <= 0.0 or bug._burn_left <= 0.0 or not bug.is_inside_tree():
				_embers.remove_at(i)
				continue
			point = bug._look.to_global(ember.local)
			axis = (bug._look.global_basis * ember.axis).normalized()
			velocity = bug.velocity
		var frame := Ribbon._basis(axis)
		ember.age += dt
		ember.smoke -= dt
		if ember.smoke <= 0.0:
			ember.smoke = .14
			fx._fume(point + axis * .07, Vector3.UP * 1.1 + velocity * .12, .48, .48, Color("#403934"))
		var wind: Vector3 = fx.squall
		var lean := Vector3.UP - velocity * .075 + axis * .42 + wind * .28
		for j in 5:
			var angle := j * 2.4
			var offset := (frame.x * cos(angle) + frame.y * sin(angle)) * .062
			_chip(point + offset + axis * .019, frame.rotated(axis, angle), Vector3(.21, .18, .035), Color("#221b16"))
			var phase := ember.age * 24.0 + angle
			var start := point + offset + axis * .041
			_line(start, lean * (.21 + .085 * sin(phase)) + offset * cos(phase), .14, Color(1., .17, .018, .77))
			_line(start, lean * .096, .085, GOLD)

func spray(at: Vector3, direction: Vector3, count: int, speed: float, size: float, tint: Color,
		spread := .8, life := .24) -> void:
	var axis := direction.normalized() if not direction.is_zero_approx() else Vector3.UP
	var frame := Ribbon._basis(axis)
	_phase = fmod(_phase + 1.71, TAU)
	for i in count:
		if _active >= LIMIT:
			return
		if _active == _pieces.size():
			_pieces.append(Piece.new())
		var p := _pieces[_active]
		_active += 1
		var angle := _phase + i * 2.4
		var lateral := frame.x * cos(angle) + frame.y * sin(angle)
		var scale := .69 + .31 * sin(angle * 3.2)
		p.trail = false
		p.start = at
		p.age = 0.0
		p.life = life * (.74 + .26 * scale)
		p.speed = (axis + lateral * spread * scale).normalized() * speed * scale
		p.glowing = i % 3 == 0
		p.size = size * (.65 + scale * .55)
		p.color = tint if p.glowing else Color("#675648").lerp(Color("#231f19"), scale)

func contact(id: StringName, point: Vector3, axis: Vector3, incoming: Vector3, shell: bool, glance: bool) -> void:
	var at := point + axis * .032
	if glance:
		spray(at, incoming.bounce(axis.normalized()) if not axis.is_zero_approx() else -incoming, 6, 14., .044, GOLD, .22, .16)
	elif id == &"shotgun":
		spray(at, axis, 3, 4., .051, Color("#c4de6a") if shell else GOLD, 1.2, .16)
	elif id == &"sniper":
		spray(at, axis, 14, 8., .18, Color("#ffecd4"), 1.75, .35)
	else:
		var heavy := id == &""
		spray(at, axis - incoming * .45, 10 if heavy else 6, 9. if heavy else 6., .095 if heavy else .069, STEEL)
		if shell:
			spray(at, incoming, 3, 6., .05, Color("#e6fbb2"), .13, .075)

func he(fx: Node3D, point: Vector3, normal: Vector3, radius: float, heavy: bool) -> void:
	var ground := AsterArt.ray(fx.get_world_3d(), point + Vector3.UP * .12, point + Vector3.DOWN * minf(radius, 1.8), AsterArt.SOLID)
	spray(point, normal, 24 if heavy else 16, radius * 2.1, .23 if heavy else .145, GOLD, 2.1, .38)
	if ground.is_empty() or ground.normal.y < .45:
		return
	var origin: Vector3 = ground.position + Vector3.UP * .1
	var reach := sqrt(maxf(0., radius * radius - point.distance_squared_to(origin)))
	var frame := Ribbon._basis(ground.normal)
	for i in (12 if heavy else 7):
		var angle := i * TAU / (12 if heavy else 7)
		var out := frame.x * cos(angle) + frame.y * sin(angle)
		fx._fume(origin + out * reach * .14, out * reach * .91 + Vector3.UP * .65, reach * .38, .54, Color("#ab8967"))
	fx._fume(origin, Vector3.UP * 3.4, reach * .66, 1.24, Color("#695140"))

func _line(at: Vector3, delta: Vector3, width: float, color: Color) -> void:
	if _light_count >= LIMIT or delta.length_squared() < .000001:
		return
	var frame := Ribbon._basis(delta.normalized()).scaled_local(Vector3(width, width, delta.length()))
	_glow.set_instance_transform(_light_count, Transform3D(frame, at))
	_glow.set_instance_color(_light_count, color)
	_light_count += 1

func _chip(at: Vector3, frame: Basis, size: Vector3, color: Color) -> void:
	if _chip_count >= LIMIT:
		return
	_solid.set_instance_transform(_chip_count, Transform3D(frame.scaled_local(size), at))
	_solid.set_instance_color(_chip_count, color)
	_chip_count += 1

func draw(fx: Node3D, dt: float) -> void:
	if _active == 0 and _embers.is_empty() and _light_count == 0 and _chip_count == 0:
		return
	_light_count = 0
	_chip_count = 0
	_fire(fx, dt)
	for i in range(_active-1, -1, -1):
		var p := _pieces[i]
		p.age += dt
		if p.age >= p.life:
			_active -= 1
			_pieces[i] = _pieces[_active]
			_pieces[_active] = p
			continue
		var at := p.start + p.speed * p.age + Vector3.DOWN * (4.9 * p.age * p.age)
		var size := p.size * (1.0 - smoothstep(.56, 1., p.age / p.life))
		if p.trail:
			_line(p.start, -p.speed * .031, size, p.color)
		elif p.glowing:
			_line(at, -p.speed * minf(p.age, .031), size, p.color)
		else:
			var frame := Basis(Vector3(1,2,3).normalized(), i + p.age * 16.)
			_chip(at, frame, Vector3.ONE * size, p.color)
	_glow.visible_instance_count = _light_count
	_solid.visible_instance_count = _chip_count

# Re-evaluate the next fraction of the live arc. Never store a future collision
# or claim a detonation. The actual sweep remains the only source of impacts.
func open_cluster(world: World3D, round_fx: AsterBallistics.Round) -> void:
	var age := round_fx.flight_age
	if round_fx.traveled < .14:
		return
	var until := minf(round_fx.duration, age + .22)
	var point := round_fx.position
	var next := age
	while next < until:
		var step := minf(until, next + .055)
		var end := round_fx.point_at(step)
		var hit := AsterArt.ray(world, point, end, AsterArt.SOLID | AsterArt.ENEMY)
		if not hit.is_empty():
			until = lerpf(next, step, point.distance_to(hit.position) / maxf(.00001, point.distance_to(end)))
			break
		point = end
		next = step
	if until >= round_fx.duration or until < age + .22:
		var opening := 1.0 - clampf((until-age)/.22, 0., 1.)
		var center := round_fx.position
		for i in 4:
			var delta := Vector3.RIGHT.rotated(Vector3.UP, i * PI * .5) * round_fx.blast_radius * .56 * opening
			if delta.length_squared() < .0001 or not AsterArt.ray(world, center, center + delta, AsterArt.SOLID).is_empty():
				continue
			stream(center + delta, round_fx.direction, .31, .12, GOLD)

func stream(tip: Vector3, direction: Vector3, length: float, width: float, color: Color) -> void:
	if _active >= LIMIT:
		return
	if _active == _pieces.size():
		_pieces.append(Piece.new())
	var p := _pieces[_active]
	_active += 1
	p.trail = true
	p.start = tip
	p.speed = direction * (length / .031)
	p.color = color
	p.glowing = true
	p.age = 0.0
	p.life = .059
	p.size = width
