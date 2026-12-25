extends SceneTree

const Catalog = preload("res://scripts/weapon_tuning.gd")
const Payload = AsterTurretTuning.Payload

class Match extends "res://scripts/game.gd":
	var detonations := 0
	var last_point := Vector3.INF
	func artillery_impact(point: Vector3, normal: Vector3, damage: float, radius: float, rocket := false,
			penetration := 0.0, payload := AsterTurretTuning.Payload.STANDARD, source: Node3D = null) -> void:
		detonations += 1
		last_point = point
		super.artillery_impact(point, normal, damage, radius, rocket, penetration, payload, source)

var game: Match
var failures := 0

func _initialize() -> void:
	RenderingServer.render_loop_enabled = false
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL ", message)
		failures += 1

func _run() -> void:
	game = Match.new()
	game.balance = preload("res://scenes/balance.tres").duplicate()
	root.add_child(game)
	current_scene = game
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var fx := game.effects.payload_fx
	var player := game.player
	var shots := game.ballistics
	var at := Vector3(0, 100, 15)
	for i in 5:
		if i > 0:
			player.weapons.issue(i)
		var id: StringName = Catalog.IDS[i]
		shots.fire(at, Vector3.RIGHT, 1., 1., false, Vector3.ZERO, Vector3.ZERO, 0., false, 0.,
				Payload.STANDARD, player, false, false, at, Vector3.ZERO, id)
		player.weapons.enhance(i)
		_check(not shots._rounds.back().enhanced, "in-flight upgrade " + str(id))
		shots.tick(.1)
		shots.fire(at, Vector3.RIGHT, 1., 1., false, Vector3.ZERO, Vector3.ZERO, 0., false, 0.,
				Payload.STANDARD, player, false, false, at, Vector3.ZERO, id)
		_check(shots._rounds.back().enhanced, "loaded " + str(id))
		shots.tick(.1)
		player.magazine = 0
		player.reserve = 1
		player.reload_rifle()
		var view := player.weapon_view
		var part: MeshInstance3D
		match id:
			&"rifle": part = player._rifle_magazine.get_node("MagazineMesh")
			&"launcher": part = view._cassette
			&"shotgun": part = view._model.find_child("Shells", true, false)
			_: part = view._magazine
		_check(part != null and part.material_overlay != null, "marked " + str(id))
	var bug := game.assault.spawn_enemy(Vector3(0, 2, 55), AsterBug.Kind.GROUND)
	var hp := bug.hp
	game.special_round_impact(Payload.INCENDIARY, bug.hit_point(), Vector3.UP, 1., 1., bug, true, null)
	_check(fx._embers.is_empty(), "glance does not ignite")
	game.special_round_impact(Payload.INCENDIARY, bug.hit_point(), Vector3.UP, 1., 1., bug, false, null)
	fx.draw(game.effects, .016)
	_check(fx._embers.size() == 1 and fx._light_count > 0 and hp == bug.hp, "burn follows real status")
	bug._burn_left = 0.0
	fx.draw(game.effects, .016)
	_check(fx._embers.is_empty(), "burn released")
	var wall := Node3D.new()
	# The match is disabled for manual stepping. Keep this obstacle in the physics space.
	wall.process_mode = Node.PROCESS_MODE_ALWAYS
	game.add_child(wall)
	wall.position = at + Vector3.RIGHT * 4.
	AsterArt.collider(wall, Vector3(1., 40., 10.), Vector3.ZERO, AsterArt.SOLID, wall)
	await physics_frame
	await physics_frame
	var robot := game.engineering.robots[0]
	robot.assignment = wall
	var surface := robot._surface(at, wall.position)
	_check(surface.distance_to(at + Vector3.RIGHT * 3.5) < .02, "claw ray resolves wall face")
	robot.assignment = null
	shots.fire_rocket(at, at + Vector3.RIGHT * 10., 20., 4., 0., Payload.CLUSTER)
	var opened := false
	for i in 100:
		shots.tick(1. / 60.)
		fx.draw(game.effects, 1. / 60.)
		if game.detonations == 0 and fx._light_count > 0:
			opened = true
	_check(opened, "cluster opens before cover impact")
	_check(absf(game.last_point.x - 3.5) < .02, "cluster detonates on wall face")
	_check(game.detonations == 1 and shots._rounds.is_empty(), "one cluster impact")
	_check(game.impact_audio.events.get(&"Grad_Cluster", 0) == 1 and not game.impact_audio.events.has(&"Grad_Hit"), "one cluster report")
	shots.fire_rocket(at + Vector3.RIGHT * 3.46, at + Vector3.RIGHT * 6., 20., 4., 0., Payload.CLUSTER)
	shots.tick(.2)
	_check(game.detonations == 2 and shots._rounds.is_empty(), "short launch hits cover once")
	_check(absf(game.last_point.x - 3.5) < .02 and game.last_point.y < at.y + 1., "short shot hits the near wall face")
	_check(game.impact_audio.events.get(&"Grad_Cluster", 0) == 2, "one more cluster report")
	for i in 100:
		fx.contact(&"sniper", at, Vector3.UP, Vector3.DOWN, true, false)
	fx.draw(game.effects, .016)
	_check(fx._active == fx.LIMIT and fx._chip_count > 0, "bounded detail")
	fx.draw(game.effects, 1.)
	_check(fx._light_count + fx._chip_count == 0, "expired")
	print("Payload FX failures ", failures)
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
