extends "res://tests/ads_recoil.gd"
# --fixed-fps 60 --script tests/wall_approach.gd -- --automated --settings-file PATH [--capture-dir DIR] [--wide]

const SITE := Vector3(0.,40.,40.)
const START := SITE+Vector3(0.,.02,3.8)

var _closest := Vector2(INF,INF)
var _shown := true
var _aimed_at_wall := false
var _outside := INF
var _mesh: MeshInstance3D


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var settings := args.find("--settings-file")
	if "--automated" not in args or settings < 0 or settings+1 >= args.size():
		quit(2)
		return
	AsterSettings.config_path = args[settings+1]
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
		RenderingServer.render_loop_enabled = false
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	# A level test platform above the match. The near face is exactly z=SITE.z.
	_slab(Vector3(20.,.2,12.),Vector3(0.,-.1,4.),Color("#645647"))
	_slab(Vector3(20.,4.,.2),Vector3(0.,2.,-.1),Color("#807469"))
	for i in range(-9,10):
		AsterArt.box(game,Vector3(.034,4.,.004),SITE+Vector3(i,2.,.002),Color("#433e37"))
	await _frames(8)
	if "--corner-only" not in args:
		await _passes()
	await _tight_turn()
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("WALL APPROACH checks=",checks," failures=",failures)
	quit(int(failures > 0 or checks < (3 if "--corner-only" in args else 400)))


func _passes() -> void:
	for mode in [Mode.FIRST,Mode.FOLLOW]:
		for id in [Kind.RIFLE,Kind.LMG,Kind.SNIPER,Kind.SHOTGUN,Kind.LAUNCHER]:
			for ads in [false,true]:
				await _approach(id,mode,ads)


# Approach sideways, then face cover from closer than a normal stop.
func _tight_turn() -> void:
	for mode in [Mode.FIRST,Mode.FOLLOW,Mode.FREE]:
		player.global_position = SITE+Vector3(0.,.02,.45)
		player.velocity = Vector3.ZERO
		player.rotation = Vector3(0.,PI*.5,0.)
		player.eye.rotation = Vector3.ZERO
		player.weapons.issue(Kind.RIFLE)
		player.clear_aim()
		player.view.select(mode)
		await _frames(40)
		var clear := true
		for i in 30:
			player.rotation.y = PI*.5*(1.-(i+1)/30.)
			await physics_frame
			var tips := _tips()
			clear = clear and minf(tips.x,tips.y) >= 0.
		await _frames(8)
		var end := _tips()
		_check(clear and minf(end.x,end.y)>0. and player._weapon_slot.is_visible_in_tree(),"turn into wall %d"%mode)
		_capture("corner-%d"%mode)


func _slab(size: Vector3, offset: Vector3, tint: Color) -> void:
	AsterArt.collider(game,size,SITE+offset,AsterArt.SOLID)
	AsterArt.box(game,size,SITE+offset,tint)


func _approach(id: int, mode: int, ads: bool) -> void:
	var label := "%s-%s-%s" % [Catalog.IDS[id],"eye" if mode == Mode.FIRST else "follow","aim" if ads else "hip"]
	player.global_position = START
	player.velocity = Vector3.ZERO
	player.rotation = Vector3.ZERO
	player.eye.rotation = Vector3.ZERO
	player.weapons.issue(id)
	player.weapons.fill_for_test()
	player.clear_aim()
	player.view.select(mode)
	player._set_stance(false)
	# The launcher Tube is a marker after assembly. Track its longest
	# visible mesh rather than assuming a particular imported hierarchy.
	var holder := player._rifle_visual if id == Kind.RIFLE else player.weapon_view._model
	_mesh = null
	for part: MeshInstance3D in holder.find_children("*","MeshInstance3D",true,false):
		if part.visible and part.mesh and (_mesh == null or part.get_aabb().size.length() > _mesh.get_aabb().size.length()):
			_mesh = part
	_check(_mesh != null, label+" weapon mesh")
	if ads:
		Input.action_press(&"aim")
	await _frames(40)
	_check(player.is_on_floor() and player.view.third == (mode==Mode.FOLLOW),label+" start")
	_closest = Vector2(INF,INF)
	_shown = true
	_aimed_at_wall = ads
	var rest := player._weapon_slot.transform
	_outside = INF
	var extension := _tips()
	var reach := START.z-SITE.z-minf(extension.x,extension.y)
	Input.action_press(&"forward")
	if not ads:
		Input.action_press(&"sprint")
	await _watch(58)
	var stop := player.global_position
	await _watch(16)
	_check(stop.z-SITE.z > player.BODY_RADIUS and stop.z-SITE.z < reach+.65,label+" approaches to weapon distance")
	_check(absf(stop.z-player.global_position.z)<.06,label+" no creep under forward input")
	Input.action_release(&"forward")
	Input.action_release(&"sprint")
	await _watch(26)
	_check_hold(rest,label)
	_capture(label+"-stop")

	# Toggle ADS while already at the closest distance. Preserve the same
	# cover throughout the transition and return to the original hold.
	_aimed_at_wall = not ads
	if ads:
		Input.action_release(&"aim")
	else:
		Input.action_press(&"aim")
	await _watch(30)
	_check(_ready_sight(),label+" change aim at wall")
	_aimed_at_wall = ads
	if ads:
		Input.action_press(&"aim")
	else:
		Input.action_release(&"aim")
	await _watch(28)
	_check_hold(rest,label+" restored")

	var before_slide := player.global_position
	Input.action_press(&"forward")
	Input.action_press(&"right")
	await _watch(32)
	Input.action_release(&"right")
	Input.action_release(&"forward")
	await _watch(16)
	var slide := player.global_position-before_slide
	_check(slide.x > .8 and absf(slide.z) < .35,label+" diagonal input slides along cover")
	_check_hold(rest,label+" side")
	var yaw := player.rotation.y
	# Match the controller's reduced angular sensitivity through the SV-12.
	var sensitivity: float = player.sensitivity*lerpf(1.,game.balance.aim_sensitivity_factor,player.aim_amount)
	if id == Kind.SNIPER and mode == Mode.FIRST:
		sensitivity = player.sensitivity*tan(deg_to_rad(player.eye.fov*.5))/tan(deg_to_rad(player.EYE_FOV*.5))
	var turn := .035/sensitivity
	for tick in 14:
		player.look(Vector2(turn,0.))
		await _watch(1)
	_check(absf(angle_difference(yaw,player.rotation.y)) > .1,label+" turn away while close")
	_capture(label+"-turn")
	for tick in 14:
		player.look(Vector2(-turn,0.))
		await _watch(1)
	_check(absf(angle_difference(yaw,player.rotation.y)) < .09,label+" turn back")
	var near := player.global_position
	Input.action_press(&"back")
	await _watch(24)
	Input.action_release(&"back")
	await _watch(26)
	_check(player.global_position.z-near.z > 1.,label+" retreat")
	_check_hold(rest,label+" open")
	_check(_shown,label+" weapon or authored optic remains visible")
	_check(_outside > player.BODY_RADIUS,label+" body clear")
	_check(_closest.x >= 0. and _closest.y >= 0.,label+" visual and firing muzzles never cross wall")
	print("WALL ",label," stop=",stop.z-SITE.z," reach=",reach," min visual/firing=",_closest," slide=",slide)
	Input.action_release(&"aim")
	await _frames(24)


func _ready_sight() -> bool:
	return player.aim_amount > .99 if _aimed_at_wall else player.aim_amount < .01


func _check_hold(rest: Transform3D, label: String) -> void:
	var pose := player._weapon_slot.transform
	_check(_ready_sight() and not player.bipod.active,label+" free hold")
	# Compare the settled slot in carry space. Head bob, the weapon's
	# physical length and the F1/F2 presentation scales are independent.
	_check(pose.origin.z-rest.origin.z < .065 and pose.origin.distance_to(rest.origin)<.095
		and pose.basis.get_rotation_quaternion().angle_to(rest.basis.get_rotation_quaternion()) < .12,label+" no tuck")


# Match the weapon-specific firing paths. F1 uses the unscaled ballistic
# frame while the visible muzzle is carried by the smaller view model.
func _tips() -> Vector2:
	var point := player.weapon_view.muzzle()
	if player.weapons.primary == Kind.RIFLE:
		point = player._rifle.transform * player._rifle_visual.transform * player._carbine.muzzle_offset.transform * player.MUZZLE
	var visible := player._weapon_slot.to_global(point)
	var launch := player.firing_transform() * point
	return Vector2(visible.z-SITE.z,launch.z-SITE.z)


func _watch(count: int) -> void:
	for tick in count:
		await physics_frame
		var tips := _tips()
		_outside = minf(_outside,player.global_position.z-SITE.z)
		_closest = Vector2(minf(_closest.x,tips.x),minf(_closest.y,tips.y))
		# The sniper, reflex and compact sight deliberately replace the gun
		# with a lens in F1. Check what the active camera actually displays.
		var camera := root.get_camera_3d()
		var mesh_shown := _mesh.is_visible_in_tree() and (camera.cull_mask & _mesh.layers) != 0
		var lens_shown: bool = game.hud._optic.is_visible_in_tree() and camera == player.eye
		_shown = _shown and player._weapon_slot.is_visible_in_tree() and (mesh_shown or lens_shown)
