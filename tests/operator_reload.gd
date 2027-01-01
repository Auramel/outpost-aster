extends "res://tests/operator_fit.gd"

# --headless --fixed-fps 60 --script tests/operator_reload.gd -- --automated --settings-file FILE
# In addition to isolated contact poses, follow each physics tick of an actual
# last shot and a retained reload. Never edit the timer or the pose under test.
# Limits are degrees, degrees per tick and millimetres per tick at 60 Hz.
const LIMITS := {"bend":75., "turn":15., "wrist":60., "elbow":80.}
const MAX_DRIFT_MM := 3.

var _completed := 0


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var profile := args.find("--settings-file")+1
	if Engine.physics_ticks_per_second != 60 or not "--automated" in args or profile <= 0 or profile >= args.size():
		quit(2)
		return
	AsterSettings.config_path = args[profile]
	Controls.install(Controls.DEFAULTS)
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	if not is_instance_valid(player):
		quit(2)
		return
	await _frames(8)
	var option := args.find("--reload-weapon")
	var filter := args[option+1] if option >= 0 and option+1 < args.size() else ""
	var count := 0
	var expected := 0
	for id in [Kind.LAUNCHER,Kind.RIFLE,Kind.LMG,Kind.SNIPER,Kind.SHOTGUN]:
		if not filter.is_empty() and filter != Catalog.IDS[id]:
			continue
		count += 1
		expected += 2 if id == Kind.LAUNCHER else 4
		for mode in [Mode.FIRST,Mode.FOLLOW]:
			await _sample(id,mode,false)
			if id != Kind.LAUNCHER:
				await _sample(id,mode,true)
	_check(count == (5 if filter.is_empty() else 1), "selected reloads "+filter)
	_check(_completed == expected, "completed all %d reloads" % expected)
	current_scene = null
	game.free()
	for i in 8:
		await process_frame
		OS.delay_msec(15)
	print("OPERATOR RELOAD checks=",checks," failures=",failures)
	quit(int(failures > 0))


func _sample(id: int, mode: int, retained: bool) -> void:
	await _ready_at(id,mode,TERRACE)
	var label := "%s %s %s" % [Catalog.IDS[id],"F1" if mode == Mode.FIRST else "F2","retain" if retained else "empty"]
	_check(player.view.third == (mode == Mode.FOLLOW), label+" camera")
	var empty := not retained
	var rig: Skeleton3D = player.view.body.skeleton
	var wrist := rig.find_bone("HandL")
	var v := player.weapon_view
	var transfer = player.motion.transfer
	var prior := Vector3.ZERO
	var last := INF
	var last_belt := Vector3.ZERO
	var rest := Vector3.ZERO
	if id==Kind.LMG:
		rest = v.feed.lead.position
	var last_round := -INF
	var travel := 0.
	var fall := 0
	var peak := 0.
	var loaded := false
	var capacity := player.magazine_capacity()
	var before := player.reserve
	var rounds := capacity-1 if retained else 0
	player.magazine = rounds if retained else 1
	if retained:
		player.reload_rifle()
	else:
		player.fire_rifle()
	_check(player.reload_left > 0. and player.magazine == rounds, label+" starts")
	var peaks := {}
	var last_pose := {}
	_motion(last_pose,peaks,0.,0)
	var ticks := 0
	var deadline := ceili(player._reload_duration * Engine.physics_ticks_per_second) + 1
	if id == Kind.LMG:
		_check(deadline == (541 if retained else 663) and is_equal_approx(player._reload_duration, player.motion._reload.length),
			label+" uses the complete 30 Hz take")
	while ticks < deadline and player.reload_left > 0.:
		await physics_frame
		ticks += 1
		var t := 1. - player.reload_left/player._reload_duration
		_motion(last_pose,peaks,t,ticks)
		if not player.motion.loading:
			continue
		var frame: float = player.motion._time/player.motion._clip.step
		var hand := rig.to_global(rig.get_bone_global_pose(wrist).origin)
		if id==Kind.LAUNCHER:
			var offset: Vector3 = v._rocket.position-v._mouth
			if frame>=53. and frame<89.:
				_check(is_zero_approx(offset.y) and is_zero_approx(offset.z),label+" axis")
				_check(offset.x>last_round and v._rocket.visible,label+" uninterrupted stroke")
				_check(v._model.to_local(hand).x<v._mouth.x,label+" wrist outside")
				last_round = offset.x
			if frame>=89.:
				loaded = offset.x>=.145 and not v._rocket.visible
			continue
		if transfer.active:
			_check(transfer.outgoing!=transfer._spare,label+" distinct magazines")
			if transfer.outgoing.visible:
				_check(transfer.outgoing.global_position.y<last,label+" falling")
				last = transfer.outgoing.global_position.y
				fall += 1
			if transfer._spare.visible:
				loaded = true
			elif loaded:
				_check(false,label+" spare missing")
		if id==Kind.SNIPER and transfer.blend(0)>.9:
			peak = maxf(peak,prior.distance_to(hand))
		prior = hand
		if id==Kind.LMG:
			if not transfer.active:
				_check(v._belt.visible!=empty,label+" original strip")
				continue
			_check(transfer.outgoing.get_node("Belt").visible!=empty,label+" spent strip")
			if not loaded:
				continue
			_check(v._belt.visible and v._belt.get_parent()==v._magazine,label+" attached strip")
			_check(v._belt.get_child_count()==24,label+" articulated links")
			var tip: Vector3 = v.feed.lead.position
			if last_belt!=Vector3.ZERO:
				_check(last_belt.distance_to(tip)<.032,label+" strip continuity")
			travel = maxf(travel,tip.y-rest.y)
			last_belt = tip
			var prev: Node3D = v._belt.get_node("bullet_1")
			for j in range(2,13):
				var link: Node3D = v._belt.get_node("bullet_"+str(j))
				_check(prev.position.distance_to(link.position)<.026,label+" linked rounds")
				prev = link
			var stage := frame if not empty else frame-25.
			if stage>=166. and stage<=175.:
				_check(v._feed_cover.rotation.z>1.,label+" open lid")
				var digit := rig.to_global(rig.get_bone_global_pose(rig.find_bone("TipThumbR")).origin)
				_check(v.feed.lead.to_local(digit).length()<.064,label+" thumb on lead")
			if stage>=199.:
				_check(tip.distance_to(rest)<.016,label+" seated before closing")
	if id!=Kind.LAUNCHER:
		_check(fall>8 and not transfer.active,label+" release")
	if id==Kind.LMG:
		_check(travel>.058 and last_belt.distance_to(rest)<.001,label+" feed")
	if id==Kind.SNIPER:
		_check(peak<.05,label+" wrist speed")
	_check(loaded and player.magazine==capacity,label+" complete")
	print(label," falling frames ",fall," wrist peak ",peak," feed ",travel)
	_check(absf(ticks/60.-player._reload_duration) < .02 and player.reserve == before-(capacity-rounds), label+" ends once")
	for side in ["L","R"]:
		for stat in LIMITS:
			var key: String = stat+side
			var point: Vector2 = peaks.get(key,Vector2(INF,0.))
			var limit: float = LIMITS[stat]
			_check(point.x <= limit, label+" %s %.2f > %.2f at %.3f" % [key,point.x,limit,point.y])
	_completed += 1


func _motion(last: Dictionary, peaks: Dictionary, t: float, ticks: int) -> void:
	var body := player.view.body
	var m := body.skeleton
	for side: String in ["L","R"]:
		var hand := m.global_transform * m.get_bone_global_pose(body._bones["Hand"+side])
		var elbow := m.to_global(m.get_bone_global_pose(body._bones["Lower"+side]).origin)
		var digit := m.to_global(m.get_bone_global_pose(body._bones["Middle"+side]).origin)
		# Use the actual knuckle and joint positions, independent of bind axes.
		var bend := elbow.direction_to(hand.origin).angle_to(hand.origin.direction_to(digit))
		_peak(peaks,"bend"+side,rad_to_deg(bend),t)
		if ticks > 0:
			var previous: Transform3D = last[side]
			var turn := hand.basis.get_rotation_quaternion().angle_to(previous.basis.get_rotation_quaternion())
			_peak(peaks,"turn"+side,rad_to_deg(turn),t)
			_peak(peaks,"wrist"+side,hand.origin.distance_to(previous.origin)*1000.,t)
			# The initial shot impulse straightens the rear elbow in one frame.
			if ticks > 3:
				_peak(peaks,"elbow"+side,elbow.distance_to(last["e"+side])*1000.,t)
		last[side] = hand
		last["e"+side] = elbow


func _peak(peaks: Dictionary, key: String, value: float, t: float) -> void:
	if not is_finite(value):
		value = INF
	if not peaks.has(key) or value > peaks[key].x:
		peaks[key] = Vector2(value,t)
