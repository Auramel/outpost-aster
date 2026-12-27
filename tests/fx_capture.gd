extends SceneTree
# Same timeline for old and current PCK. No FPS is inferred from this run.
const GAME = preload("res://scenes/outpost.tscn")
const Rank = AsterRifleTuning.Path
# Count real damage callbacks independently of how many contacts share a tick.
class MeteredBug extends AsterBug:
	var contacts := 0
	var rifle_hits := 0

	func damage(amount: float, hit := Vector3.INF, normal := Vector3.UP, penetration := 0.0,
			organ_index := -1, area_damage := false, source: Node3D = null, surface: MeshInstance3D = null) -> bool:
		if not area_damage:
			contacts += 1
			if source is AsterPlayer:
				rifle_hits += 1
		return super.damage(amount, hit, normal, penetration, organ_index, area_damage, source, surface)

var game: Node
var player: AsterPlayer
var gun: AsterTurret
var bug: MeteredBug
var view: Camera3D
var dest := ""
var args := OS.get_cmdline_user_args()
var hp_last := 0.0
var hp_start := 0.0
var spent := 0
var failed := false
var requested_size: Vector2i

func _initialize() -> void:
	_run.call_deferred()

func _wait(count: int) -> void:
	for i in count:
		await physics_frame
		if bug != null and bug.hp < hp_last:
			hp_last = bug.hp

func _snap(label: String) -> void:
	if dest.is_empty():
		return
	await process_frame
	RenderingServer.force_draw()
	var img := root.get_texture().get_image()
	if img == null or img.get_size() != requested_size or img.save_jpg(dest.path_join(label + ".jpg"),.96) != OK:
		failed = true
		return
	print("FX CAPTURE ",label," ",img.get_size()," rounds=",player.magazine," T1=",gun.shots_fired," flash=",player._gun_flash.visible)

func _test(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL ",label)
	else:
		print("PASS ",label)

func _run() -> void:
	var size := Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
	if "--capture-dir" in args:
		dest = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(dest)
		await create_timer(.8).timeout
		await AsterDisplay.apply(root, AsterDisplay.Mode.BORDERLESS if size.x > 1920 else AsterDisplay.Mode.WINDOWED, size)
		await create_timer(.4).timeout
		requested_size = size
		root.content_scale_size = size
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		await process_frame
		print("FX framebuffer ",root.get_texture().get_size(), " window ",root.size)
		RenderingServer.render_loop_enabled = false
	seed(723)
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	AsterSettings.graphics_overrides = AsterGraphics.valid_overrides({&"scale":100})
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.first_storm_delay = Vector2(9999,9999)
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.set_process_unhandled_input(false)
	for action in [&"forward",&"left",&"back",&"right",&"aim",&"fire",&"jump",&"sprint"]:
		InputMap.action_erase_events(action)
	player = game.player
	gun = game.turrets[0]
	var pos := gun.global_position
	print("FX platform ",pos," facing ",gun.facing)
	player.global_position = pos - gun.facing*1.60 + Vector3(1.05,.05,0)
	player.rotation.y = PI + .25
	player.eye.rotation.x = -.025
	game.daylight.set_clock(75.0,true)
	if "--no-particles" in args:
		game.effects.hide()
		game.dust.hide()
		game.bug_fx.hide()
		game.ballistics.hide()
	await _wait(24)
	var tuning := player.rifle_tuning
	seed(723)
	var first := player.magazine
	player.fire_rifle()
	await _snap("01-hip")
	await _wait(1)
	await _snap("02-eject")
	await _wait(5)
	await _snap("03-release")
	await _wait(12)
	_test(first == player.magazine+1,"single")
	for level in [0,3,5]:
		if "enhanced" in tuning:
			# Preserve the comparison timeline across archived and current packs.
			tuning.set("enhanced", level == 5)
		else:
			for path in [Rank.ACCURACY,Rank.DAMAGE]:
				while tuning.upgrade_level(path) < mini(level, tuning.level_cap(path)):
					if not tuning.apply_upgrade(path):
						failed = true
						break
		Input.action_press("aim")
		await _wait(22)
		player.fire_rifle()
		await _snap("04-ads"+str(level))
		Input.action_release("aim")
		await _wait(24)
	game.daylight.set_clock(384.,true)
	Input.action_press("fire")
	await _wait(210)
	await _snap("05-burst")
	await _wait(20)
	await _snap("06-burst")
	Input.action_release("fire")
	await _wait(13)
	await _snap("07-tail")
	spent = first-player.magazine
	_test(spent > 25,"long burst")
	player.reload_rifle()
	# Keep the same total window for archived packs and sample the magazine pull.
	var pull_ticks := ceili(.4 * player._reload_duration * Engine.physics_ticks_per_second)
	await _wait(pull_ticks)
	await _snap("08-reload")
	await _wait(maxi(215 - pull_ticks, ceili(player.reload_left * Engine.physics_ticks_per_second) + 2))
	player.set_tool(2)
	await _snap("09-tool")
	await _wait(360)
	player.set_tool(1)
	await _wait(22)
	await _snap("10-cold")
	_test(not player._gun_flash.visible and player.reload_left == 0.0,"release and reload")
	# Place a real solid occluder across the muzzle for one close-cover check.
	var block := StaticBody3D.new()
	block.collision_layer = AsterPlayer.WEAPON_COVER
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.7,1.3,.09)
	shape.shape = box
	block.add_child(shape)
	var surface := MeshInstance3D.new()
	var panel := BoxMesh.new()
	panel.size = box.size
	surface.mesh = panel
	block.add_child(surface)
	player.set_physics_process(false) # cover intrudes between pose update and shot
	game.add_child(block)
	block.global_transform = player.eye.global_transform.translated(-player.eye.global_basis.z*.46)
	await _wait(2)
	player.fire_rifle()
	_test(not player._gun_flash.visible,"covered muzzle")
	await _snap("11-cover")
	block.queue_free()
	player.set_physics_process(true)
	await _wait(15)
	var target := pos + gun.facing*25.
	target.y = AsterTerrain.surface_height(target.x,target.z)+.06
	bug = MeteredBug.new()
	game.add_child(bug)
	bug.global_position = target
	bug.setup(game, AsterBug.Kind.GROUND, Vector2.ZERO)
	game.assault.enemies.append(bug)
	bug.set_physics_process(false)
	bug.hp = 100000.
	hp_last = bug.hp
	hp_start = bug.hp
	# The logic-only pair additionally fires the player's weapon at this target.
	if dest.is_empty():
		var remaining := player.magazine
		var direction := (bug.hit_point() - player.eye.global_position).normalized()
		player.rotation.y = atan2(-direction.x, -direction.z)
		player.eye.rotation.x = asin(direction.y)
		Input.action_press("fire")
		await _wait(65)
		Input.action_release("fire")
		spent += remaining - player.magazine
		_test(bug.rifle_hits > 0, "rifle impact")
	view = Camera3D.new()
	game.add_child(view)
	view.fov = 58.
	view.cull_mask &= ~AsterModels.VIEWMODEL_LAYER
	view.make_current()
	game.daylight.set_clock(76.,true)
	await _wait(2)
	for i in 90:
		if gun.shots_fired > 0: break
		await _wait(1)
	_test(gun.shots_fired>0,"live thresher")
	_camera(1)
	await _snap("12-right")
	await _wait(1)
	await _snap("13-cycle")
	if "--inspect-box" in args and not dest.is_empty():
		# An additional inspection with its own timeline, outside the paired run.
		var ammo_box := gun._head.to_global(Vector3(0, -.076, .61))
		view.global_position = ammo_box + gun._head.global_basis * Vector3(.085, .12, .32)
		view.look_at(ammo_box)
		view.reset_physics_interpolation()
		await _wait(3)
		await _snap("13-feed")
		var fired := gun.shots_fired
		for tick in 14:
			await _wait(1)
			if gun.shots_fired > fired:
				break
		await _snap("13-feed-moving")
	_camera(-1)
	await _wait(4)
	await _snap("14-left")
	game.daylight.set_clock(384.,true)
	gun.tuning.apply_upgrade(AsterTurretTuning.Path.SPECIAL_AMMO)
	_test(gun.tuning.payload()==AsterTurretTuning.Payload.INCENDIARY, "incendiary")
	for path in [0,1,2,3]:
		for rank in range(gun.tuning.level_cap(path)):
			gun.tuning.apply_upgrade(path)
	await _wait(145)
	var prior := gun.shots_fired
	var yaw_before := gun._head.rotation.y
	bug.global_position.x -= .85
	gun.target = bug
	gun._search = 1.0
	for tick in 50:
		await _wait(1)
		if gun.shots_fired > prior: break
	_test(gun.shots_fired>prior and absf(angle_difference(yaw_before,gun._head.rotation.y)) > .01, "rotating shot")
	_camera(-1)
	await _snap("15-incendiary")
	_camera(0)
	await _snap("16-front")
	_camera(1)
	await _wait(2)
	await _snap("17-hot")
	game.daylight._storm_wait = 0.0
	await _wait(330)
	_camera(1)
	_test(game.daylight.storm_strength > .5, "in storm")
	await _snap("18-storm")
	gun.rounds = 0
	gun.has_box = false
	await _wait(5)
	await _snap("19-empty")
	var before_reload := gun.shots_fired
	var loaded := gun.start_drone_reload(gun.capacity())
	await _wait(580)
	_test(loaded==gun.capacity() and gun.has_box and gun.rounds>0 and gun.shots_fired>before_reload,"drone reload")
	await _snap("20-refill")
	var ammunition := gun.rounds
	var shots := gun.shots_fired
	gun.damage(gun.max_hp*3,INF)
	await _wait(5)
	await _snap("21-destroy")
	_test(gun.hp<=0 and bug.contacts>0,"damage and impact")
	print("FX COMBAT ",JSON.stringify([spent+1,shots,ammunition,bug.contacts,bug.rifle_hits,hp_start-hp_last,game.kills]))
	current_scene = null
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(20)
	quit(int(failed))

func _camera(side: int) -> void:
	var center := gun._carriage.global_position
	var offset := Vector3(side*2.35,.61,-.58 if side else -2.94)
	view.global_position = center + gun._carriage.global_basis*offset
	view.look_at(center - gun._carriage.global_basis.z*.40)
