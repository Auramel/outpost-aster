extends "res://tests/bipod_motion.gd"
# --fixed-fps 60 --script tests/garrison_view.gd -- --automated --no-garrison
# --settings-file <inside project> [--capture-dir <inside project> --wide]
# Deterministic poses at real work anchors, independently of native decisions.

const View := preload("res://scripts/garrison_view.gd")
const Rest := preload("res://scripts/garrison_rest.gd")
const Routes := preload("res://scripts/garrison_routes.gd")
const Close := preload("res://tests/match_teardown.gd")
const Station := preload("res://scripts/recon_station.gd")
const TICK := 1./60.
var _routes := Routes.new()
var _level: Dictionary
var _camera: Camera3D


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--settings-file" not in args or "--no-garrison" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		RenderingServer.render_loop_enabled = false
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	await _frames(8)
	game.hud.hide()
	_level = _routes.setup(game)
	Rest.install(game,_level.points,true)
	await physics_frame
	_camera = Camera3D.new()
	game.add_child(_camera)
	_camera.make_current()
	_camera.fov = 70.
	for slot in AsterBalance.GARRISON_MAX:
		await _post(slot)
	failures += await Close.finish(self,game)
	print("ASTER GARRISON VIEW checks=%d failures=%d" % [checks,failures])
	quit(int(failures > 0))


func _still(label: String) -> void:
	if output.is_empty():
		return
	# Flush the skin and child transforms once before drawing this pose.
	await process_frame
	_camera.make_current()
	RenderingServer.force_draw(false)
	_capture(label,false)


func _focus(body: CharacterBody3D, at: Vector3, distance := 1.) -> void:
	_frame_world(body.to_global(at*distance),body.to_global(Vector3(0.,1.02,-.26)))


func _frame_world(eye: Vector3, focus: Vector3) -> void:
	_camera.global_position = eye
	_camera.look_at(focus)
	_camera.force_update_transform()


func _check_rig(view: View, label: String) -> void:
	var skeleton := view.rig.skeleton
	var finite := true
	for index in skeleton.get_bone_count():
		finite = finite and skeleton.get_bone_global_pose(index).is_finite()
	_check(finite and skeleton.get_bone_count() == 59,label+" finite joints")
	var link: Transform3D = skeleton.get_bone_global_pose(skeleton.find_bone("LowerR"))
	var hand: Transform3D = skeleton.get_bone_global_pose(skeleton.find_bone("HandR"))
	var length: float = view.rig._rest.LowerR.origin.distance_to(view.rig._rest.HandR.origin)
	_check(absf(link.origin.distance_to(hand.origin)-length) < .001,label+" forearm length")


func _level_check(view: View, body: CharacterBody3D, label: String) -> void:
	var uniform: MeshInstance3D = view.rig.model.find_children("*","MeshInstance3D",true,false)[0]
	var mesh := uniform.mesh as ArrayMesh
	var surfaces := mesh.get_surface_count()
	_check(surfaces <= 29 and surfaces >= 24,label+" merged surfaces")
	_check(uniform.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,label+" shadow caster")
	var variants := -1
	if DisplayServer.get_name() != "headless":
		variants = 0
		for surface: Dictionary in mesh.get("_surfaces"):
			var levels: Array = surface.get("lods",[])
			variants += levels.size() >> 1
		_check(variants > 0,label+" imported LOD streams")
	_focus(body,Vector3(.58,.65,-1.),20.)
	_camera.fov = 70.
	var far := view._interval()
	var ordinary := view.pixels
	_camera.fov = 12.
	var zoom := view._interval()
	_check(zoom <= far and view.pixels > ordinary*3.,label+" optical projection")
	_camera.fov = 70.
	print("GARRISON VIEW ",label," surfaces=",surfaces," variants=",str(variants) if variants >= 0 else "unread-headless"," projected=",ordinary)


func _monitors() -> void:
	if output.is_empty():
		return
	# Physics is paused for poses. Use the same viewer filter, visibility
	# test and round-robin update as a visitor entering the command room.
	var station: Station = game.recon.station
	var before := station.frames
	var rack := station.global_position
	_frame_world(rack+Vector3.RIGHT*2.15,rack)
	for i in station.previews.size():
		station.tick(.16,_camera,false)
		RenderingServer.force_draw(false)
	_check(station.frames-before == station.previews.size(),"surveillance views refreshed")


func _approach(view: View, body: Routes.Soldier, at: Vector3) -> void:
	body.global_position = _level.points[166]
	body.look_at(at)
	_frame_world(at+Vector3(-1.97,1.34,.08),at+Vector3(-.25,.84,-.14))
	var clear := true
	var speed: float = game.balance.player_speed*.84
	for i in 90:
		await physics_frame
		_routes.move(body,at,speed,TICK)
		view.tick(TICK,&"walk",at,speed,i*TICK)
		if body.global_position.z > 7.88:
			clear = clear and view.rig.model.global_position.x < 14.53
		if AsterArt.horizontal(body.global_position-at).length() < .22:
			break
	_check(AsterArt.horizontal(body.global_position-at).length() < .22,"13 reaches terminal from lane")
	_check(clear and view.rig.model.global_position.x < 14.53,"13 avoids chair back")
	await _still("post-13-approach")


func _uniform(view: View, label: String) -> void:
	var figure: MeshInstance3D = view.rig.model.find_children("*","MeshInstance3D",true,false)[0]
	var seen := 0
	for i in figure.mesh.get_surface_count():
		var base := figure.mesh.surface_get_material(i)
		var worn := figure.get_active_material(i) as StandardMaterial3D
		if base.resource_name in ["OA_shell_camo","sand","sand_dark","OA_ivory"]:
			_check(worn and worn.albedo_color.v < .63 and worn.albedo_color.r > worn.albedo_color.b,label+" earth finish "+base.resource_name)
			seen += 1
		if base.resource_name == "OA_red":
			_check(worn == base and worn.albedo_color.r > .7,label+" original red cross")
			seen += 1
	_check(seen == 5,label+" all medical panels")


func _braced(view: View, body: CharacterBody3D, slot: int, label: String) -> void:
	var rest := view.weapon.bipod
	var center: Vector3 = _level.points[slot]
	var feet := PackedVector3Array()
	var joint := rest.root.global_position
	for pad in rest._shoes:
		feet.append(pad.global_position)
		var at := pad.global_position
		var hit := AsterArt.ray(body.get_world_3d(),at+Vector3.UP*.1,at+Vector3.DOWN*.06,AsterArt.SOLID)
		_check(not hit.is_empty() and absf(hit.position.y+Rest.Bipod.PAD-at.y)<.001,label+" physical contact")
		_check(absf(at.y-center.y-Rest.TOP-Rest.Bipod.PAD)<.001,label+" deck height")
	for offset: Vector3 in [Vector3(-20.,-8.,40.),Vector3(20.,6.,40.)]:
		var aim := center+offset
		for i in 12:
			view.tick(TICK,&"fire",aim,0.,0.)
		_check(rest.root.global_position.distance_to(joint)<.001,label+" pivot remains seated")
		for i in 2:
			_check(rest._shoes[i].global_position.distance_to(feet[i])<.001,label+" no pad drift")
		var muzzle := view.muzzle()
		_check(muzzle.direction_to(aim).dot(-view.weapon.frame.z)>.99999,label+" actual bore tracks target")
		_check(AsterArt.ray(body.get_world_3d(),muzzle,muzzle-view.weapon.frame.z*1.6,AsterArt.SOLID).is_empty(),label+" clear parapet")
		var kind := Catalog.IDS.find(view.weapon._key)
		var frame := Rest.frame(center,aim,view.weapon._age,kind)
		_check((frame*(View.Weapon.View.WORLD_GRIP.basis*(view.weapon.tip-view.weapon.butt))).distance_to(muzzle)<.001,label+" sight and simulation agree")


func _post(slot: int) -> void:
	var label := "post-%02d" % slot
	var at: Vector3 = _level.points[slot]
	var target: Vector3 = _level.looks[slot]
	var body := _routes.create_body(game,at)
	body.look_at(Vector3(target.x,at.y,target.z))
	var view := View.new()
	view.setup(game,body,slot)
	_check(body.find_children("*","Light3D",true,false).is_empty(),label+" no private emitters")
	_check(body.find_children("*","Camera3D",true,false).is_empty(),label+" no view camera")
	if slot in [2,8,9,10]:
		_level_check(view,body,label)
	match slot:
		7:
			_focus(body,Vector3(-1.32,1.58,-.97))
		8:
			_frame_world(at+Vector3(-.51,1.29,1.58),at+Vector3(.34,.72,0.))
		9:
			_frame_world(Vector3(-6.96,8.5,-8.11),at+Vector3.UP*.94)
		10:
			_monitors()
			_frame_world(Vector3(14.02,17.59,2.38),at+Vector3(-.29,1.12,0.))
		12,13,14:
			if slot == 13:
				await _approach(view,body,at)
			var side := -1. if slot == 13 else 1.
			_frame_world(at+Vector3(1.6*side,1.14,.08),at+Vector3(0.,.66,.3))
		18:
			_frame_world(Vector3(-6.95,8.51,-12.20),at+Vector3.UP*.94)
		_:
			_focus(body,Vector3(1.71,1.51,.49))
	# Keep exact hand samples even in a tiny offscreen test viewport.
	if DisplayServer.get_name() == "headless":
		_camera.fov = 4.
	var activity := &"work" if not view.weapon else (&"gun" if slot < 2 else &"fire")
	for i in (84 if slot == 13 else 32):
		if slot == 13:
			var dir := target-body.global_position
			body.rotation.y = rotate_toward(body.rotation.y,atan2(-dir.x,-dir.z),7.*TICK)
		view.tick(TICK,activity,target,0.,i*TICK)
		if slot == 13 and i == 36:
			await _still(label+"-sit")
	if slot in [12,13,14]:
		var skeleton := view.rig.skeleton
		var pelvis := skeleton.to_global(skeleton.get_bone_global_pose(view.rig._bones.Pelvis).origin)
		var seat := Vector3([16.64,14.958,18.322][slot-12],16.623,8.246)
		_check(pelvis.distance_to(seat) < .035,label+" pelvis over cushion")
		for suffix in ["L","R"]:
			var ankle := skeleton.to_global(skeleton.get_bone_global_pose(view.rig._bones["Foot"+suffix]).origin)
			_check(ankle.z > 8.53 and absf(ankle.y-16.31) < .045,label+" feet below desk "+suffix)
			var wrist := skeleton.to_global(skeleton.get_bone_global_pose(view.rig._bones["Hand"+suffix]).origin)
			_check(wrist.z > 8.58 and absf(wrist.y-16.84) < .085,label+" typing "+suffix)
	_check_rig(view,label)
	if slot in [9,18]:
		_uniform(view,label)
	await _still(label)
	if slot < 2:
		_check(view.muzzle().is_finite(),label+" emplacement muzzle")
		var gun: Node3D = player.emplacements[slot*3]
		_check(view.weapon.contact[1].distance_to(gun.gun.to_global(Vector3(.169,1.053,.906))) < .001,label+" receiver grip")
		body.global_position = _level.points[Routes.FIX+slot]
		var service: Vector3 = _level.looks[Routes.FIX+slot]
		body.look_at(Vector3(service.x,body.global_position.y,service.z))
		_frame_world(body.to_global(Vector3(1.73,1.54,.35)),body.to_global(Vector3(0.,.95,-.60)))
		for i in 32:
			view.tick(TICK,&"repair",service,0.,i*TICK)
		await _still(label+"-repair")
		_check(view.muzzle().is_finite() and view.weapon.visible,label+" repair")
	elif view.weapon:
		var muzzle := view.muzzle()
		_check(muzzle.is_finite() and view.port().is_finite(),label+" weapon sockets")
		_check(view.weapon._model.get_node("Muzzle").global_position.distance_to(muzzle) < .001,label+" muzzle follows mesh")
		_check(muzzle.direction_to(target).dot(-view.weapon.global_basis.z.normalized()) > .999,label+" bore direction")
		view.fire()
		view.tick(TICK,&"fire",target,0.,.03)
		if slot in Rest.STATIONS:
			var motion := muzzle.distance_to(view.muzzle())
			if slot == 2:
				_check(motion<.0001,label+" SV-12 stays zeroed")
			else:
				_check(motion>.0002,label+" M-75 pivot recoil")
			_braced(view,body,slot,label)
		else:
			_check(muzzle.distance_to(view.muzzle()) > .004,label+" recoil")
		var magazine := view.weapon._magazine
		var kind := Catalog.IDS.find(view.weapon._key)
		_check(kind >= 0 and view.weapon._ammunition == player.weapons.tunings[kind],label+" tuning source")
		if kind == Kind.LMG:
			_check(view.weapon._belt != null and view.weapon._belt.get_parent() == magazine,label+" belt in box")
		for i in range(1,121):
			view.tick(TICK,&"reload",target,0.,i/120.)
			if i == 60:
				_check(magazine.position.length() > .055,label+" physical exchange")
				if kind == Kind.LMG:
					_check(view.weapon._feed_cover.rotation.z > 1.,label+" open receiver")
					_check(view.weapon._belt.global_position.distance_to(magazine.to_global(view.weapon._feed_rest)) < .001,label+" belt on box")
				await _still(label+"-reload")
		_check(magazine.position.length() < .001,label+" seated magazine")
		if slot in Rest.STATIONS:
			_check(view.weapon.bipod.root.visible,label+" reload on bipod")
			view.tick(TICK,&"walk",target,1.3,0.)
			_check(not view.weapon.bipod.root.visible,label+" fold on departure")
	elif slot == 8:
		var center := view.crate.to_global(view.crate.get_aabb().get_center())
		_check(center.distance_to(target+Vector3.UP*View.CRATE.y*.5) < .002,label+" shelf contact")
		_check(absf(target.y-7.473) < .002,label+" lower steel platform")
		for i in range(32,240):
			view.tick(TICK,&"work",target,0.,i*TICK)
		for i in 15:
			body.global_position += Vector3.FORWARD*.02
			view.tick(TICK,&"carry",target,1.2,i*TICK)
		_focus(body,Vector3(1.58,1.41,.4))
		var carried := body.to_local(view.crate.to_global(view.crate.get_aabb().get_center()))
		_check(carried.distance_to(Vector3(0.,1.011,-.437)) < .04,label+" cargo follows")
		await _still(label+"-carry")
		var before := view.crate.global_position
		for i in 15:
			body.global_position += Vector3.FORWARD*.02
			view.tick(TICK,&"walk",target,1.2,i*TICK)
		view.tick(TICK,&"shelter",target,0.,0.)
		var sheltered := body.to_local(view.crate.to_global(view.crate.get_aabb().get_center()))
		_check(sheltered.distance_to(carried) < .05 and view.crate.global_position.distance_to(before) > .25,label+" shelter with cargo")
		await _still(label+"-shelter")
		var rack: Vector3 = _level.looks[119]
		body.global_position = _level.points[119]
		_frame_world(body.global_position+Vector3(-.51,1.29,1.58),body.global_position+Vector3(.34,.72,0.))
		view.tick(TICK,&"carry",rack,1.2,0.)
		for i in 65:
			view.tick(TICK,&"work",rack,0.,i*TICK)
		var placed := view.crate.to_global(view.crate.get_aabb().get_center())
		_check(placed.distance_to(rack+Vector3.UP*View.CRATE.y*.5) < .002,label+" unload at second shelf")
		await _still(label+"-unload")
		view.tick(TICK,&"shelter",rack,0.,0.)
		body.global_position = at
		view.tick(TICK,&"carry",target,1.2,0.)
		view.tick(TICK,&"work",target,0.,0.)
		_check(placed.distance_to(view.crate.to_global(view.crate.get_aabb().get_center())) < .002,label+" no remote pickup")
	if slot == 9:
		body.global_position = _level.points[80]
		body.look_at(Vector3(_level.looks[80].x,body.global_position.y,_level.looks[80].z))
		var bed: Vector3 = _level.beds[0]
		_frame_world(bed+Vector3(1.48,1.10,-.62),bed+Vector3(-.16,.35,.32))
		var patient := _routes.create_body(game,_level.points[60])
		patient.rotation.y = -PI*.5
		var resting := View.new()
		resting.setup(game,patient,3)
		for i in 90:
			resting.tick(TICK,&"bed",bed,0.,i*TICK)
		for i in 45:
			view.tick(TICK,&"heal",_level.looks[80],0.,i*TICK)
		_check_rig(view,label+" treatment")
		await _still(label+"-treatment")
		patient.free()
	if slot == 3:
		var bed: Vector3 = _level.beds[0]
		body.global_position = _level.points[60]
		body.rotation.y = -PI*.5
		_frame_world(bed+Vector3(.58,1.25,-.92),bed+Vector3.UP*.16)
		for i in 90:
			view.tick(TICK,&"bed",bed,0.,i*TICK)
		var hips := view.rig.skeleton.to_global(view.rig.skeleton.get_bone_global_pose(view.rig._bones.Pelvis).origin)
		_check(hips.distance_to(bed+Vector3.UP*.157) < .04,label+" centre of bed")
		_check(not view.weapon.visible,label+" arms stowed")
		await _still(label+"-bed")
		for i in 70:
			view.tick(TICK,&"watch",target,0.,i*TICK)
		_check(view.rig.model.position.length() < .01,label+" released bed")
	view.tick(TICK,&"dead",target,0.,1.)
	_check_rig(view,label+" release")
	body.free()
