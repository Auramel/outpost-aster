extends SceneTree
# --headless --fixed-fps 60 --script tests/garrison_routes.gd -- --automated --no-garrison --settings-file FILE
# Isolate locomotion from AI. Probe each physical link in both directions
# with the production body, deck, props, lift, collision masks and support.
const Routes := preload("res://scripts/garrison_routes.gd")
const Weather := preload("res://scripts/operator_weather.gd")
var routes := Routes.new()
var checks := 0
var failures := 0
var points: PackedVector3Array


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("Garrison routes: ",detail)


func _walk(body: Routes.Soldier, a: int, b: int) -> void:
	body.global_position = points[a]
	body.velocity = Vector3.ZERO
	var target := points[b]
	for i in 200:
		routes.move(body,target,4.,1./60.)
		if target.distance_squared_to(body.global_position) < .15*.15:
			break
	_check(target.distance_to(body.global_position) < .15,
		"%d -> %d ended at %s instead of %s" % [a,b,body.global_position,target])


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var settings := args.find("--settings-file")
	if settings < 0 or settings+1 >= args.size() or "--no-garrison" not in args or Engine.physics_ticks_per_second != 60:
		quit(2)
		return
	AsterSettings.config_path = args[settings+1]
	var game := load("res://scenes/outpost.tscn").instantiate() as Node3D
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	var pad := preload("res://scripts/garrison_transport.gd").PAD
	var map := routes.setup(game,pad)
	points = map.points
	var edges: PackedInt32Array = map.edges
	for lane in Routes.LANES_PER_GROUP:
		var start := Routes.threshold(pad,lane)
		var feet := points[Routes.LAND+lane]
		_check(absf(start.x-feet.x)<.001 and absf(feet.y-pad.y)<.001 and feet.z>pad.z+2.42+Routes.RADIUS,
			"exit lane %d leads beyond the ramp" % lane)
		_check(absf(start.x-pad.x)+Routes.RADIUS<1.32 and start.z+Routes.RADIUS<pad.z+1.16,
			"capsule inside door %d" % lane)
	var body := routes.create_body(game,points[0])
	await physics_frame
	await physics_frame
	var reached := {Routes.ISSUE:true}
	for pass_id in points.size():
		var known := reached.size()
		for j in range(0,edges.size(),2):
			var a := edges[j]
			var b := edges[j+1]
			if reached.has(a) or reached.has(b):
				reached[a] = true
				reached[b] = true
		if reached.size() == known:
			break
	var destinations := range(Routes.COVER+AsterBalance.GARRISON_MAX) + range(Routes.LAND,120)
	destinations.append_array(range(Routes.WAIT,Routes.WAIT+AsterBalance.GARRISON_MAX))
	for i in map.bed_count:
		destinations.append(60+i)
		destinations.append(80+i)
		var feet: Vector3 = points[60+i]-map.beds[i]
		var direction: Vector3 = map.looks[60+i]-points[60+i]
		_check(feet.dot(direction)>0., "bed %d reversed" % i)
	for i in destinations:
		_check(reached.has(i), "unreachable %d" % i)
		body.global_position = points[i]
		body.velocity = Vector3.ZERO
		for t in 8:
			routes.move(body,points[i],0.,1./60.)
		_check(body.is_on_floor() and points[i].distance_to(body.global_position)<.14,"support %d at %s" % [i,body.global_position])
		if (i >= Routes.COVER and i < Routes.COVER+AsterBalance.GARRISON_MAX
				or i >= Routes.WAIT and i < Routes.WAIT+AsterBalance.GARRISON_MAX):
			_check(Weather.roof_at(body,1.58),"uncovered %d" % i)
		if i == Routes.ISSUE:
			_check(AsterRedCanyonDepot.ISSUE_ZONE.has_point(game.to_local(body.global_position)),"outside issue zone")
	for i in range(0,edges.size(),2):
		_walk(body,edges[i],edges[i+1])
		_walk(body,edges[i+1],edges[i])
		if i % 16 == 0:
			await physics_frame
	print("Garrison routes checks=",checks," failures=",failures)
	current_scene = null
	game.queue_free()
	for i in 8:
		OS.delay_msec(12)
		await process_frame
	quit(int(failures > 0))
