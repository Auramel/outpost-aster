extends Control
## One isolated turntable. Only a change to the camera or model requests a frame.

signal contact_changed(text: String)

const Kind = AsterBug.Kind
const Type = AsterTurretTuning.Type
const ZONES := ["Корпус", "Голова", "Спина", "Бок", "Брюхо", "Нога", "Сустав",
	"Хвост", "Крыло", "Узел игл", "Захват", "Взрывной мешок"]

var balance: AsterBalance
var contact_armor := 0.0
var _view := SubViewport.new()
var _camera := Camera3D.new()
var _pivot := Node3D.new()
var _specimen: Node3D
var _key: StringName
var _group := -1
var _ranks: Array = []
var _home: Vector2
var _orbit: Vector2
var _zoom := 1.0
var _inspection_limit := 3.5
var _pan := Vector2.ZERO
var _spinning := false
var _inside := false
var _contact := ""
var _organ: AsterBug.Organ
var _highlight := StandardMaterial3D.new()
var _frame := Vector2.ONE

func _ready() -> void:
	if not balance:
		balance = load("res://scenes/balance.tres") as AsterBalance
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	_highlight.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_highlight.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_highlight.cull_mode = BaseMaterial3D.CULL_DISABLED
	_highlight.albedo_color = Color("#ffb54d55")
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	_view.add_child(_pivot)
	_view.add_child(_camera)
	_camera.position.z = 6.0
	_camera.far = 12.0
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("#99b0cb")
	sky.sky_horizon_color = Color("#d8e2ed")
	sky.ground_horizon_color = Color("#d8e2ed")
	sky.ground_bottom_color = Color("#352a25")
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = .52
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 4.0
	env.tonemap_exposure = .79
	_camera.environment = env
	_light(Vector3(-3, 5, 4), Color("#ffe4c5"), 2.02, true)
	_light(Vector3(4, 3, -3), Color("#a6ceff"), 3.42)
	_light(Vector3(3, -1, 3), Color("#d5e8ff"), .65)
	var image := AsterUI.picture(self, Vector2.ZERO, _view.get_texture())
	image.stretch_mode = TextureRect.STRETCH_SCALE
	image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_resize)
	visibility_changed.connect(_refresh)
	mouse_entered.connect(func() -> void: _inside = true)
	mouse_exited.connect(func() -> void:
		_inside = false
		_report("")
	)
	_resize()
	_refresh()

func _light(origin: Vector3, color: Color, energy: float, shadows := false) -> void:
	var lamp := DirectionalLight3D.new()
	lamp.light_color = color
	lamp.light_energy = energy
	lamp.shadow_enabled = shadows
	lamp.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	lamp.directional_shadow_max_distance = 9.0
	lamp.light_angular_distance = .4
	_view.add_child(lamp)
	lamp.look_at_from_position(origin, Vector3.ZERO)

func _resize() -> void:
	_view.size = Vector2i(size.round()).maxi(2)
	_render()

func _refresh() -> void:
	set_process(_spinning and is_visible_in_tree())
	if is_visible_in_tree():
		_render()
	else:
		_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_report("")

func reset_view() -> void:
	_orbit = _home
	_pan = Vector2.ZERO
	_zoom = 1.0
	_render()

func set_spinning(enabled: bool) -> void:
	_spinning = enabled
	_refresh()

func _process(delta: float) -> void:
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		return
	_orbit.x = wrapf(_orbit.x + delta * .38, -PI, PI)
	_render()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
			reset_view()
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var step := 1.14 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.14
			var old := _zoom
			_zoom = clampf(_zoom * pow(step, event.factor), .65, _inspection_limit)
			if _inspection_limit > 3.5:
				# Keep the point under the cursor in place while inspecting a stamp.
				var cursor: Vector2 = event.position / size - Vector2(.5,.5)
				_pan = _clamp_pan(cursor + (_pan - cursor) * (_zoom / old))
			_render()
		accept_event()
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_orbit.x += event.relative.x * .009
			_orbit.y = clampf(_orbit.y - event.relative.y * .009, -PI * .5, PI * .5)
			_render()
		elif event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			_pan = _clamp_pan(_pan + event.relative / size)
			_render()
		else:
			_probe(event.position)

func _clamp_pan(offset: Vector2) -> Vector2:
	var span := .45 if _inspection_limit <= 3.5 else .45 + .72 * maxf(0., _zoom - 1.)
	return offset.clampf(-span, span)

func _render() -> void:
	if not _specimen or not is_visible_in_tree() or size.x < 2 or size.y < 2:
		return
	_pivot.basis = Basis(Vector3.RIGHT, _orbit.y) * Basis(Vector3.UP, _orbit.x)
	var aspect := size.aspect()
	var height := maxf(_frame.x / aspect, _frame.y) / _zoom
	_camera.fov = rad_to_deg(2.0 * atan(height / (2.0 * _camera.position.z)))
	_camera.position.x = -_pan.x * height * aspect
	_camera.position.y = _pan.y * height
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _inside:
		_probe(get_local_mouse_position())

func _report(words: String, organ: AsterBug.Organ = null) -> void:
	if _organ != organ:
		if _organ:
			for mesh in _organ.visuals:
				mesh.material_overlay = null
		_organ = organ
		if _organ:
			for mesh in _organ.visuals:
				mesh.material_overlay = _highlight
		if is_visible_in_tree():
			_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _contact != words:
		if words.is_empty():
			contact_armor = 0.0
		mouse_default_cursor_shape = Control.CURSOR_DRAG if words.is_empty() else Control.CURSOR_CROSS
		_contact = words
		contact_changed.emit(words)

func _probe(cursor: Vector2) -> void:
	var bug := _specimen as AsterBug
	if not bug:
		return
	var pixel := cursor * Vector2(_view.size) / size
	var origin := _camera.project_ray_origin(pixel)
	var contact := bug.direct_contact(origin, origin + _camera.project_ray_normal(pixel) * _camera.far)
	if contact.is_empty():
		_report("")
		return
	var organ: AsterBug.Organ = bug._organs[contact.organ] if contact.organ >= 0 else null
	var zone := organ.zone if organ else bug.hit_zone(contact.position, contact.normal)
	contact_armor = bug._zone_armor[zone]
	var label: String = ZONES[zone]
	if bug.kind == Kind.REAPER and zone == AsterDamage.Zone.GRIP:
		label = "Серповидная лапа"
	var info := "%s   ·   Броня %s" % [label, AsterUI.amount(contact_armor)]
	if organ:
		info += "   ·   Прочность %s HP" % AsterUI.amount(organ.max_hp)
	_report(info, organ)

func exhibit(group: int, key: StringName, ranks: Array) -> void:
	var changed := group != _group or key != _key
	if not changed and ranks == _ranks:
		return
	_report("")
	if _specimen:
		_specimen.free()
	_group = group
	_key = key
	_inspection_limit = 24.0 if String(key) in preload("res://scripts/stamp_layout.gd").STAMPS else 3.5
	_ranks = ranks.duplicate()
	_pivot.transform = Transform3D.IDENTITY
	match group:
		0: _specimen = _beetle(AsterFaunaModels.FAMILIES.find(String(key)))
		1: _specimen = _weapon(key)
		2: _specimen = _turret(AsterTurretMeshes.FLEET.find(String(key)))
		3: _specimen = preload("res://scripts/codex_equipment.gd").specimen(key, ranks)
	_pivot.add_child(_specimen)
	_frame_model()
	if changed:
		reset_view()
	else:
		_render()

func _frame_model() -> void:
	# Common scale keeps the shadow map and clipping planes useful even for a grenade.
	var bounds := AABB()
	var wing: StandardMaterial3D
	for mesh: MeshInstance3D in _specimen.find_children("*", "MeshInstance3D", true, false):
		if not mesh.is_visible_in_tree():
			continue
		mesh.lod_bias = 8.0
		mesh.layers = 1
		if mesh.has_meta(&"product_key"):
			# The label follows its host, but must never reframe it or shadow its face.
			mesh.visibility_range_end = 0.
			continue
		# The battlefield wing tint assumes a bright sky behind the membrane.
		# Use the original texture in this dark booth, leaving the shared material intact.
		if mesh.name in [&"flyer_wing", &"hindwing"]:
			if not wing:
				wing = mesh.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
				wing.albedo_color = Color.WHITE
				wing.backlight = Color("#d4ab7f")
			mesh.material_override = wing
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		var box := mesh.global_transform * mesh.get_aabb()
		bounds = bounds.merge(box) if bounds.has_surface() else box
	var span := maxf(bounds.size[bounds.get_longest_axis_index()], .01)
	var scale_factor := 3.0 / span
	_specimen.scale *= scale_factor
	_specimen.position -= bounds.get_center() * scale_factor
	_home = Vector2(PI - .79, .31)
	if _key == &"operator":
		_home = Vector2(PI - .30, .08)
	elif _key == &"mine":
		_home.y = .55
	_frame = Vector2(3.55, 3.12 if _key == &"thresher" else 2.62)
	if _group == 0:
		_home = Vector2(PI - .93, .26)
		if _specimen is AsterFlyingBug:
			_home = Vector2(PI - .48, .70)
			_frame = Vector2(3.45, 2.72)
			if _key == &"flyer":
				_specimen.position.y -= .12
		else:
			_frame = Vector2(3.87, 2.94)
			_specimen.position.y += .18
			if _key == &"starbreaker":
				_frame.y = 3.64
				_specimen.position.y -= .18
			if _key == &"ground":
				_frame.y = 3.5
				_specimen.position.y += .15
			elif _key in [&"shooter", &"catapult"]:
				_specimen.position.z += .19
	elif _group == 1:
		_home = Vector2(PI * .5 + .32, .19)
		_frame = Vector2(3.53, 2.58)
		if _key in [&"frag", &"pulse"]:
			_frame = Vector2(2.6, 3.95)
		elif _key == &"repair":
			_frame.y = 2.66
		elif _key == &"launcher":
			_frame.y = 2.52
		else:
			_frame.y = 2.17
			_home = Vector2(PI * .5 + .42, .34)
			_specimen.position.z += .12
	elif _group == 3:
		_frame = Vector2(3.88, 3.64 if _key == &"operator" else 3.14)
	else:
		_specimen.position.y += .14
		if _key in [&"bulba", &"dragonfly"]:
			_frame = Vector2(3.7, 3.2)

func _beetle(kind: AsterBug.Kind) -> AsterBug:
	# Build the actual rig and hit surfaces without registering a combatant,
	# advancing the game's random generator or running AI in the viewer.
	var bug := AsterAssault.make_bug(kind)
	bug.process_mode = Node.PROCESS_MODE_DISABLED
	bug.kind = kind
	bug.hp = 1.0
	bug._balance = balance
	bug._zone_armor = balance.bug_armor(kind)
	if kind == Kind.SUPER_TANK:
		(bug as AsterSpecialBug)._tank_scale = balance.super_tank_scale
	bug.add_child(bug._look)
	bug._build_shell()
	bug._build_target()
	if bug.rig != null:
		bug._setup_anubis()
		bug.rig.pose(.24)
		return bug
	bug._pose_jaws(.5, 0)
	if bug is AsterFlyingBug:
		bug._wings[0].rotation.z = -.27
		bug._wings[1].rotation.z = .27
	else:
		for i in bug._legs.size():
			bug._legs[i].rotation.y = (-1.0 if i < 3 else 1.0) * [.045, .12, -.44][i % 3]
	return bug

func _joint(parent: Node3D, at := Vector3.ZERO) -> Node3D:
	var joint := Node3D.new()
	joint.position = at
	parent.add_child(joint)
	return joint

func _rank(path: int) -> int:
	return _ranks[path] if path < _ranks.size() else 0

func _install(tuning: AsterTuning) -> void:
	for path in tuning.path_count():
		for rank in mini(_rank(path), tuning.level_cap(path)):
			tuning.apply_upgrade(path)

func _weapon(key: StringName) -> Node3D:
	var holder := Node3D.new()
	if key == &"rifle":
		var tuning := AsterRifleTuning.new()
		tuning.setup(balance)
		AsterCarbineModel.new().attach(holder, _joint(holder, AsterPlayer.MAGAZINE_SEAT), _joint(holder, AsterPlayer.BOLT_SEAT), tuning)
	elif key == &"repair":
		var tool := AsterModels.attach(holder, &"repair")
		preload("res://scripts/factory_marks.gd").repair(tool)
		var tuning := AsterRepairTuning.new()
		tuning.setup(balance, holder)
		_install(tuning)
	else:
		var scene := load("res://assets/art/models/arsenal/%s.glb" % key) as PackedScene
		var assembly := scene.instantiate() as Node3D
		assembly.rotation.y = -PI * .5
		holder.add_child(assembly)
		preload("res://scripts/factory_marks.gd").weapon(assembly, key)
		preload("res://scripts/weapon_modules.gd").sync(assembly, key)
	return holder

func _turret(kind: AsterTurretTuning.Type) -> Node3D:
	# Use the live mounting kits without a site, warehouse, lighting triggers or colliders.
	var mount := Node3D.new()
	if kind == Type.DREADNOUGHT:
		var head := _joint(mount, Vector3.UP * .72)
		var elevation := _joint(head, Vector3(0, .56, -.47))
		var kit := AsterDreadnoughtKit.new()
		kit.setup(mount, head, elevation, _joint(elevation))
		for path: int in AsterDreadnoughtKit.BRANCHES.values():
			kit.update_rank(path, _rank(path))
		preload("res://scripts/battery_marks.gd").mount(head, AsterTurretMeshes.FLEET[kind])
		return mount
	var parts: Array = AsterTurret.MODEL_PARTS[kind]
	var base := AsterTurretMeshes.attach(mount, kind, parts[0])
	var head := _joint(mount, Vector3.UP * AsterTurret.HEAD_HEIGHTS[kind])
	AsterTurretMeshes.attach(head, kind, parts[1])
	var pitch := _joint(head)
	pitch.rotation_degrees.x = AsterTurret.REST_ELEVATIONS[kind]
	var guns := _joint(pitch)
	var tuning := AsterTurretTuning.new(balance, kind)
	match kind:
		Type.THRESHER:
			pitch.position = AsterTurret.THRESHER_VISUAL_PIVOT
			AsterTurretMeshes.attach(pitch, kind, parts[2])
			var barrels: Array[MeshInstance3D] = []
			for part: StringName in [&"thresher_left", &"thresher_right"]:
				barrels.append(AsterTurretMeshes.attach(guns, kind, part))
			var kit := AsterTurretKit.new()
			kit.setup(head, mount, base, pitch, barrels)
			for path in tuning.path_count():
				kit.update_rank(path, _rank(path), tuning.level_cap(path))
		Type.STINGER:
			var kit := AsterStingerKit.new()
			kit.setup(base, head, pitch, guns, _joint(head))
			_install(tuning)
			kit.update_ranks(tuning)
		Type.DRAGONFLY:
			pitch.position = AsterTurret.DRAGONFLY_VISUAL_PIVOT
			var kit := AsterDragonflyKit.new()
			kit.setup(base, head, guns)
			for path in tuning.path_count():
				kit.update_rank(path, _rank(path))
		Type.BULBA:
			pitch.rotation_degrees.x = AsterBulbaKit.REST_DEGREES
			pitch.position = AsterBulbaKit.pivot(pitch.rotation.x)
			var kit := AsterBulbaKit.new()
			kit.setup(base, head, guns)
			for path in tuning.path_count():
				kit.update_rank(path, _rank(path))
	preload("res://scripts/battery_marks.gd").mount(head, AsterTurretMeshes.FLEET[kind])
	return mount
