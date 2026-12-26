extends Node3D
## Presentation in the player's existing weapon slot. No damage or ammo state.

const Burst = preload("res://assets/fx01/kit/burst.gd")
const Heat = preload("res://assets/fx01/kit/heat.gd")
const Fx04Salvo = preload("res://assets/fx04/kit/salvo.gd")
const Fx04Flare = preload("res://assets/fx04/kit/flare.gd")
const OperatorFlight = preload("res://assets/fx04/kit/flight.gd")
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
var _pump: Node3D
var _sockets: MeshInstance3D
var _cassette: MeshInstance3D
var _charges: Array[MeshInstance3D] = []
var _cells: Array[MeshInstance3D] = []
var _indicated := -1
var _pin: Node3D
var _flash: MeshInstance3D
var _light: OmniLight3D
var _age := INF
var _stabbing := false
var _blend := 0.0
var _loaded := Catalog.TUBES
var _incoming := Catalog.TUBES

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
			_cassette.transform = Transform3D.IDENTITY
			_indicate(_loaded, true)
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
	_pump = _model.find_child("Pump", true, false) as Node3D
	_pin = _model.find_child("Pin", true, false) as Node3D
	_grip.transform = Transform3D(Basis.IDENTITY, Vector3(.025, -.135, .06))
	_support.visible = id not in [&"knife", &"frag", &"pulse"]
	_model.transform = Transform3D(FORWARD.scaled(Vector3.ONE * RIFLE_SCALE), RIFLE_ORIGIN)
	match id:
		&"sniper":
			hip = Vector3(.327, -.369, -.57)
			ads = Vector3(0, -.2036, -.602)
			tip = _model.transform * Vector3(-.9576, .0405, 0)
			_support_rest = Vector3(-.049, -.109, -.638)
		&"lmg":
			hip = Vector3(.316, -.314, -.576)
			ads = Vector3(0, -.135, -.632)
			tip = _model.transform * Vector3(-.6885, .03204, 0)
			_support_rest = Vector3(-.052, -.108, -.518)
		&"shotgun":
			hip = Vector3(.298, -.315, -.544)
			ads = Vector3(0, -.135, -.595)
			tip = _model.transform * Vector3(-.4815, .0531, 0)
			_support_rest = Vector3(-.051, -.141, -.587)
		&"launcher":
			_model.transform = Transform3D(FORWARD.scaled(Vector3.ONE * LAUNCHER_SCALE), Vector3(0, -.06, .018))
			hip = Vector3(.258, -.186, -.327)
			ads = Vector3(0, -.164, -.425)
			if not _cassette:
				_build_launcher()
			tip = _model.transform * Vector3(-.486, .0819, 0)
			_grip.position = Vector3(.024, -.121, -.231)
			_support_rest = Vector3(-.067, -.145, -.459)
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
		# The RG-4 Body now contains only the fixed front of the launcher.
		if not _salvos.has(id):
			var state := Fx04Salvo.new(id)
			state.mount(Heat, _model.find_child("Body", true, false) as MeshInstance3D)
			_salvos[id] = state
		salvo = _salvos[id]
		salvo.set_view(_fire_fx_visible, _moonlight)
	_flash.position = tip
	_flash.hide()
	animate(0.0, 0.0, 1.0)

func mark_load(kind: int, rifle: Node3D) -> void:
	var parts: Array[MeshInstance3D] = []
	match kind:
		Catalog.Kind.RIFLE:
			parts.append(rifle.get_node("MagazineMesh") as MeshInstance3D)
		Catalog.Kind.SNIPER, Catalog.Kind.LMG:
			parts.append(_magazine as MeshInstance3D)
		Catalog.Kind.SHOTGUN:
			parts.append(_model.find_child("Shells", true, false) as MeshInstance3D)
		Catalog.Kind.LAUNCHER:
			parts.append(_cassette)
			parts.append_array(_charges)
	for piece in parts:
		if piece == null or piece.material_overlay != null:
			continue
		var paint := ShaderMaterial.new()
		paint.shader = preload("res://scripts/ammo_bands.gdshader")
		var box := piece.get_aabb()
		var span := Vector2(box.position.y, box.size.y)
		if kind == Catalog.Kind.LAUNCHER:
			span = Vector2(.197, .28) if piece == _cassette else Vector2(box.position.x, box.size.x)
		paint.set_shader_parameter("span", span)
		paint.set_shader_parameter("longitudinal", kind == Catalog.Kind.LAUNCHER)
		paint.set_shader_parameter("belt", kind == Catalog.Kind.LMG)
		paint.set_shader_parameter("paint", Color("#7dbddd") if kind == Catalog.Kind.LMG else Color("#dc942e"))
		piece.material_overlay = paint

func set_load(magazine: int, reserve: int) -> void:
	if _key == &"launcher":
		var count := clampi(magazine, 0, Catalog.TUBES)
		if _loaded != count:
			_loaded = count
			_indicate(count, true)
		_incoming = clampi(_loaded + reserve, _loaded, Catalog.TUBES)

# Collision sweeps still use the fixed tip. Only the shot and the flash
# originate at the selected channel of the tilted four-tube nose plate.
func muzzle() -> Vector3:
	if _key == &"launcher":
		return transform * _channel((Catalog.TUBES - _loaded) % Catalog.TUBES)
	return tip

func case_port(id: StringName) -> Vector3:
	if id != _key or not is_instance_valid(_model) or not _model.is_visible_in_tree():
		return Vector3.INF
	return OperatorFlight.port(id, _model.global_transform)

func _channel(index: int) -> Vector3:
	var side := -1 if index % 2 == 0 else 1
	var height := 1 if index < 2 else -1
	return tip + Vector3(side, height, 0) * (.03753 * LAUNCHER_SCALE)

func strike(stab: bool) -> void:
	_stabbing = stab
	_age = 0.0

func fire(show_flash: bool, magazine := -1) -> void:
	if _key == &"":
		return
	_age = 0.0
	if not salvo:
		return
	var channel := 0
	if _key == &"launcher":
		_loaded = clampi(magazine if magazine >= 0 else _loaded - 1, 0, Catalog.TUBES - 1)
		channel = Catalog.TUBES - _loaded - 1
		_flash.position = _channel(channel)
		_indicate(_loaded, true)
	else:
		_flash.position = tip
	salvo.fired(channel, _blend > .5, show_flash and visible)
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
				_launcher(progress, tactical)
			else:
				_action(progress, tactical)
			if jam.x > 0.:
				_clear_action(jam)
	_reach(_grip, _right_sleeve, true)
	if _support.visible:
		if bipod:
			bipod.guide(_support)
		_reach(_support, _left_sleeve, false)

# Shared by the A-02, SV-12 and M-75. Clear the well along its axis,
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


# Use the left face of the exported moving bolt, in the same slot space as
# the off-hand. Its local X stroke becomes +Z after the FORWARD transform.
func _bolt_handle() -> Vector3:
	var handle := Vector3(.068, .046, .036)
	if _key == &"lmg":
		handle = Vector3(.114, .032, .073)
	return _model.transform * (_bolt.transform * handle)


func _clear_action(jam: Vector3) -> void:
	var handle := _support_rest
	if _pump:
		_pump.position.x = .064 * jam.y
		handle.z += _pump.position.x * RIFLE_SCALE
	elif _key == &"launcher":
		_cassette.position.x = .085 * jam.y / LAUNCHER_SCALE
		handle = Vector3(.093, -.018, .425 + .085 * jam.y)
	elif _bolt:
		_bolt.position.x = (.015 if _key == &"lmg" else .038) * jam.y
		handle = _bolt_handle()
	var reach := 4.*jam.x*(1. - jam.x)
	_support.position = _support.position.lerp(handle, jam.x) + Vector3(-.064,-.025,0.) * reach
	_support.rotation.z += (.22 if _pump else .87) * jam.x


func _action(progress: float, tactical := false) -> void:
	var stroke := smoothstep(.0, .015, _age) * (1.0 - smoothstep(.025, .09, _age))
	var grip := smoothstep(.06, .23, progress) * (1.0 - smoothstep(.75, .99, progress))
	var reload_grip := Vector3(-.089, -.159, -.215)
	var reload_rot := Vector3(-.2, -.42, .49)
	var rest_rot := Vector3(.4, 0, 0)
	var support_position := _support_rest
	var wrist := Basis.IDENTITY
	if _magazine:
		var box := _key == &"lmg"
		var transfer := magazine_path(progress, tactical, box)
		wrist = transfer.basis
		reload_grip = Vector3(-.132,-.231,-.24) if box else Vector3(-.071,-.125,-.208)
		var moved := Transform3D(wrist, reload_grip + transfer.origin - wrist * reload_grip)
		_magazine.transform = _model.transform.affine_inverse() * moved * _model.transform
		reload_grip += transfer.origin
		if _key == &"sniper":
			stroke = smoothstep(.09, .24, _age) * (1.0 - smoothstep(.32, .51, _age))
	elif _pump:
		stroke = smoothstep(.09, .22, _age) * (1.0 - smoothstep(.24, .36, _age))
		# Three strokes crest on the recorded shell events. Reach the pump
		# before drawing it back so the support hand travels with the slide.
		grip = smoothstep(.05, .18, progress) * (1.0 - smoothstep(.63, .77, progress))
		var insert := pow(sin(progress * TAU * 3.0), 2)
		reload_grip = Vector3(-.043, -.194 + .092 * insert, -.187 - .068 * insert)
		reload_rot = Vector3(.0, -.15, 1.08)
		if tactical:
			reload_grip += Vector3(-.052, .028, .04) * (1. - insert)
		var pull := .38 if tactical else 1.
		stroke = maxf(stroke, pull * smoothstep(.77, .85, progress) * (1.0 - smoothstep(.87, .97, progress)))
		_pump.position.x = .064 * stroke
		support_position.z += _pump.position.x * RIFLE_SCALE
	if _bolt:
		if not _pump:
			var pull := .25 if tactical else 1.
			stroke = maxf(stroke, pull * smoothstep(.8, .875, progress) * (1.0 - smoothstep(.89, .99, progress)))
		_bolt.position.x = (.015 if _key == &"lmg" else .038) * stroke
	var reach := 4.*grip*(1. - grip)
	_support.position = support_position.lerp(reload_grip, grip) + Vector3(-.042, -.061, 0.) * reach
	_support.basis = wrist * Basis.from_euler(rest_rot.lerp(reload_rot, grip))
	if _magazine and _bolt:
		var close := smoothstep(.72, .8, progress) * (1. - smoothstep(.924, .99, progress))
		if _key == &"sniper" and progress >= 1.:
			close = smoothstep(.025,.09,_age) * (1. - smoothstep(.48,.595,_age))
		_support.position = _support.position.lerp(_bolt_handle(), close) + Vector3.LEFT*.19*close*(1.-close)
		_support.basis = _support.basis.slerp(Basis.from_euler(Vector3(-.09,-.17,1.08)), close)

# Break out the four rear sleeves and their crossbars from the operator's
# private instance. Keep the GLB and the rack / encyclopedia untouched.
func _part(parent: Node3D, name_: String, mesh_: ArrayMesh) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = name_
	part.mesh = mesh_
	part.layers = LAYER
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part

func _subset(mesh_: ArrayMesh, source: Mesh, surface: int, arrays: Array, indices: PackedInt32Array) -> void:
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh_.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh_.surface_set_material(mesh_.get_surface_count() - 1, source.surface_get_material(surface))

func _build_launcher() -> void:
	var body := _model.find_child("Body", true, false) as MeshInstance3D
	var display := _model.find_child("Round", true, false) as MeshInstance3D
	display.hide()
	var frame := ArrayMesh.new()
	var pack := ArrayMesh.new()
	var arrays := body.mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var fixed := PackedInt32Array()
	var moving := PackedInt32Array()
	var rims := PackedInt32Array()
	# The fixed collar ends at x=.19692. The sleeves begin inside it.
	for j in range(0, indices.size(), 3):
		var a := indices[j]
		var b := indices[j + 1]
		var c := indices[j + 2]
		var rear := positions[a].x > .197 or positions[b].x > .197 or positions[c].x > .197
		var target := moving if rear else fixed
		target.append(a)
		target.append(b)
		target.append(c)
		if positions[a].x > .468 and positions[b].x > .468 and positions[c].x > .468:
			rims.append(a)
			rims.append(b)
			rims.append(c)
	_subset(frame, body.mesh, 0, arrays, fixed)
	_subset(pack, body.mesh, 0, arrays, moving)
	_cassette = _part(_model, "Cassette", pack)
	# Reuse the four recessed tail rings as receiver sockets on the back plate.
	var sockets := ArrayMesh.new()
	_subset(sockets, body.mesh, 0, arrays, rims)
	_sockets = _part(_model, "Sockets", sockets)
	_sockets.position.x = -.281
	# Separate pairs of existing blue side lamps by their machined centres.
	arrays = body.mesh.surface_get_arrays(1)
	positions = arrays[Mesh.ARRAY_VERTEX]
	indices = arrays[Mesh.ARRAY_INDEX]
	fixed = PackedInt32Array()
	var lamps: Array[PackedInt32Array] = []
	for i in Catalog.TUBES:
		lamps.append(PackedInt32Array())
	for j in range(0, indices.size(), 3):
		var v := positions[indices[j]]
		var index := roundi((v.x + .10962) / .01692)
		var target := fixed if v.y > .14 else lamps[index]
		target.append_array(indices.slice(j, j + 3))
	_subset(frame, body.mesh, 1, arrays, fixed)
	for i in Catalog.TUBES:
		var lamp := ArrayMesh.new()
		_subset(lamp, body.mesh, 1, arrays, lamps[i])
		_cells.append(_part(_model, "Cell%d" % i, lamp))
	body.mesh = frame
	# Stowed charges use the original body and bronze rear bands. The
	# deployed stabilizers of the display round do not fit inside a tube.
	arrays = display.mesh.surface_get_arrays(0)
	positions = arrays[Mesh.ARRAY_VERTEX]
	indices = arrays[Mesh.ARRAY_INDEX]
	fixed = PackedInt32Array()
	for j in range(0, indices.size(), 3):
		var a := indices[j]
		var b := indices[j + 1]
		var c := indices[j + 2]
		if maxf(positions[a].x, maxf(positions[b].x, positions[c].x)) < -.01:
			fixed.append(a)
			fixed.append(b)
			fixed.append(c)
	var charge := ArrayMesh.new()
	_subset(charge, display.mesh, 0, arrays, fixed)
	for i in Catalog.TUBES:
		var shell := _part(_cassette, "Charge%d" % i, charge)
		var axis := Vector3(.509, .0819 + (.03726 if i < 2 else -.03726), .03726 if i % 2 == 0 else -.03726)
		shell.scale = Vector3(.62, .83, .83)
		shell.position = axis - Vector3(0, -.19161, .07407) * shell.scale
		_charges.append(shell)

func _indicate(count: int, seated: bool) -> void:
	var state := count if seated else count + Catalog.TUBES + 1
	if state == _indicated:
		return
	_indicated = state
	_sockets.visible = not seated
	for i in Catalog.TUBES:
		_charges[i].visible = i >= Catalog.TUBES - count
		_cells[i].visible = seated and i < count

func _launcher(progress: float, tactical := false) -> void:
	# Two points of contact: shoulder and trigger. Let the forward end
	# kick first and settle back against the pad, even in aimed fire.
	var kick := smoothstep(.0, .026, _age) * (1.0 - smoothstep(.027, .27, _age))
	var shoulder := Vector3(0, -.113, .212)
	rotation = Vector3(.014 * _blend + .028 * kick, -.008 * kick, -.015 * kick)
	position = shoulder - basis * shoulder + Vector3(0, 0, .012 * kick)
	# Unlatch, draw the spent block straight back and lower it past the
	# bottom edge. Bring up the replacement at a different angle and seat it.
	var hold := smoothstep(.045, .232, progress) * (1.0 - smoothstep(.755, .96, progress))
	var unlocked := smoothstep(.229, .307, progress) * (1.0 - smoothstep(.678, .762, progress))
	var away := smoothstep(.295, .467, progress) * (1.0 - smoothstep(.515, .685, progress))
	var incoming := progress >= .49
	var motion := smoothstep(.19, .45, progress) * (1.0 - smoothstep(.53, .78, progress))
	var impact := smoothstep(.68, .75, progress) * (1.0 - smoothstep(.75, .83, progress))
	rotation += Vector3(.041, -.037, .043) * motion + Vector3(.016, .025, 0) * impact
	position += Vector3(.026, -.031, -.019) * motion + Vector3(0, .009, -.021) * impact
	var pivot := Vector3(.093, -.018, .425)
	var offset := Vector3(0, 0, .161 * unlocked) + Vector3(-.101, -.771, -.085) * away
	var transfer := smoothstep(.425, .55, progress)
	if tactical:
		offset += Vector3(-.112, -.02, .116) * away * (1. - transfer)
	var turn := Basis.from_euler(Vector3(.12,.39,-.23).lerp(Vector3(.15,.55,-.43), transfer) * away)
	var move := Transform3D(turn, pivot + offset - turn * pivot)
	_cassette.transform = _model.transform.affine_inverse() * move * _model.transform
	_indicate(_incoming if incoming and progress < 1.0 else _loaded, unlocked < .08)
	var arc := 4.0 * hold * (1.0 - hold)
	_support.position = _support_rest.lerp(pivot + offset, hold) + Vector3(.092, -.192, 0) * arc
	_support.basis = turn * Basis.from_euler(Vector3(.23, 0, 0).lerp(Vector3(-.38, .25, -1.19), hold))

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
