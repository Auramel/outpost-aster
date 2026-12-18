extends SceneTree
## Exercise real T-1 shot selection, including a cover-forced change of side.

const Game := preload("res://scenes/outpost.tscn")
const Path = AsterTurretTuning.Path
var _failures := 0
var _checks := 0

func _initialize() -> void:
	call_deferred(&"_run")

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(label)

func _run() -> void:
	var game: Node = Game.instantiate()
	root.add_child(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var gun: AsterTurret = game.turrets[0]
	var other: AsterTurret = game.turrets[1]
	var kit := gun._kit
	var left := gun._barrel_states[0]
	var right := gun._barrel_states[1]
	_check(left != right and left != other._barrel_states[0], "Per-installation and per-bore state")
	_check(kit._feed.visible and kit._feed.multimesh.instance_count == 5 and kit._visible_layers == 5,
		"The loaded box has five layers with a detailed exposed row")
	_check(kit._feed.multimesh == other._kit._feed.multimesh, "The feed row shares one immutable batch")
	for index in 2:
		var tint := gun._barrel_heat[index].piece
		_check(tint.get_parent() == gun._barrels[index] and tint.transform == Transform3D.IDENTITY
			and tint.mesh.get_aabb().get_center().x * (index * 2 - 1) > 0 and not tint.visible,
			"Only the matching tube carries its cold, hidden heat mask")

	# Leave the game frozen. These two independent blockers stay in the
	# physics world. Each intersects just one ballistic line.
	var cover := Node3D.new()
	root.add_child(cover)
	var pivot := gun._head.global_position
	var aim := pivot - gun._head.global_basis.z * 12.0
	var bug: AsterBug = game.assault.spawn_enemy(aim)
	bug.global_position += aim - bug.hit_point()
	bug.velocity = Vector3.ZERO
	gun.target = bug
	gun._search = 30.0
	var size := Vector3(.14, .25, .14)
	var a := AsterArt.collider(cover, size, gun._carriage.to_global(gun._muzzle(-1.0)) * .9 + pivot * .1, AsterArt.SOLID)
	var b := AsterArt.collider(cover, size, gun._carriage.to_global(gun._muzzle(1.0)) * .9 + pivot * .1, AsterArt.SOLID)
	await physics_frame
	await physics_frame
	var start := gun.rounds
	gun.tick(.016, [bug])
	_check(gun.rounds == start and gun.shots_fired == 0 and left.heat == 0.0 and right.heat == 0.0
		and kit._stroke == 0.0 and game.ballistics._cases.is_empty(), "Blocked shots have no fire effects")
	a.queue_free()
	await physics_frame
	await physics_frame
	var tip := gun._carriage.to_global(gun._muzzle(-1.0))
	gun.tick(.016, [bug])
	_check(gun.shots_fired == 1 and gun.rounds == start - 1 and is_equal_approx(left.heat, .047)
		and right.heat == 0.0 and gun._barrels[0].position.z > 0.0 and gun._barrels[1].position.z == 0.0,
		"Right bore blocked on an even count forces left recoil, heat and consumption")
	if gun.shots_fired != 1:
		quit(1)
		return
	var ballistics: AsterBallistics = game.ballistics
	_check(ballistics._rounds.back().position.distance_to(tip) < .001,
		"Visual recoil never displaces the original ballistic muzzle")
	var stock_port := gun._head.to_local(ballistics._cases.back().position)
	_check(stock_port.distance_to(Vector3(-.755, -.019, .055)) < .001, "Left case clears the stock cheek")
	_check(kit._stroke > 0.0 and kit._feed.position.x < 0 and kit._feed.position.z < 0,
		"Consumption moves the exposed row toward the selected bore")
	gun.tick(.075, [bug])
	_check(kit._stroke == 0.0 and is_equal_approx(kit._feed.position.z, .008), "Short feed stroke returns")
	for count in 21:
		gun.tick(1.0 / gun.tuning.firing_rate(), [bug])
	_check(gun.shots_fired == 22 and left.heat == 1.0 and right.heat == 0.0
		and other._barrel_states[0].heat == 0.0 and gun._barrel_heat[0].piece.visible,
		"A sustained burst heats only the unobstructed bore")
	b.queue_free()
	await physics_frame
	await physics_frame
	for path in gun.tuning.path_count():
		for rank in gun.tuning.level_cap(path):
			gun.tuning.apply_upgrade(path)
	_check(left.heat == 1.0 and kit._mounted_box.position == AsterTurretKit.EXTENDED_BOX,
		"Upgrades retain heat and move the stack to the enlarged box")
	gun.rounds = 1
	gun.tick(.17, [bug])
	var port := gun._head.to_local(ballistics._cases.back().position)
	_check(port.distance_to(Vector3(.822, -.019, .055)) < .001 and is_equal_approx(right.heat, .047)
		and ballistics._rounds.back().payload == AsterTurretTuning.Payload.INCENDIARY,
		"First alternating shot after cover clears uses the reinforced right port and payload")
	_check(gun.rounds == 0 and not kit._feed.visible and kit._visible_layers == 0 and kit._stroke == 0.0,
		"The last shot empties the feed immediately")
	gun.has_box = false
	gun.tick(1.0, [])
	_check(left.heat < 1.0 and left.heat > .8 and not kit._mounted_box.visible, "Cooling without a box")
	gun.set_fire_fx_visible(false)
	_check(not gun._barrel_heat[0].piece.visible and not kit._ports.visible, "Diagnostics hide decoration")
	gun.set_fire_fx_visible(true)
	_check(gun._barrel_heat[0].piece.visible and kit._ports.visible, "Diagnostic toggle retains temperature")
	var refill := floori(gun.capacity() * .25)
	gun.start_drone_reload(refill)
	gun._advance_reload(gun.reload_left)
	gun._refresh_visual()
	_check(gun.rounds == refill and kit._visible_layers == 2 and kit._feed.visible, "Quarter box exposes row two")
	gun.destroy()
	_check(left.heat == 0.0 and right.heat == 0.0 and not gun._barrel_heat[0].piece.visible
		and not kit._feed.visible, "Destruction resets the two tubes and feed")
	print("FX THRESHER %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures else 0)
