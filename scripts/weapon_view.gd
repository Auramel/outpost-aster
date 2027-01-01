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
# Present the open muzzle ahead of the chest and to the left of the sight.
const LOAD_CENTER := Vector3(.468,-.148,-.371)
const LOAD_TURN := Vector3(.443,.818,-.836)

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
var bolt_grasp := 0.
var right_bolt := 0.
var magazine_grasp := 0.
var _trigger: Node3D
var _trigger_rest: Basis
var pad: Node3D
var feed: RefCounted
var post := Vector3.ZERO
var _lip := Vector3.ZERO
var push := 0.
var _belt: Node3D
var _feed_rest: Vector3
var _bolt: Node3D
var _magazine: Node3D
var _eject: Node3D
var _bolt_grip: Vector3
var _reload_grip: Vector3
var _feed_cover: Node3D
var _bridge: Node3D
var _bridge_rest: Transform3D
var cover_grasp := 0.
var feed_grasp := 0.
var _cover: Node3D
var _front_sight: Node3D
var _rear_sight: Node3D
var _sling: Node3D
var _shoulder: Vector3
var _rocket: Node3D
var rocket_hold := 0.
var rocket_push := 0.
var _mouth: Vector3
const ROUND_HALF := .145
var _pin: Node3D
var _flash: MeshInstance3D
var _light: OmniLight3D
var _age := INF
var _stabbing := false
var _blend := 0.0

func _build() -> void:
	# Empty grip sockets drive the skinned hand in all three cameras.
	_grip = MeshInstance3D.new()
	_support = MeshInstance3D.new()
	for hand: MeshInstance3D in [_grip, _support]:
		hand.layers = LAYER
		hand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(hand)
	Burst.prepare()
	Fx04Flare.prepare(Burst.ATLAS)
	_flash = AsterEffects.rifle_flash(self, Vector3.ZERO)
	_flash.layers = AsterModels.VIEWMODEL_LAYER | 1
	_light = OmniLight3D.new()
	_light.light_color = Color("#ffc18a")
	_light.omni_range = 1.65
	_light.light_cull_mask = LAYER
	_light.hide()
	_flash.add_child(_light)
	_light.position = Vector3.FORWARD * .12

func pull(value: float) -> void:
	if _trigger:
		var stroke := .048 if _key == &"launcher" else (.18 if _key == &"sniper" else .24)
		_trigger.basis = _trigger_rest * Basis(Vector3.BACK, stroke * value)

func _assembly(id: StringName) -> Node3D:
	if not _models.has(id):
		var scene := load(MODEL % id) as PackedScene
		var art := scene.instantiate() as Node3D
		if id in [&"knife", &"frag", &"pulse"]:
			preload("res://scripts/factory_marks.gd").weapon(art, id)
		if id == &"lmg":
			feed = preload("res://scripts/pkm_feed.gd").new()
			feed.setup(art)
		if id == &"launcher":
			preload("res://scripts/launcher_sight.gd").new().setup(art)
			_rocket = (load(MODEL % "rg4_load") as PackedScene).instantiate() as Node3D
			_rocket.name = "LoadingRocket"
			_rocket.hide()
			art.add_child(_rocket)
		for piece: MeshInstance3D in art.find_children("*", "MeshInstance3D", true, false):
			piece.layers = LAYER
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Modules.sync(art, id)
		_models[id] = art
		add_child(art)
	return _models[id]

func equip(id: StringName, _tuning: AsterTuning = null) -> void:
	pull(0.)
	if _belt:
		_belt.position = _feed_rest
		_belt.rotation.x = 0.
	_trigger = null
	_belt = null
	pad = null
	magazine_grasp = 0.
	bolt_grasp = 0.
	right_bolt = 0.
	if salvo:
		# Stowing cancels any live flash and pending gas, but keeps the metal warm.
		salvo.set_view(false, _moonlight)
		Fx04Flare.sync(salvo, _flash, _light)
		salvo = null
	if _model:
		if _key == &"launcher":
			_age = INF
			_rocket.hide()
			rocket_hold = 0.
		elif _magazine:
			if not _feed_cover:
				_magazine.transform = Transform3D.IDENTITY
			_bolt.transform = Transform3D.IDENTITY
			if _feed_cover:
				_feed_cover.rotation.z = 0.
				_bridge.transform = _bridge_rest
				cover_grasp = 0.
				feed_grasp = 0.
		_model.hide()
		_model = null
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
	_trigger = _model.get_node_or_null("Trigger") as Node3D
	if _trigger:
		_trigger_rest = _trigger.basis
		pad = _trigger.get_node("TriggerPad")
	_belt = _model.find_child("Belt", true, false) as Node3D
	if _belt:
		_feed_rest = _belt.position
	_magazine = _model.find_child("Magazine", true, false) as Node3D
	_bolt = _model.find_child("Bolt", true, false) as Node3D
	_eject = _model.get_node_or_null("Eject") as Node3D
	_feed_cover = _model.get_node_or_null("FeedCover") as Node3D
	if _feed_cover:
		_bridge = _model.get_node("Optic") as Node3D
		_bridge_rest = _bridge.transform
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
			post = _anchor("FrontSightMount")
			_cover = _model.get_node("Cover")
			_sling = _model.get_node("Sling")
			_front_sight = _model.get_node("FrontSight")
			_rear_sight = _model.get_node("RearSight")
			_shoulder = _anchor("Shoulder")
			_mouth = (_model.get_node("Muzzle") as Node3D).position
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
		_support_rest = _anchor("Grip_L") + Vector3(-.031, -.013, .015)
		if id == &"launcher":
			_grip.position += Vector3(.037, -.045, 0)
			_grip.rotation.z = -.78
			_support_rest = _anchor("Grip_L") + Vector3(-.046, -.021, 0)
		else:
			_bolt_grip = (_model.get_node("BoltGrip") as Node3D).position
			if id == &"lmg":
				_support_rest = _anchor("Grip_L") + Vector3(.013,-.009,.053)
				_reload_grip = _anchor("BoxGrip") + Vector3.LEFT * .046
			else:
				_reload_grip = _anchor("MagSeat") + Vector3(-.068, -.045 if id == &"sniper" else -.117, 0)
		if id == &"shotgun":
			_support_rest.z -= .028
		if id in [&"shotgun", &"sniper"]:
			var box := (_magazine as MeshInstance3D).get_aabb()
			_lip = _model.transform * Vector3(box.get_center().x,box.end.y,box.get_center().z)
		_support.position = _support_rest
		if not _salvos.has(id):
			var state := Fx04Salvo.new(id)
			state.mount(Heat, _model.find_child("Body", true, false) as MeshInstance3D)
			_salvos[id] = state
		salvo = _salvos[id]
		salvo.set_view(_fire_fx_visible, _moonlight)
	_flash.position = tip
	_flash.hide()
	if not salvo:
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
	if _key == &"launcher":
		_rocket.hide()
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
		bipod: RefCounted = null, tactical := false, jam := Vector3.ZERO, motion: RefCounted = null) -> void:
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
			if motion:
				_sample(motion,tactical)
			elif _key == &"launcher":
				_launcher(progress, tactical)
			else:
				_action(progress, tactical)
			if jam.x > 0.:
				right_bolt = 0.
				_clear_action(jam)
	if _support.visible and bipod:
		bipod.guide(_support)

# Shared by the A-02, DK-12, SV-12 and M-75. Clear the well along its axis,
# roll towards the belt, then feed the replacement straight up. All parts
# sample a continuous path, including the hand-off at the pouch.
func magazine_path(t: float, retained: bool, key: StringName, extension := 0.) -> Transform3D:
	var clear := smoothstep(.24, .39, t) * (1. - smoothstep(.57, .72, t))
	var carry := smoothstep(.325, .46, t) * (1. - smoothstep(.505, .64, t))
	var exchange := smoothstep(.425, .55, t)
	var exit := Vector3(-.171,-.061,.158) if retained else Vector3(-.066,-.153,.038)
	var feed := Vector3(-.138,-.114,.089)
	var stroke := .222
	var swivel := Vector3(.13, -.09, -.18)
	var roll := Vector3(.096, .125, -.173)
	match key:
		&"lmg":
			# Sling the heavy box in close to the chest. Let the elbow
			# take its weight only after the belt has cleared the cover.
			stroke = .286
			exit = Vector3(-.119,-.042,.174) if retained else Vector3(-.069,-.066,.129)
			feed = Vector3(-.095,-.057,.128)
			swivel = Vector3(.072,-.049,-.27)
			roll = Vector3(.047,.062,-.115)
		&"sniper":
			stroke = .171
			swivel = Vector3(.16,-.18,-.34)
			roll = Vector3(.12,.21,-.19)
		&"shotgun":
			stroke = .199
			swivel = Vector3(.18,-.13,-.26)
			roll = Vector3(.15,.16,-.14)
	var offset := Vector3.DOWN * (stroke + extension) * clear
	offset += exit.lerp(feed, exchange) * carry
	swivel += roll * (1. - 2.*exchange)
	return Transform3D(Basis.from_euler(swivel * carry), offset)


# BoltGrip is a sibling of Bolt. Follow the moving handle into slot space.
func _bolt_handle() -> Vector3:
	return _model.transform * (_bolt.transform * _bolt_grip) + Vector3.LEFT * .035


func _clear_action(jam: Vector3) -> void:
	bolt_grasp = jam.x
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


# The bolt handle is on the right. Lift around the bore, draw, feed and lock.
# On the last shot the bolt stays back until the replacement box is seated.
func _sniper_cycle(t: float, retained: bool) -> void:
	var loading := t < 1. and not retained
	var open := 0.
	var rear := 0.
	var grasp := 0.
	if loading:
		var age := _age if is_finite(_age) else t*Catalog.RELOAD[Catalog.Kind.SNIPER]
		grasp = smoothstep(.012,.13,age)*(1.-smoothstep(.285,.48,age))
		grasp = maxf(grasp,smoothstep(.745,.809,t)*(1.-smoothstep(.93,.994,t)))
		rear = smoothstep(.18,.294,age)*(1.-smoothstep(.81,.878,t))
		open = smoothstep(.12,.19,age)*(1.-smoothstep(.874,.932,t))
	elif t >= 1.:
		# Match the imported Action track and the right-hand window in bake.gd.
		var step := Catalog.SNIPER_FRAME
		open = smoothstep(Catalog.SNIPER_LIFT,21.*step,_age)*(1.-smoothstep(33.*step,36.*step,_age))
		rear = smoothstep(24.*step,26.*step,_age)*(1.-smoothstep(Catalog.SNIPER_FEED,32.*step,_age))
		grasp = smoothstep(8.*step,13.*step,_age)*(1.-smoothstep(38.*step,Catalog.SNIPER_RELEASE,_age))
	var pivot := Vector3(0.,.027,0.)
	var turn := Basis(Vector3.RIGHT,open*.81)
	_bolt.transform = Transform3D(turn,pivot-turn*pivot+Vector3.RIGHT*.065*rear)
	right_bolt = grasp


# A partial magazine leaves the action closed. Separate the two weights
# so the glove cannot rotate twice as it releases the replacement.
func box_hold(t: float, retained: bool, key: StringName) -> float:
	var start := .045 if key != &"lmg" else .082
	var stop := .94 if retained else .832
	if key == &"sniper":
		stop = .834
	if key == &"lmg":
		stop = .807
	return smoothstep(start,.224,t)*(1.-smoothstep(.721,stop,t))


func handle_hold(t: float, retained: bool, key: StringName) -> float:
	if retained or key == &"sniper":
		return 0.
	if key == &"lmg":
		return smoothstep(.788,.86,t)*(1.-smoothstep(.905,.996,t))
	return smoothstep(.721,.812,t)*(1.-smoothstep(.885,.999,t))


func _action(progress: float, tactical := false) -> void:
	var box := _key == &"lmg"
	var transfer := magazine_path(progress, tactical, _key)
	var moved := Transform3D(transfer.basis, _reload_grip + transfer.origin - transfer.basis * _reload_grip)
	_magazine.transform = _model.transform.affine_inverse() * moved * _model.transform
	if box:
		# Carry the optic and its pane on the hinged top rail. The
		# receiver and the gameplay sight axis stay in weapon space.
		var lift := smoothstep(.084,.219,progress)*(1.-smoothstep(.767,.831,progress))
		_feed_cover.rotation.z = 1.16*lift
		var hinge := _feed_cover.position
		_bridge.transform = Transform3D(_feed_cover.basis,hinge-_feed_cover.basis*hinge)*_bridge_rest
		var release := smoothstep(.012,.087,progress)*(1.-smoothstep(.205,.321,progress))
		var close_lid := smoothstep(.704,.764,progress)*(1.-smoothstep(.841,.951,progress))
		cover_grasp = release + close_lid
		feed_grasp = smoothstep(.581,.69,progress)*(1.-smoothstep(.706,.765,progress))
		if _belt:
			var feed := smoothstep(.003,.026,_age)*(1.-smoothstep(.041,.073,_age))
			var lay := smoothstep(.615,.68,progress)*(1.-smoothstep(.713,.765,progress))
			_belt.position = _feed_rest + Vector3.UP*.010*feed + Vector3(.012,.019,.032)*lay
			_belt.rotation.x = .27*lay
	var stroke := smoothstep(.0, .015, _age) * (1.0 - smoothstep(.025, .09, _age))
	var draw := smoothstep(.845 if box else .8,.896 if box else .875,progress)
	if not tactical:
		stroke = maxf(stroke,draw*(1.-smoothstep(.9,.952,progress)))
	_bolt.position.x = (.015 if box else .038)*stroke
	var grip := box_hold(progress,tactical,_key)
	var reach := 4.*grip*(1.-grip)
	_support.position = _support_rest.lerp(_reload_grip + transfer.origin,grip) + Vector3(-.054,-.082,.012)*reach
	var rest_rot := Vector3(.04 if box else .4, 0, 0)
	_support.basis = transfer.basis * Basis.from_euler(rest_rot.lerp(Vector3(-.2,-.42,.49),grip))
	if _key == &"sniper":
		_sniper_cycle(progress,tactical)
	var close := handle_hold(progress,tactical,_key)
	bolt_grasp = close
	magazine_grasp = grip
	_support.position = _support.position.lerp(_bolt_handle(), close) + Vector3.LEFT*.19*close*(1.-close)
	_support.basis = _support.basis.slerp(Basis.from_euler(Vector3(-.09,-.17,1.08)), close)


func tube_turn(progress: float) -> float:
	return smoothstep(.032,.245,progress)*(1.-smoothstep(.683,.974,progress))


func _launcher(progress: float, loaded := false) -> void:
	# The right hand keeps the tube. A single presentation round follows
	# the left hand, then slides tail first through the front collar.
	var kick := smoothstep(.0, .026, _age) * (1.0 - smoothstep(.027, .27, _age))
	var lift := smoothstep(.08,.229,progress)*(1.-smoothstep(.77,.96,progress))
	var latch := smoothstep(.604,.68,progress)*(1.-smoothstep(.68,.74,progress))
	rotation = Vector3(.028,-.008,-.015)*kick + Vector3(.016,.025,0.)*latch
	position = _shoulder - basis * _shoulder + Vector3(0., .004*latch, .012*kick-.012*latch)
	_front_sight.rotation.z = 0.
	_rear_sight.rotation.z = 0.
	_cover.rotation.z = 2.67
	_sling.rotation.x = .18*lift + .065*kick
	rocket_hold = smoothstep(.045,.229,progress)*(1.-smoothstep(.663,.938,progress))
	rocket_push = smoothstep(.441,.636,progress)
	var align := smoothstep(.229,.44,progress)
	var swing := sin(PI*align)
	_rocket.visible = progress >= .229 and (progress < 1. or loaded)
	_rocket.position = _mouth + Vector3(lerpf(-.198,-.054,rocket_push),0.,0.)
	_rocket.position += Vector3(.410,-.747,-.139)*(1.-align) + Vector3(-.127,-.053,-.022)*swing
	_rocket.rotation = Vector3(.0,-.16,-.38)*(1.-align)
	_support.position = _support_rest.lerp(_model.transform * _rocket.position,rocket_hold)
	_support.rotation = Vector3(.23,0,0)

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


func _sample(motion: RefCounted, loaded: bool) -> void:
	_support.rotation = Vector3.ZERO
	_support.position = _support_rest
	var path: Transform3D = motion.magazine
	var action: Vector3 = motion.action
	if _key == &"launcher":
		_cover.rotation.z = 2.67
		rocket_hold = motion.weight(0) if motion.loading else 0.
		_sling.rotation.x = .18*sin(PI*motion._time/motion._clip.length) if motion.loading else 0.
		_round_path(motion,path,loaded)
		return
	if _belt:
		feed.pose(motion,loaded,motion._clip == motion._library.get_animation(&"shots"))
	else:
		# Imported magazines share the receiver origin. Rotate at the feed lip.
		path.origin += _lip-path.basis*_lip
		_magazine.transform = _model.transform.affine_inverse()*path*_model.transform
	var pivot := Vector3(0.,.027,0.)
	var turn := Basis(Vector3.RIGHT,action.y)
	_bolt.transform = Transform3D(turn,pivot-turn*pivot+Vector3.RIGHT*.073*action.x)
	if _feed_cover:
		_feed_cover.rotation.z = action.z
		var hinge := _feed_cover.position
		_bridge.transform = Transform3D(_feed_cover.basis,hinge-_feed_cover.basis*hinge)*_bridge_rest


func _round_path(motion: RefCounted, path: Transform3D, loaded: bool) -> void:
	if not motion.loading:
		_rocket.hide()
		_rocket.transform = Transform3D(Basis.IDENTITY,_mouth + Vector3.RIGHT*(.151 if loaded else 0.))
		push = 0.
		return
	var frame: float = motion._time/motion._clip.step
	_rocket.visible = frame >= 32. and frame < 89.
	# Follow the original lift, then use the length of the RG-4 round.
	var align := smoothstep(40.,53.,frame)
	var advance := smoothstep(44.,89.,frame)
	var offset := Vector3(-.104,0,0) + _model.basis.inverse()*path.origin*.435
	var stroke := Vector3(lerpf(-.274,.151,advance),0,0)
	var turn := FORWARD.transposed()*path.basis*FORWARD
	_rocket.transform = Transform3D(turn.slerp(Basis.IDENTITY,align),_mouth+offset.lerp(stroke,align))
	push = smoothstep(-.128,.128,stroke.x)
