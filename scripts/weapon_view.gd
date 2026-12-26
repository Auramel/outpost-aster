extends Node3D
## Presentation in the player's existing weapon slot. No damage or ammo state.

const Burst = preload("res://assets/fx01/kit/burst.gd")
const Heat = preload("res://assets/fx01/kit/heat.gd")
const Fx04Salvo = preload("res://assets/fx04/kit/salvo.gd")
const Fx04Flare = preload("res://assets/fx04/kit/flare.gd")
const MODEL := "res://assets/art/models/arsenal/%s.glb"
const LAYER := AsterModels.VIEWMODEL_LAYER
const FORWARD := Basis(Vector3.UP, -PI * .5)
const RIFLE_ORIGIN := Vector3(0, -.034, -.228)
const RIFLE_SCALE := 1.5
const LAUNCHER_SCALE := 1.24
const Catalog = preload("res://scripts/weapon_tuning.gd")
const Modules = preload("res://scripts/weapon_modules.gd")
const RELEASE := Catalog.RELEASE_TIME

# Public anchors are in weapon-slot space. The player owns movement, collision,
# field of view, recoil and the transition between hip fire and the sights.
var hip := Vector3.ZERO
var ads := Vector3.ZERO
var tip := Vector3.ZERO
var launcher_reload_position := Vector3(.194, -.122, -.877)
var launcher_reload_angles := Vector3(.092, -.69, .14)

var salvo: Fx04Salvo
var _salvos: Dictionary[StringName, Fx04Salvo] = {}
var _fire_fx_visible := true
var _moonlight := 1.0
var _key: StringName
var _models: Dictionary[StringName, Node3D] = {}
var _model: Node3D
var _grip: MeshInstance3D
var _support: MeshInstance3D
var _support_rest: Vector3
var _right_sleeve: MeshInstance3D
var _left_sleeve: MeshInstance3D
var _bolt: Node3D
var _magazine: Node3D
var _eject: Node3D
var _bolt_grip: Vector3
var _reload_grip: Vector3
var _feed_cover: Node3D
var _cover: Node3D
var _front_sight: Node3D
var _rear_sight: Node3D
var _sling: Node3D
var _shoulder: Vector3
var _pin: Node3D
var _flash: MeshInstance3D
var _light: OmniLight3D
var _age := INF
var _stabbing := false
var _blend := 0.0

func _build() -> void:
	_grip = AsterModels.attach(self, &"carbine_grip", Vector3.ZERO, Vector3.ONE, false)
	_support = AsterModels.attach(self, &"carbine_support", Vector3.ZERO, Vector3.ONE, false)
	_grip.layers = LAYER
	_support.layers = LAYER
	_right_sleeve = _sleeve(_grip)
	_left_sleeve = _sleeve(_support)
	Burst.prepare()
	Fx04Flare.prepare(Burst.ATLAS)
	_flash = AsterEffects.rifle_flash(self, Vector3.ZERO)
	_flash.layers = LAYER
	_light = OmniLight3D.new()
	_light.light_color = Color("#ffc18a")
	_light.omni_range = 1.65
	_light.light_cull_mask = LAYER
	_light.hide()
	_flash.add_child(_light)
	_light.position = Vector3.FORWARD * .12

# The stock glove GLBs include short cuffs. Separate their existing faces once
# so the glove can rotate around the grip while the arm still meets the player.
# The shared rifle meshes and their surface materials are never modified.
func _sleeve(hand: MeshInstance3D) -> MeshInstance3D:
	var glove := ArrayMesh.new()
	var sleeve := ArrayMesh.new()
	for i in hand.mesh.get_surface_count():
		var arrays := hand.mesh.surface_get_arrays(i)
		var material := hand.mesh.surface_get_material(i)
		# Fabric shares its surface with the knuckles. The two disconnected
		# islands have a clean separation just behind the wrist in both GLBs.
		if i == 0:
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var cuff_indices := PackedInt32Array()
			var hand_indices := PackedInt32Array()
			for j in range(0, indices.size(), 3):
				var point := points[indices[j]]
				var target := cuff_indices if point.z - point.y * .25 > .084 else hand_indices
				target.append_array(indices.slice(j, j+3))
			arrays[Mesh.ARRAY_INDEX] = cuff_indices
			sleeve.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			sleeve.surface_set_material(0, material)
			arrays[Mesh.ARRAY_INDEX] = hand_indices
		elif i == 1:
			# Keep the original graphite band close to the wrist. Its original
			# position at the short mesh's far end would be outside the frame.
			var ring: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var right := hand == _grip
			var start := _wrist(right)
			var axis := _forearm(right).normalized()
			for j in ring.size():
				var along := (ring[j] - start).project(axis)
				ring[j] = start + along * .27 + (ring[j] - start - along) * .85
			arrays[Mesh.ARRAY_VERTEX] = ring
		var dest := sleeve if i == 1 else glove
		dest.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		dest.surface_set_material(dest.get_surface_count()-1, material)
	hand.mesh = glove
	var arm := MeshInstance3D.new()
	arm.mesh = sleeve
	arm.layers = LAYER
	arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hand.add_child(arm)
	return arm

func _wrist(right: bool) -> Vector3:
	return Vector3(.015, -.064, .10) if right else Vector3(-.015, -.064, .10)

func _forearm(right: bool) -> Vector3:
	var elbow := Vector3(.065, -.115, .249) if right else Vector3(-.065, -.115, .327)
	return elbow - _wrist(right)

func _reach(hand: MeshInstance3D, sleeve: MeshInstance3D, right: bool) -> void:
	var start := _wrist(right)
	var socket := Vector3(.019 if right else -.019, -.036, .081)
	var hand_pose := get_parent_node_3d().transform * transform * hand.transform
	var elbow := Vector3(.36 if right else -.245, -.638, -.175)
	var axis := hand_pose.affine_inverse() * elbow - socket
	if axis.length_squared() < .00001:
		return
	var source := _forearm(right)
	var turns := Basis(Quaternion(source.normalized(), axis.normalized()))
	var alignment := Basis.looking_at(-source)
	var stretch := Basis.from_scale(Vector3(1., 1., maxf(1., axis.length()/source.length())))
	var basis_to_elbow := turns * alignment * stretch * alignment.transposed()
	sleeve.transform = Transform3D(basis_to_elbow, socket - basis_to_elbow * start)

func _assembly(id: StringName) -> Node3D:
	if not _models.has(id):
		var scene := load(MODEL % id) as PackedScene
		var art := scene.instantiate() as Node3D
		if id in [&"knife", &"frag", &"pulse"]:
			preload("res://scripts/factory_marks.gd").weapon(art, id)
		for piece: MeshInstance3D in art.find_children("*", "MeshInstance3D", true, false):
			piece.layers = LAYER
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Modules.sync(art, id)
		_models[id] = art
		add_child(art)
	return _models[id]

func equip(id: StringName, _tuning: AsterTuning = null) -> void:
	if salvo:
		# Stowing cancels any live flash and pending gas, but keeps the metal warm.
		salvo.set_view(false, _moonlight)
		Fx04Flare.sync(salvo, _flash, _light)
		salvo = null
	if _model:
		if _key == &"launcher":
			_age = INF
			_launcher(1.)
		elif _magazine:
			_magazine.transform = Transform3D.IDENTITY
			_bolt.position.x = 0.
			if _feed_cover:
				_feed_cover.rotation.z = 0.
		_model.hide()
		_flash.hide()
	transform = Transform3D.IDENTITY
	_key = id
	_age = INF
	visible = id != &""
	if not visible:
		return
	if not _grip:
		_build()
	_model = _assembly(id)
	_model.show()
	_magazine = _model.find_child("Magazine", true, false) as Node3D
	_bolt = _model.find_child("Bolt", true, false) as Node3D
	_eject = _model.get_node_or_null("Eject") as Node3D
	_feed_cover = _model.get_node_or_null("FeedCover") as Node3D
	_pin = _model.find_child("Pin", true, false) as Node3D
	_grip.transform = Transform3D(Basis.IDENTITY, Vector3(.025, -.135, .06))
	_support.visible = id not in [&"knife", &"frag", &"pulse"]
	_model.transform = Transform3D(FORWARD.scaled(Vector3.ONE * RIFLE_SCALE), RIFLE_ORIGIN)
	match id:
		&"sniper":
			hip = Vector3(.327, -.369, -.57)
			ads = Vector3(0, 0, -.602)
		&"lmg":
			hip = Vector3(.316, -.314, -.576)
			ads = Vector3(0, 0, -.632)
		&"shotgun":
			hip = Vector3(.298, -.315, -.544)
			ads = Vector3(0, 0, -.595)
		&"launcher":
			_model.transform = Transform3D(FORWARD.scaled(Vector3.ONE * LAUNCHER_SCALE), Vector3(0, -.06, .018))
			hip = Vector3(.258, -.186, -.327)
			ads = Vector3(0, 0, -.425)
			_cover = _model.get_node("Cover")
			_sling = _model.get_node("Sling")
			_front_sight = _model.get_node("FrontSight")
			_rear_sight = _model.get_node("RearSight")
			_shoulder = _anchor("Shoulder")
		&"knife":
			var blade := Basis.from_euler(Vector3(.606, .435, -.39)) * FORWARD
			blade = blade.scaled(Vector3.ONE * 1.42)
			_model.transform = Transform3D(blade, blade * Vector3(-.086, 0, 0))
			hip = Vector3(.357, -.289, -.49)
			ads = hip
			tip = _model.transform * Vector3(-.5994, .0756, 0)
			_grip.position = Vector3(.011, -.008, -.029)
			_grip.rotation = Vector3(-.44, .03, -.09)
		&"frag", &"pulse":
			var shell := Basis(Vector3.UP, -.48).scaled(Vector3.ONE * 1.47)
			_model.transform = Transform3D(shell, Vector3(0, .051, -.023))
			hip = Vector3(.25, -.226, -.429)
			ads = hip
			tip = Vector3(0, .083, -.074)
			_grip.position = Vector3(.025, .019, -.012)
	if Fx04Salvo.supports(id):
		tip = _anchor("Muzzle")
		ads.y = -_anchor("Aim").y
		_grip.position = _anchor("Grip_R") + Vector3(.025, 0, 0)
		_support_rest = _anchor("Grip_L") + Vector3(-.034, -.044, 0)
		if id == &"launcher":
			_grip.position += Vector3(.037, -.045, 0)
			_grip.rotation.z = -.78
			_support_rest = _anchor("Grip_L") + Vector3(-.046, -.021, 0)
		else:
			_bolt_grip = (_model.get_node("BoltGrip") as Node3D).position
			if id == &"lmg":
				_support_rest = _anchor("Grip_L") + Vector3.LEFT * .047
				_reload_grip = _anchor("BoxGrip") + Vector3.LEFT * .046
			else:
				_reload_grip = _anchor("MagSeat") + Vector3(-.068, -.045 if id == &"sniper" else -.117, 0)
		if not _salvos.has(id):
			var state := Fx04Salvo.new(id)
			state.mount(Heat, _model.find_child("Body", true, false) as MeshInstance3D)
			_salvos[id] = state
		salvo = _salvos[id]
		salvo.set_view(_fire_fx_visible, _moonlight)
	_flash.position = tip
	_flash.hide()
	animate(0.0, 0.0, 1.0)

func _anchor(path: NodePath) -> Vector3:
	return _model.transform * (_model.get_node(path) as Node3D).position

func mark_load(kind: int, rifle: Node3D) -> void:
	var piece: MeshInstance3D
	match kind:
		Catalog.Kind.RIFLE:
			piece = rifle.get_node("MagazineMesh")
		Catalog.Kind.SNIPER, Catalog.Kind.LMG, Catalog.Kind.SHOTGUN:
			piece = _magazine as MeshInstance3D
		Catalog.Kind.LAUNCHER:
			piece = _model.get_node("Body")
	if piece == null or piece.material_overlay != null:
		return
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://scripts/ammo_bands.gdshader")
	var box := piece.get_aabb()
	var longitudinal := kind == Catalog.Kind.LAUNCHER
	var span := Vector2(box.position.x, box.size.x) if longitudinal else Vector2(box.position.y, box.size.y)
	paint.set_shader_parameter("span", span)
	paint.set_shader_parameter("longitudinal", longitudinal)
	paint.set_shader_parameter("belt", kind == Catalog.Kind.LMG)
	paint.set_shader_parameter("paint", Color("#7dbddd") if kind == Catalog.Kind.LMG else Color("#dc942e"))
	piece.material_overlay = paint

func muzzle() -> Vector3:
	return transform * tip

func ejection_port() -> Vector3:
	return _eject.global_position if _eject and _key != &"" else Vector3.INF

func strike(stab: bool) -> void:
	_stabbing = stab
	_age = 0.0

func fire(show_flash: bool) -> void:
	if _key == &"":
		return
	_age = 0.0
	if not salvo:
		return
	_flash.position = tip
	salvo.fired(0, _blend > .5, show_flash and visible)
	Fx04Flare.show_jet(salvo, _flash, _light)

func set_fire_fx_visible(permitted: bool, moonlight: float) -> void:
	_fire_fx_visible = permitted
	_moonlight = moonlight
	if salvo:
		salvo.set_view(permitted and visible, moonlight)
		if _flash.visible and not salvo.visible:
			Fx04Flare.sync(salvo, _flash, _light)

func reset_fx() -> void:
	for id in _salvos:
		_salvos[id].reset()
	if salvo:
		Fx04Flare.sync(salvo, _flash, _light)

# This clock also runs while the weapon slot holds tools or the FX-01 carbine.
func advance_fx(delta: float) -> void:
	for id in _salvos:
		_salvos[id].tick(delta)
	if salvo and _flash.visible:
		Fx04Flare.sync(salvo, _flash, _light)

func animate(delta: float, blend: float, progress: float, advance_clock := true,
		bipod: RefCounted = null, tactical := false, jam := Vector3.ZERO) -> void:
	if advance_clock:
		advance_fx(delta)
	if _key == &"":
		return
	_age += delta
	_blend = blend
	match _key:
		&"knife":
			transform = blade_pose(0.)
		&"frag", &"pulse":
			_throw()
		_:
			if _key == &"launcher":
				_launcher(progress)
			else:
				_action(progress, tactical)
			if jam.x > 0.:
				_clear_action(jam)
	_reach(_grip, _right_sleeve, true)
	if _support.visible:
		if bipod:
			bipod.guide(_support)
		_reach(_support, _left_sleeve, false)

# Shared by the A-02, DK-12, SV-12 and M-75. Clear the well along its axis,
# roll towards the belt, then feed the replacement straight up. All parts
# sample a continuous path, including the hand-off at the pouch.
func magazine_path(t: float, retained: bool, box: bool, extension := 0.) -> Transform3D:
	var clear := smoothstep(.24, .39, t) * (1. - smoothstep(.57, .72, t))
	var carry := smoothstep(.325, .46, t) * (1. - smoothstep(.505, .64, t))
	var exchange := smoothstep(.425, .55, t)
	var exit := Vector3(-.171,-.061,.158) if retained else Vector3(-.066,-.153,.038)
	var feed := Vector3(-.138,-.114,.089)
	var offset := Vector3.DOWN * ((.347 if box else .222) + extension) * clear
	offset += exit.lerp(feed, exchange) * carry
	var swivel := Vector3(.13, -.09, -.31 if box else -.18)
	swivel += Vector3(.096, .125, -.173) * (1. - 2.*exchange)
	return Transform3D(Basis.from_euler(swivel * carry), offset)


# BoltGrip is a sibling of Bolt. Follow the moving handle into slot space.
func _bolt_handle() -> Vector3:
	return _model.transform * (_bolt.transform * _bolt_grip) + Vector3.LEFT * .035


func _clear_action(jam: Vector3) -> void:
	var handle := _support_rest
	if _bolt:
		_bolt.position.x = (.015 if _key == &"lmg" else .038) * jam.y
		handle = _bolt_handle()
	elif _key == &"launcher":
		handle = _shoulder + Vector3(-.078, .058, -.139 + .034 * jam.y)
		_sling.rotation.x += .13 * jam.y
	var reach := 4.*jam.x*(1. - jam.x)
	_support.position = _support.position.lerp(handle, jam.x) + Vector3(-.064,-.025,0.) * reach
	_support.rotation.z += .87 * jam.x


func _action(progress: float, tactical := false) -> void:
	var box := _key == &"lmg"
	var transfer := magazine_path(progress, tactical, box)
	var moved := Transform3D(transfer.basis, _reload_grip + transfer.origin - transfer.basis * _reload_grip)
	_magazine.transform = _model.transform.affine_inverse() * moved * _model.transform
	if box:
		# The fixed optic bridge allows only a short latch lift. The belt
		# withdraws downwards as a child of Magazine.
		var lift := smoothstep(.08, .235, progress) * (1. - smoothstep(.72, .80, progress))
		_feed_cover.rotation.z = .048 * lift
	var stroke := smoothstep(.0, .015, _age) * (1.0 - smoothstep(.025, .09, _age))
	if _key == &"sniper":
		stroke = smoothstep(.09, .24, _age) * (1.0 - smoothstep(.32, .51, _age))
	var pull := .25 if tactical else 1.
	stroke = maxf(stroke, pull * smoothstep(.8, .875, progress) * (1.0 - smoothstep(.89, .99, progress)))
	_bolt.position.x = (.015 if box else .038) * stroke
	var grip := smoothstep(.06, .23, progress) * (1.0 - smoothstep(.75, .99, progress))
	var reach := 4.*grip*(1. - grip)
	_support.position = _support_rest.lerp(_reload_grip + transfer.origin, grip) + Vector3(-.042, -.061, 0.) * reach
	var rest_rot := Vector3(.04 if box else .4, 0, 0)
	_support.basis = transfer.basis * Basis.from_euler(rest_rot.lerp(Vector3(-.2, -.42, .49), grip))
	var close := smoothstep(.72, .8, progress) * (1. - smoothstep(.924, .99, progress))
	if _key == &"sniper" and progress >= 1.:
		close = smoothstep(.025,.09,_age) * (1. - smoothstep(.48,.595,_age))
	_support.position = _support.position.lerp(_bolt_handle(), close) + Vector3.LEFT*.19*close*(1.-close)
	_support.basis = _support.basis.slerp(Basis.from_euler(Vector3(-.09,-.17,1.08)), close)


func _launcher(progress: float) -> void:
	# Both hands carry the complete tube off the shoulder. The replacement
	# comes up with its cap closed, then the sights unfold and the cap opens.
	var kick := smoothstep(.0, .026, _age) * (1.0 - smoothstep(.027, .27, _age))
	var away := smoothstep(.229, .467, progress) * (1. - smoothstep(.515, .68, progress))
	var incoming := smoothstep(.425, .55, progress)
	var seat := smoothstep(.68, .75, progress) * (1. - smoothstep(.75, .83, progress))
	var turn := Vector3(.12,.39,-.23).lerp(Vector3(.15,.55,-.43), incoming)
	rotation = Vector3(.028, -.008, -.015) * kick + turn * away + Vector3(.016, .025, 0) * seat
	position = _shoulder - basis * _shoulder + Vector3(0, 0, .012 * kick)
	position += Vector3(-.145, -.91, -.085) * away + Vector3(0, .009, -.021) * seat
	var fold := smoothstep(.19, .45, progress) * (1. - smoothstep(.68, .77, progress))
	_front_sight.rotation.z = -1.42 * fold
	_rear_sight.rotation.z = 1.42 * fold
	_cover.rotation.z = 2.67 * (1. - incoming * (1. - smoothstep(.77, .87, progress)))
	_sling.rotation.x = .27 * away + .065 * kick
	_support.position = _support_rest
	_support.rotation = Vector3(.23, 0, 0)

# The collision sweep samples the upcoming frame before the sleeve is fitted.
# The idle pose and both returns share exactly the same grip and blade anchor.
func blade_pose(advance: float) -> Transform3D:
	var age := _age + advance
	if age >= .36:
		return Transform3D.IDENTITY
	if _stabbing:
		var draw := smoothstep(.0, .045, age) * (1.0 - smoothstep(.045, .117, age))
		var thrust := smoothstep(.038, .146, age) * (1.0 - smoothstep(.174, .36, age))
		var drive := Vector3(-.233, .181, -.346)
		# Align the actual raised point with the reticle at full extension.
		var target := Vector3(0, 0, -1.78) - hip - drive
		var align := Quaternion(tip.normalized(), target.normalized())
		var recover := smoothstep(.17, .24, age) * (1. - smoothstep(.24, .36, age))
		var wrist := Basis.from_euler(Vector3(-.14, -.13, .22) * draw + Vector3(-.09,.03,-.21)*recover)
		return Transform3D(wrist * Basis(Quaternion.IDENTITY.slerp(align, thrust)),
				Vector3(.041, -.024, .061) * draw + drive * thrust)
	var pull := smoothstep(.0, .06, age) * (1.0 - smoothstep(.06, .14, age))
	var sweep := smoothstep(.045, .18, age) * (1.0 - smoothstep(.19, .33, age))
	var offset := Vector3(.061, .07, .088) * pull + Vector3(-.377, .223, -.184) * sweep
	var follow := smoothstep(.16, .225, age) * (1. - smoothstep(.225, .36, age))
	offset += Vector3(-.025, -.097, .073)*follow
	var turn := Vector3(.19, -.44, -.65) * pull + Vector3(-.45, .58, .63) * sweep
	turn += Vector3(-.19, .035, .13)*follow
	return Transform3D(Basis.from_euler(turn), offset)

func _throw() -> void:
	if is_inf(_age):
		_pin.show()
		return
	_pin.visible = _age < .055
	_model.visible = _age < RELEASE
	var wind := smoothstep(.0, .08, _age) * (1.0 - smoothstep(.08, RELEASE, _age))
	var cast := smoothstep(.08, RELEASE, _age) * (1.0 - smoothstep(.22, .49, _age))
	var withdraw := smoothstep(.24, .52, _age)
	position = Vector3(.085, .06, .132) * wind + Vector3(-.175, .152, -.253) * cast + Vector3(.06, -.344, .018) * withdraw
	rotation = Vector3(.69, -.24, -.36) * wind + Vector3(-.52, .26, .18) * cast
