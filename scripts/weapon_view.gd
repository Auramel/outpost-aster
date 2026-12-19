extends Node3D
## Presentation in the player's existing weapon slot. No damage or ammo state.

const Burst = preload("res://assets/fx01/kit/burst.gd")
const MODEL := "res://assets/art/models/arsenal/%s.glb"
const LAYER := AsterModels.VIEWMODEL_LAYER
const FORWARD := Basis(Vector3.UP, -PI * .5)
const RIFLE_ORIGIN := Vector3(0, -.034, -.228)
const RIFLE_SCALE := 1.5
const LAUNCHER_SCALE := 1.24
const Catalog = preload("res://scripts/weapon_tuning.gd")
const RELEASE := Catalog.RELEASE_TIME

# Public anchors are in weapon-slot space. The player owns movement, collision,
# field of view, recoil and the transition between hip fire and the sights.
var hip := Vector3.ZERO
var ads := Vector3.ZERO
var tip := Vector3.ZERO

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
var _round: Node3D
var _pin: Node3D
var _flash: MeshInstance3D
var _light: OmniLight3D
var _age := INF
var _blend := 0.0
var _variant := 0
var _port := 0

func _build() -> void:
	_grip = AsterModels.attach(self, &"carbine_grip", Vector3.ZERO, Vector3.ONE, false)
	_support = AsterModels.attach(self, &"carbine_support", Vector3.ZERO, Vector3.ONE, false)
	_grip.layers = LAYER
	_support.layers = LAYER
	_right_sleeve = _sleeve(_grip)
	_left_sleeve = _sleeve(_support)
	Burst.prepare()
	_flash = AsterEffects.rifle_flash(self, Vector3.ZERO)
	_flash.layers = LAYER
	_light = OmniLight3D.new()
	_light.light_color = Color("#ffc18a")
	_light.omni_range = 1.65
	_light.light_cull_mask = LAYER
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
		for piece: MeshInstance3D in art.find_children("*", "MeshInstance3D", true, false):
			piece.layers = LAYER
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_models[id] = art
		add_child(art)
	return _models[id]

func equip(id: StringName) -> void:
	if _model:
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
	_round = _model.find_child("Round", true, false) as Node3D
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
			hip = Vector3(.345, -.351, -.491)
			ads = Vector3(0, -.161, -.532)
			tip = _model.transform * Vector3(-.486, .0819, 0)
			_grip.position = Vector3(.024, -.143, -.221)
			_support_rest = Vector3(-.087, -.16, -.459)
		&"knife":
			var blade := Basis.from_euler(Vector3(.67, .81, -.12)) * FORWARD
			blade = blade.scaled(Vector3.ONE * 1.42)
			_model.transform = Transform3D(blade, blade * Vector3(-.071, 0, 0))
			hip = Vector3(.328, -.295, -.485)
			ads = hip
			tip = _model.transform * Vector3(-.201, 0, 0)
			_grip.position = Vector3(.021, -.009, .004)
		&"frag", &"pulse":
			var shell := Basis(Vector3.UP, -.48).scaled(Vector3.ONE * 1.47)
			_model.transform = Transform3D(shell, Vector3(0, .051, -.023))
			hip = Vector3(.25, -.226, -.429)
			ads = hip
			tip = Vector3(0, .083, -.074)
			_grip.position = Vector3(.025, .019, -.012)
	_flash.position = tip
	_flash.hide()
	animate(0.0, 0.0, 1.0)

func fire(show_flash: bool) -> void:
	if _key == &"":
		return
	_age = 0.0
	if _key in [&"knife", &"frag", &"pulse"]:
		return
	var heavy := _key != &"lmg"
	var aimed := _blend > .5
	# Advance cosmetic variation without touching the simulation's RNG.
	_variant = (_variant + 1) % 4
	_flash.position = tip
	if _key == &"launcher":
		# Four separate channels around the centre of the RG-4 nose plate.
		_flash.position += Vector3(-1 if _port % 2 == 0 else 1, 1 if _port < 2 else -1, 0) * (.03726 * LAUNCHER_SCALE)
		_port = (_port + 1) % Catalog.TUBES
	_flash.mesh = Burst.select(_variant, heavy and not aimed, aimed)
	_flash.scale = Vector3.ONE * (.85 if aimed else 1.1 if heavy else 1.37)
	_light.light_energy = 1.6 if aimed else 4.0
	_flash.visible = show_flash

func animate(delta: float, blend: float, progress: float) -> void:
	if _key == &"":
		return
	_age += delta
	_blend = blend
	match _key:
		&"knife":
			_slash()
		&"frag", &"pulse":
			_throw()
		_:
			if _age > (.032 if blend > .5 else .052):
				_flash.hide()
			_action(progress)
	_reach(_grip, _right_sleeve, true)
	if _support.visible:
		_reach(_support, _left_sleeve, false)

func _action(progress: float) -> void:
	var stroke := smoothstep(.0, .015, _age) * (1.0 - smoothstep(.025, .09, _age))
	var grip := smoothstep(.06, .25, progress) * (1.0 - smoothstep(.79, .99, progress))
	var reload_grip := Vector3(-.089, -.159, -.215)
	var reload_rot := Vector3(-.2, -.42, .49)
	var rest_rot := Vector3(.4, 0, 0)
	var support_position := _support_rest
	if _magazine:
		var draw := smoothstep(.24, .47, progress) * (1.0 - smoothstep(.57, .81, progress))
		var box := _key == &"lmg"
		var offset := draw * Vector3(-.099, -.397 if box else -.288, .017)
		var swivel := Basis.from_euler(Vector3(.11, -.09, -.18) * draw)
		# Rotate the entire cassette around the hand, not around the GLB origin.
		reload_grip = (Vector3(-.132, -.231, -.24) if box else Vector3(-.071, -.152, -.208))
		var moved := Transform3D(swivel, reload_grip + offset - swivel * reload_grip)
		_magazine.transform = _model.transform.affine_inverse() * moved * _model.transform
		reload_grip += offset
		if _key == &"sniper":
			stroke = smoothstep(.09, .24, _age) * (1.0 - smoothstep(.32, .51, _age))
	elif _pump:
		stroke = smoothstep(.09, .22, _age) * (1.0 - smoothstep(.24, .36, _age))
		# Load from below the receiver, then return to the slide for the final stroke.
		grip = smoothstep(.05, .2, progress) * (1.0 - smoothstep(.62, .77, progress))
		var insert := pow(sin(progress * TAU * 3.0), 2)
		reload_grip = Vector3(-.043, -.194 + .092 * insert, -.187 - .068 * insert)
		reload_rot = Vector3(.0, -.15, 1.08)
		stroke = maxf(stroke, smoothstep(.77, .85, progress) * (1.0 - smoothstep(.87, .97, progress)))
		_pump.position.x = .064 * stroke
		support_position.z += _pump.position.x * RIFLE_SCALE
	elif _round:
		rest_rot = Vector3(.23, 0, 0)
		reload_grip = _load_rocket(progress)
		reload_rot = Vector3(.1, -.28, .96)
	if _bolt:
		stroke = maxf(stroke, smoothstep(.8, .875, progress) * (1.0 - smoothstep(.89, .99, progress)))
		_bolt.position.x = (.015 if _key == &"lmg" else .038) * stroke
	_support.position = support_position.lerp(reload_grip, grip)
	_support.rotation = rest_rot.lerp(reload_rot, grip)

func _load_rocket(progress: float) -> Vector3:
	# Round is parked below the launcher in the presentation GLB. Show it only
	# while the left hand brings it up to the open front of the launcher.
	_round.visible = progress > .24 and progress < .72
	var lift := smoothstep(.24, .5, progress)
	var seat := smoothstep(.51, .76, progress)
	var channel := Vector3(-.486, .11916, .03726)
	var round_center := channel + Vector3(-.26 + .553 * seat, -.475 * (1.0 - lift), .155 * (1.0 - lift))
	_round.position = round_center - Vector3(0, -.19161, .07407)
	return _model.transform * (round_center + Vector3(-.115 * seat, -.053, .044))

func _slash() -> void:
	var pull := smoothstep(.0, .06, _age) * (1.0 - smoothstep(.06, .14, _age))
	var sweep := smoothstep(.045, .18, _age) * (1.0 - smoothstep(.19, .33, _age))
	position = Vector3(.061, .07, .088) * pull + Vector3(-.377, .223, -.184) * sweep
	rotation = Vector3(.19, -.44, -.65) * pull + Vector3(-.45, .58, .63) * sweep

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
