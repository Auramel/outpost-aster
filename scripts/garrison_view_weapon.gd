extends "res://scripts/weapon_view.gd"
## Third-person hardware only. Reuse the operator's physical magazine/bolt
## paths without its camera, view layers, inventory, lights or shot events.

const Rest := preload("res://scripts/garrison_rest.gd")
const Routes := preload("res://scripts/garrison_routes.gd")
const Bipod := preload("res://scripts/operator_bipod.gd")
const View := preload("res://scripts/operator_view.gd")
const Hmg := preload("res://scripts/manual_hmg.gd")
const Fault := preload("res://scripts/sand_fault.gd")
var bipod: Bipod
var feed_fault: Fault
var _post := Vector3.INF
var _rest_target := Vector3.INF
var mount: Node3D
var butt := Vector3.ZERO
var contact := [Vector3.INF,Vector3.INF]
var frame := Basis.IDENTITY
var kick := 0.
var _tool: AsterRepairTuning
var _attachments: Array[MeshInstance3D] = []
var _grip_right := Vector3.ZERO
var _pull := 0.
var _settled := false
var _kind := -1
var _ammunition: AsterTuning


func bind(game: Node, slot: int) -> void:
	if slot < 2:
		mount = game.player.emplacements[0 if slot == 0 else 3]
		_key = &"repair"
		_tool = game.player.repair_tuning
		var housing := AsterModels.attach(self, &"repair")
		preload("res://scripts/factory_marks.gd").repair(housing)
		for i in AsterRepairTuning.MODULES.size():
			_attachments.append(AsterModels.attach(self, AsterRepairTuning.MODULES[i], AsterRepairTuning.POSITIONS[i]))
		tip = AsterPlayer.REPAIR_TIP
		_grip_right = AsterPlayer.FIRING_GRIP
		hide()
		return
	_key = &"sniper" if slot == 2 else (&"lmg" if slot in [4,6] else &"rifle")
	_support = MeshInstance3D.new()
	add_child(_support)
	if _key == &"rifle":
		_model = AsterCarbineModel.SCENE.instantiate() as Node3D
		AsterCarbineModel.dress_display(_model)
		_model.transform = AsterCarbineModel.FRAME
		_support_rest = AsterPlayer.SUPPORT_GRIP
		_grip_right = AsterPlayer.CARBINE_GRIP
	else:
		_model = (load(MODEL % _key) as PackedScene).instantiate() as Node3D
		Modules.sync(_model, _key)
		_model.transform = Transform3D(FORWARD.scaled(Vector3.ONE * RIFLE_SCALE), RIFLE_ORIGIN)
		_support_rest = _anchor("Grip_L") + Vector3(-.031, -.013, .015)
		_grip_right = _anchor("Grip_R") + Vector3(.025, 0, 0)
	add_child(_model)
	_magazine = _model.get_node("Magazine")
	if _key == &"lmg":
		_support_rest = _anchor("Grip_L") + Vector3(.013,-.009,.053)
		_reload_grip = _anchor("BoxGrip") + Vector3.LEFT*.046
		_feed_cover = _model.get_node("FeedCover")
		_bridge = _model.get_node("Optic")
		_bridge_rest = _bridge.transform
		# The GLB belt travels with the detachable box. Only the player
		# replaces this assembly with the independently animated feed.
		_belt = _magazine.get_node("Belt")
		_feed_rest = _belt.position
	else:
		_reload_grip = _anchor("MagSeat") + Vector3(-.068, -.045 if _key == &"sniper" else -.117, 0)
	_bolt_grip = (_model.get_node("BoltGrip") as Node3D).position
	_bolt = _model.get_node("Bolt")
	_trigger = _model.get_node("Trigger")
	_trigger_rest = _trigger.basis
	pad = _trigger.get_node("TriggerPad")
	if _key == &"rifle":
		_magazine.name = "MagazineMesh"
	_kind = Catalog.IDS.find(_key)
	_ammunition = game.player.weapons.tunings[_kind]
	_eject = _model.get_node("Eject")
	tip = _anchor("Muzzle")
	butt = _anchor("Butt")
	if slot in Rest.STATIONS:
		_post = Routes.NODES[slot]
		bipod = Bipod.new()
		bipod.attach_rest(self,_kind,View.WORLD_GRIP.basis.x.length())


func _fit_tool() -> void:
	# Mirror the existing installed modules, including deployment in progress.
	for i in _attachments.size():
		var part := _attachments[i]
		var source := _tool._modules[i]
		part.visible = source.visible
		if part.visible:
			part.transform = source.transform


func _handles() -> void:
	var barrel: Node3D = mount.gun
	frame = barrel.global_basis.orthonormalized()
	contact[1] = barrel.to_global(Vector3(.169, 1.053, .906))
	var left := barrel.to_global(Vector3(-.169, 1.053, .906))
	if mount.reload_left > 0.:
		var t: float = 1. - mount.reload_left / Hmg.Config.HMG_RELOAD
		var grasp := smoothstep(.02,.24,t) * (1.-smoothstep(.72,.94,t))
		var feed_hand := smoothstep(.64,.75,t) * (1.-smoothstep(.81,.93,t))
		left = left.lerp(mount._cassette.to_global(Vector3(-.315,.99,.528)),grasp)
		left = left.lerp(mount.belt.to_global(Vector3(-.193,1.091,.397)),feed_hand)
	contact[0] = left


func present(activity: StringName, target: Vector3, phase: float, pace: float, wave: float, ease: float, lift := 1.) -> void:
	contact[0] = Vector3.INF
	contact[1] = Vector3.INF
	var tool := _key == &"repair"
	var draw := tool and not visible
	visible = activity not in [&"bed",&"dead"] and (not tool or activity == &"repair")
	if not visible:
		if bipod:
			bipod.on_rest(self,false)
		if activity == &"gun" and is_instance_valid(mount):
			_handles()
		return
	if tool:
		_fit_tool()
	var aiming := activity in [&"fire",&"repair"]
	var loading := activity == &"reload"
	# The post uses the same service posture for clearing a jam and reloading.
	var clearing := loading and feed_fault != null and feed_fault.remaining > 0.
	var progress := clampf(phase,0.,1.) if loading and not clearing else 1.
	var low := sin(progress*PI) if loading else 0.
	kick = smoothstep(0.,.025,_age)*(1.-smoothstep(.026,.106,_age))
	var shoulder := Vector3(.109,1.327,-.119) if not tool else Vector3(.172,1.19,-.428)
	var ready := Basis.from_euler(Vector3(-.28 - .19*pace + .037*wave,.23 + .51*pace,-.12))
	if not aiming:
		shoulder.y += .017*wave - .09*pace
	var scale_frame := View.WORLD_GRIP.basis
	if aiming and target.is_finite() and shoulder.distance_squared_to(target) > .001:
		var line := target - shoulder
		var rise := (scale_frame * (tip - butt)).y
		var pitch := asin(clampf(line.y/line.length(),-1.,1.)) - asin(clampf(rise/line.length(),-.95,.95))
		ready = Basis.from_euler(Vector3(pitch + .024*kick, atan2(-line.x,-line.z),0.))
	elif activity == &"supply":
		shoulder = Vector3(.20,1.09,.088)
		ready = Basis.from_euler(Vector3(-1.32,-.13,.14))
	elif loading:
		ready = Basis.from_euler(Vector3(.18,.37,-.63)*low)
		shoulder += Vector3(.024,-.091,.006)*low
	shoulder += ready.z*.019*kick
	var desired := Transform3D(ready*scale_frame,shoulder - ready*scale_frame*butt)
	# The stock moves around the hinge while the feet stay on the parapet.
	# During a reload leave the receiver supported, with the feed accessible.
	var seated := false
	if bipod and activity in [&"watch",&"fire",&"reload"]:
		var body := get_parent_node_3d()
		seated = body.global_position.distance_squared_to(_post) <= .25*.25
		if seated:
			# Keep the last barrel direction while changing the magazine.
			# Returning to neutral in one tick also teleported both boots.
			if aiming and target.is_finite():
				_rest_target = body.to_global(target)
			elif not loading and _rest_target.is_finite():
				var pivot := Rest._pivot(_post,_key == &"sniper")
				var direction := pivot.direction_to(_rest_target)
				_rest_target = pivot+direction.slerp(Vector3.BACK,.29*ease)*100.
			var mount_frame := Rest.frame(_post,_rest_target,_age,_kind)
			var axes := mount_frame.basis*scale_frame
			global_transform = Transform3D(axes,mount_frame.origin-axes*butt)
	if not seated:
		_rest_target = Vector3.INF
		if aiming and lift < 1.:
			# Raise the whole item with the hands. Interpolating the mesh
			# origin instead would send a long stock through the shoulder.
			var anchor := _grip_right if tool else butt
			if draw:
				var lowered := Basis(Vector3.RIGHT,-.72)*scale_frame
				transform = Transform3D(lowered,Vector3(.269,.894,-.145)-lowered*anchor)
			var seat := (transform*anchor).lerp(desired*anchor,lift)
			var axes := transform.basis.orthonormalized().slerp(ready,lift)*scale_frame
			transform = Transform3D(axes,seat-axes*anchor)
		else:
			transform = desired if aiming or tool else transform.interpolate_with(desired,ease)
	if bipod:
		bipod.on_rest(self,seated)
	frame = global_basis.orthonormalized()
	contact[1] = to_global(_grip_right)
	if tool:
		contact[0] = to_global(Vector3(-.042,-.067,-.25))
		return
	if _ammunition.enhanced and not (_magazine as MeshInstance3D).material_overlay:
		mark_load(_kind,_model)
	var press := 1.-smoothstep(.034,.12,_age)
	if not _settled or press != _pull:
		_pull = press
		pull(_pull)
	# Only local hardware is stationary after both the bolt stroke and
	# the sniper's hand return. World sockets still follow the weapon.
	var settled := not loading and _age >= (Catalog.SNIPER_RELEASE if _key == &"sniper" else .09)
	if not settled or not _settled:
		_action(progress)
		if clearing:
			_clear_action(View.jam_stroke(phase, feed_fault.severity))
	_settled = settled
	var left := _support.global_position
	if _key == &"lmg":
		left = left.lerp(_feed_cover.to_global(Vector3(.17,.019,.02)),cover_grasp)
		left = left.lerp(_belt.global_position,feed_grasp)
	elif _key == &"sniper":
		var right: Vector3 = contact[1]
		contact[1] = right.lerp(_bolt.to_global(_bolt_grip),right_bolt)
	contact[0] = left
