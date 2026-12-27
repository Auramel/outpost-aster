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
	var view := player.weapon_view
	var exchange = player.view.exchange
	var launcher := id == Kind.LAUNCHER
	var magazine := view._magazine as MeshInstance3D
	if id == Kind.RIFLE:
		magazine = player._rifle_magazine.get_node("MagazineMesh")
	var capacity := player.magazine_capacity()
	var before := player.reserve
	var rounds := capacity-1 if retained else 0
	var peaks := {}
	var last := {}
	var origin := {}
	var positions := {}
	var ticks := 0
	var seen := false
	var raised := false
	var loading := false
	var descent := 0.
	var slide := 0.
	var gaps := {}
	# Pickup, first held frame, seating, hand release and return to the tube.
	var phases := [.069,.229,.636,.663,.694,.724,.76,.78,.797,.94]
	var continuous := true
	_motion(last,peaks,0.,0)
	player.magazine = rounds if retained else 1
	if retained:
		player.reload_rifle()
	else:
		player.fire_rifle()
	_check(player.reload_left > 0. and player.magazine == rounds, label+" starts")
	while ticks < 600 and player.reload_left > 0.:
		await physics_frame
		ticks += 1
		var t := 1. - player.reload_left/player._reload_duration
		_motion(last,peaks,t,ticks)
		var wrist: Transform3D = last.L
		if launcher:
			var rocket := view._rocket
			if not phases.is_empty() and t >= phases.front():
				_release(t,label)
				phases.pop_front()
			if not rocket.is_visible_in_tree():
				if t >= .229:
					continuous = false
				continue
			var muzzle := view._model.get_node("Muzzle") as Node3D
			if t >= .439 and t < .449:
				var bore := -view._model.global_basis.x.normalized()
				raised = bore.y > .25
				seen = rocket.position.x+view.ROUND_HALF < muzzle.position.x
			if t >= .229 and t <= .663:
				# The hand can roll around the shank without sliding along it.
				var p := rocket.to_local(wrist.origin)
				_track("rocket",rocket,Vector3(p.x,Vector2(p.y,p.z).length(),0.),t,origin,peaks)
			if t >= .44 and t <= .645:
				# The nose remains outside; insertion advances along +X at the muzzle.
				var offset := rocket.position-muzzle.position
				loading = absf(offset.x) < view.ROUND_HALF
				if positions.has("base"):
					descent = positions.base.y-rocket.global_position.y
					slide = offset.x-positions.base.x
					_peak(peaks,"reverse",1000.*(positions.prev-offset.x),t)
				else:
					positions.base = Vector2(offset.x,rocket.global_position.y)
				positions.prev = offset.x
				_peak(peaks,"off_axis",1000.*Vector2(offset.y,offset.z).length(),t)
			continue
		if not exchange.active:
			continue
		var outgoing := exchange.outgoing as MeshInstance3D
		if t >= .24 and t <= (.41 if retained else .30) and outgoing.is_visible_in_tree():
			_track("used",outgoing,outgoing.to_local(wrist.origin),t,origin,peaks)
			_path("used",outgoing,t,positions,peaks)
		if t >= .53 and t <= .71 and magazine.is_visible_in_tree():
			_track("fresh",magazine,magazine.to_local(wrist.origin),t,origin,peaks)
			_path("fresh",magazine,t,positions,peaks)
			if t >= .64 and gaps.is_empty():
				gaps = _magazine(magazine)
	var report := label
	for side in ["L","R"]:
		for stat in LIMITS:
			var key: String = stat+side
			var point: Vector2 = peaks.get(key,Vector2(INF,0.))
			report += " %s %.1f@%.3f" % [key,point.x,point.y]
			var limit: float = 65. if key == "bendR" and launcher else LIMITS[stat]
			_check(point.x <= limit, label+" %s %.2f > %.2f at %.3f" % [key,point.x,limit,point.y])
	print("RELOAD ",report)
	_check(absf(ticks/60.-player._reload_duration) < .02 and player.magazine == capacity
		and player.reserve == before-(capacity-rounds), label+" ends once")
	if launcher:
		_check(phases.is_empty(), label+" all release poses")
		_check(continuous, label+" round visible throughout transfer")
		_check(raised and seen, label+" tube points up and rocket starts in front")
		var rim := view._model.get_node("Muzzle") as Node3D
		_check(loading and view._rocket.is_visible_in_tree() and absf(view._rocket.position.x-rim.position.x) < view.ROUND_HALF, label+" seated rocket remains visible")
		# Account for the uniform weapon scale. A world-space threshold alone
		# would change the verdict when the near-camera model is scaled.
		var drop := descent/view._model.global_basis.x.length()
		print("FRONT ",label," axial mm=",1000.*slide," descent mm=",1000.*drop)
		_check(slide > .125 and drop > .05, label+" feeds downward from the front")
		_limit(peaks,"rocket",MAX_DRIFT_MM,label)
		_limit(peaks,"off_axis",1.,label)
		_limit(peaks,"reverse",.5,label)
		_completed += 1
		return
	_check(not exchange.active and exchange.outgoing != null and not exchange.outgoing.visible, label+" spent magazine stowed or dropped")
	_check(positions.get("fresh_path",0.) > .18 and positions.get("used_path",0.) > .035, label+" both magazines travel")
	for key in ["used","fresh"]:
		_limit(peaks,key,MAX_DRIFT_MM,label)
		_limit(peaks,key+"_step",LIMITS.wrist,label)
	var fingers := 0
	for gap in gaps.values():
		if gap <= 2.:
			fingers += 1
	_check(fingers >= 2, label+" grip near seat "+str(gaps))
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


func _track(key: String, item: Node3D, local: Vector3, t: float, origin: Dictionary, peaks: Dictionary) -> void:
	if not origin.has(key):
		origin[key] = local
	var delta: Vector3 = item.global_basis * (local-origin[key])
	_peak(peaks,key,delta.length()*1000.,t)


func _path(key: String, part: MeshInstance3D, t: float, positions: Dictionary, peaks: Dictionary) -> void:
	# Several meshes pivot at the receiver. Follow the box itself.
	var point := part.to_global(part.get_aabb().get_center())
	if positions.has(key):
		var step := point.distance_to(positions[key])
		positions[key+"_path"] = positions.get(key+"_path",0.) + step
		_peak(peaks,key+"_step",step*1000.,t)
	positions[key] = point


func _peak(peaks: Dictionary, key: String, value: float, t: float) -> void:
	if not is_finite(value):
		value = INF
	if not peaks.has(key) or value > peaks[key].x:
		peaks[key] = Vector2(value,t)


func _limit(peaks: Dictionary, key: String, limit: float, label: String) -> void:
	var point: Vector2 = peaks.get(key,Vector2(INF,0.))
	_check(point.x <= limit,label+" %s %.2f mm > %.2f at %.3f" % [key,point.x,limit,point.y])


func _release(t: float, label: String) -> void:
	# The same fingertips must leave the tube and later the loaded round.
	# In tube space use the wider front rim and in round space only the shank.
	var view := player.weapon_view
	var tube := view._model.get_node("Tube") as Node3D
	var glove := _skin("LeftSleeve",tube.global_transform.affine_inverse())
	var to_round := view._rocket.global_transform.affine_inverse() * tube.global_transform
	var gap := INF
	var reach := INF
	var shank_gap := INF
	for key: String in glove:
		if not key.begins_with("Tip") and key != "HandL":
			continue
		for p: Vector3 in glove[key]:
			var radius := .057 if p.x < -.461 else .045
			var outside := maxf(-.483-p.x,Vector2(p.y,p.z).length()-radius)
			if view._rocket.visible:
				var q := to_round*p
				if q.x > -.069 and q.x < .110:
					var radial := Vector2(q.y,q.z).length()-.030
					shank_gap = minf(shank_gap,radial)
					outside = minf(outside,radial)
			gap = minf(gap,outside)
			if key == "TipMiddleL":
				reach = minf(reach,outside)
	_check(is_finite(gap) and gap >= -.001, label+" glove clearance %.3f (%.1f mm)" % [t,1000.*gap])
	# At 60 Hz the first sample after .663 is already moving away.
	if t >= .229 and t <= .663+1./(60.*player._reload_duration):
		_check(is_finite(shank_gap) and shank_gap <= .003, label+" hand on round %.3f" % t)
	if t >= .694 and t <= .805:
		_check(shank_gap > .012, label+" hand leaves round %.3f" % t)
		_check(is_finite(reach) and reach > .012, label+" fingers clear before returning %.3f" % t)
