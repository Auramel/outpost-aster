extends "res://tests/swarm_fixture.gd"
# --headless --fixed-fps 60 --script tests/swarm_wings.gd -- --automated

func _visible() -> int:
	var count := 0
	for batch in view._batches:
		count += batch.visible_instance_count
	return count

func _same(a: Transform3D, b: Transform3D, epsilon := .0001) -> bool:
	if a.origin.distance_to(b.origin) > epsilon:
		return false
	for axis in 3:
		if a.basis[axis].distance_to(b.basis[axis]) > epsilon:
			return false
	return true

func _parts(handle: int, zone: int) -> PackedInt32Array:
	var data: Dictionary = ground.stats[pool.kind_of(handle)]
	var first: int = data.dmg_zones.find(zone)
	var result := PackedInt32Array()
	for j in data.organs.size():
		if first >= 0 and data.organs[j] == first:
			result.append(j)
	return result

# Use the shipped HQ-14 hinge writer on one detached, unsimulated reference.
# No node enters the scene and no reference is used for native trajectories.
func _modular(kind: int) -> void:
	var handle := id(kind)
	var model := AsterAssault.make_bug(kind) as AsterFlyingBug
	model.setup(game, kind, Vector2.ZERO)
	model._phase = float(pool.resolve(handle) % 37)
	model._flight_swing = sin(model._phase * 7.5)
	model._write_flight_joints()
	var shell := pool.part_transform(handle, ground.stats[kind].dmg_shell)
	for j in model._parts.size():
		var visual := model._parts[j].visual
		var hinge := visual.get_parent_node_3d()
		if hinge not in model._wings and hinge not in model._flight_legs and hinge not in model._jaws:
			continue
		var pose := pool.part_transform(handle, j)
		var expected := shell * hinge.transform * visual.transform
		check(_same(pose, expected), "R2 hinge and signed scale %s %s" % [kind, visual.name])
		check(_probe(handle, j, visual.mesh, pose), "posed native triangle %s %s" % [kind, visual.name])
	model.free()

func _batches() -> void:
	var total := _visible()
	var all: Array[Plane] = []
	var lower: Array[Plane] = [Plane(Vector3.UP, 5.)]
	for pixel: float in [.00001, .003, 0.]:
		check(pool.render_parts(Transform3D.IDENTITY, all, true, pixel) and _visible() == total,
			"optics and LOD preserve visible pieces %s" % pixel)
	check(pool.render_parts(Transform3D.IDENTITY, lower, false) and _visible() == 0,
		"high flyers outside frustum on Low")
	check(pool.render_parts(Transform3D.IDENTITY, lower, true) and _visible() > 0 and _visible() < total,
		"high flyers retain off-camera shadow casters")
	view.render_parts(null)
	var heat := ShaderMaterial.new()
	view.thermal(heat)
	var membranes := 0
	for surface in view._surfaces:
		if surface.shader == VIEW.MEMBRANE:
			membranes += 1
			check(surface.get_shader_parameter("thermal") and
				surface.get_shader_parameter("transmitted") == Color("#422d1a") and
				surface.get_shader_parameter("tint") == Color("#805633"), "R2 backlight and heat")
	view.thermal(null)
	check(membranes > 0 and _visible() == total, "thermal preserves membrane batches")
	# Dummy rendering has no instance data. On Metal compare the actual
	# submitted transforms and per-instance heat/parity against the ray rig.
	if DisplayServer.get_name() == "headless":
		return
	var targets: Array[Transform3D] = []
	for kind: int in [K.FLYER, K.KAMIKAZE, K.TRANSPORTER, K.GROUND]:
		for handle in pool.role_handles(kind):
			for j in ground.stats[kind].organs.size():
				targets.append(pool.part_transform(handle, j))
	for batch in view._batches:
		for j in batch.visible_instance_count:
			var pose := batch.get_instance_transform(j)
			var flags := batch.get_instance_color(j)
			var match_at := targets.find(pose)
			check(match_at >= 0 and flags.g > .5 and (flags.r > .5) == (pose.basis.determinant() < 0.),
				"Metal pose, winding and living heat")
			check(batch.custom_aabb.grow(.001).encloses(pose * batch.mesh.get_aabb()), "Metal bounds include whole posed mesh")
			if match_at >= 0:
				targets.remove_at(match_at)
	check(targets.is_empty(), "all posed parts submitted")

# Track a full loop of elevation and incidence in the shell frame.
# Rolling the whole flyer or simply reversing one hinge won't pass.
func _strokes() -> void:
	var kinds := [K.FLYER, K.KAMIKAZE, K.TRANSPORTER]
	var previous: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	var area := [0., 0., 0.]
	var beats := [0, 0, 0]
	for step in 61:
		for i in kinds.size():
			var handle := id(kinds[i])
			var part := _parts(handle, AsterDamage.Zone.WING)[0]
			var shell := pool.part_transform(handle, ground.stats[kinds[i]].dmg_shell)
			var wing := shell.affine_inverse() * pool.part_transform(handle, part)
			var sample := Vector2(wing.basis.x.normalized().y, wing.basis.z.normalized().y)
			if step > 0:
				area[i] += previous[i].cross(sample)
				if previous[i].x <= 0. and sample.x > 0.:
					beats[i] += 1
			previous[i] = sample
		if step < 60:
			tick()
	for i in kinds.size():
		check(absf(area[i]) > 1., "wing pitch changes between upstroke and downstroke %d" % kinds[i])
	check(beats[2] < beats[1] and beats[0] >= 5 and beats[2] >= 4, "wingbeats by species " + str(beats))

func _flight() -> void:
	var kinds := [K.FLYER, K.KAMIKAZE, K.TRANSPORTER, K.GROUND, K.FLYER]
	if not spawn(kinds, [Vector3(-15, 20, 84), Vector3(-6, 18, 83), Vector3(3, 19, 84),
			at(3, 84), Vector3(13, 20, 85)]):
		return
	for kind: int in [K.FLYER, K.KAMIKAZE, K.TRANSPORTER]:
		_modular(kind)
	var carrier := id(K.TRANSPORTER)
	var passenger := id(K.GROUND)
	check(pool.embark(carrier, passenger), "load R2 passenger")
	pool.reindex()
	view.render_parts(null)
	_batches()
	var flyer := id(K.FLYER)
	var membrane := _parts(flyer, AsterDamage.Zone.WING)[0]
	var before := pool.part_transform(flyer, membrane)
	check(before.basis != pool.part_transform(id(K.FLYER, 1), membrane).basis, "independent phases")
	var tail := _parts(flyer, AsterDamage.Zone.TAIL)
	var needle := tail[-1]
	var wing := AsterFaunaModels.parts(K.FLYER)[&"WingPrimary"] as Mesh
	var stylet := AsterFaunaModels.parts(K.FLYER)[&"Needle"] as Mesh
	for t in 4:
		tick(3)
		var pose := pool.part_transform(flyer, needle)
		var point: Vector3 = info(K.FLYER).release
		check(point.distance_to(pose * Vector3(0, .038, -.889)) < .0001 and _probe(flyer, needle, stylet, pose),
			"animated distal needle and hit surface")
		var flap := pool.part_transform(flyer, membrane)
		check(flap.basis != before.basis and _probe(flyer, membrane, wing, flap), "moving folded membrane")
		var hold := pool.part_transform(carrier, 0)
		var seat := pool.part_transform(passenger, 0)
		var local := hold.affine_inverse() * seat
		check(local.origin.distance_to(Vector3(0,-1.217,-.451)) < .001 and
			local.basis.z.distance_to(Basis(Vector3.RIGHT, .442).z) < .005, "R2 seat follows bank")
		check(_probe(passenger, 0, AsterFaunaModels.parts(K.GROUND)[&"Body"], seat) and
			_probe(carrier, 0, AsterFaunaModels.parts(K.TRANSPORTER)[&"Body"], hold), "separate hulls in flight")
	_strokes()
	var grips := _parts(carrier, AsterDamage.Zone.GRIP)
	cut(carrier, ground.stats[K.TRANSPORTER].organs[grips[0]])
	check(pool.flight_info(passenger).dropping and not pool.part_transform(carrier, grips[-1]).origin.is_finite(),
		"grip and fingers detach, passenger falls")
	tick(3)
	check(_probe(passenger, 0, AsterFaunaModels.parts(K.GROUND)[&"Body"], pool.part_transform(passenger, 0)),
		"falling passenger is still a target")
	cut(flyer, ground.stats[K.FLYER].organs[needle])
	check(not pool.part_transform(flyer, needle).origin.is_finite() and not info(K.FLYER).release.is_finite(),
		"no socket on missing tail")
	view.render_parts(null)
	var visible := _visible()
	cut(flyer, ground.stats[K.FLYER].organs[membrane])
	pool.decay(DT)
	view.render_parts(null)
	check(pool.resolve(flyer) < 0 and visible - _visible() == 2, "fall keeps body, loses both panels of broken wing")

func _needle() -> void:
	var target := at(0, 62)
	game.player.respawn(target, true)
	if not spawn([K.FLYER], [target + Vector3(0, 4, 12)]):
		return
	var handle := id(K.FLYER)
	var needle := _parts(handle, AsterDamage.Zone.TAIL)[-1]
	var tip := Vector3.INF
	var lift := 0.
	for j in 80:
		tip = pool.part_transform(handle, needle) * Vector3(0, .038, -.889)
		tick()
		if pool.flight_info(handle).mode == "needle_aim":
			var hull := pool.part_transform(handle, ground.stats[K.FLYER].dmg_shell)
			lift = maxf(lift, -hull.basis.z.normalized().y)
		if pool.flight_info(handle).spent:
			break
	var fired := false
	for event in event_log:
		if event.type == "quill":
			fired = tip.distance_to(event.from) < .001
	check(lift > .04 and lift < .14, "aim raises the nose without accumulating pitch")
	check(fired, "needle event leaves last aimed stylet pose")

func _bomber() -> void:
	# Leave the bomber a stationary, unambiguous target. The operator
	# otherwise spawns within air sight and takes priority over the turret.
	game.player.respawn(at(0, 120), true)
	var gun: AsterTurret = game.turrets[0]
	for candidate: AsterTurret in game.turrets:
		if candidate.global_position.y > gun.global_position.y:
			gun = candidate
	var start := gun.attack_position()
	start.y = game.balance.thunderwing_altitude
	if not spawn([K.THUNDERWING], [start]):
		return
	var handle := id(K.THUNDERWING)
	var asset := load("res://assets/art/models/anubis/thunderwing.glb") as PackedScene
	var model := asset.instantiate() as Node3D
	root.add_child(model)
	model.hide()
	var animator := model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	animator.play(&"thunderwing")
	animator.pause()
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	var shell: int = ground.stats[K.THUNDERWING].dmg_shell
	var signal_mesh: MultiMesh
	for child in view.get_children():
		if child is MultiMeshInstance3D and child.name == &"EggPulse":
			signal_mesh = child.multimesh
	check(signal_mesh != null and signal_mesh.visible_instance_count == 0, "one dormant warning batch")
	tick(17)
	animator.seek(17 * DT, true)
	var placement := pool.part_transform(handle, shell) * (meshes[shell] as MeshInstance3D).global_transform.affine_inverse()
	var panels := 0
	for i in meshes.size():
		var visual := meshes[i] as MeshInstance3D
		if not String(visual.get_parent().name).begins_with("Wing"):
			continue
		panels += 1
		var pose := pool.part_transform(handle, i)
		check(_same(pose, placement * visual.global_transform, .02) and _probe(handle, i, visual.mesh, pose),
			"GLB AnimationPlayer and native wing " + str(i))
	check(panels == 4, "four GLB membranes")
	for j in 12:
		var organ: int = ground.stats[K.THUNDERWING]["keys"].find("egg%02d" % j)
		var part: int = ground.stats[K.THUNDERWING].organs.find(organ)
		var pose := pool.part_transform(handle, part)
		check(organ >= 0 and _probe(handle, part, (meshes[part] as MeshInstance3D).mesh, pose),
			"independent egg %d" % j)
		if j == 0:
			check(pose.origin.distance_to(info(K.THUNDERWING).release) < .0001, "egg release from authored socket")
			cut(handle, organ)
			check(not pool.part_transform(handle, part).origin.is_finite(), "destroyed egg unavailable")
	view.render_parts(null)
	check(signal_mesh != null and signal_mesh.visible_instance_count == 1,
		"warning before real release " + str(pool.flight_info(handle).mode))
	var next: int = ground.stats[K.THUNDERWING]["keys"].find("egg01")
	var index: int = ground.stats[K.THUNDERWING].organs.find(next)
	if signal_mesh != null and signal_mesh.visible_instance_count == 1:
		check(signal_mesh.mesh is ArrayMesh and signal_mesh.mesh == (meshes[index] as MeshInstance3D).mesh,
			"only the skin of the next surviving egg pulses")
		if DisplayServer.get_name() != "headless":
			check(_same(signal_mesh.get_instance_transform(0), pool.part_transform(handle, index)),
				"warning conforms to the suspended egg")
	model.free()
	var point := Vector3.INF
	for j in 160:
		point = pool.part_transform(handle, index).origin
		tick()
		if pool.flight_info(handle).released:
			break
	var fired := false
	for event in event_log:
		if event.type == "egg":
			fired = point.distance_to(event.from) < .001
	check(fired and not pool.part_transform(handle, index).origin.is_finite(), "egg event leaves last attached pose")
	view.render_parts(null)
	check(signal_mesh != null and signal_mesh.visible_instance_count == 0, "warning off during release")
	tick()
	view.render_parts(null)
	check(signal_mesh != null and signal_mesh.visible_instance_count == 1, "next egg warning after release")
	cut(handle, ground.stats[K.THUNDERWING]["keys"].find("wingL"))
	pool.decay(DT)
	view.render_parts(null)
	check(pool.resolve(handle) < 0 and signal_mesh != null and signal_mesh.visible_instance_count == 0,
		"warning extinguished on interception")

func exercise() -> void:
	_flight()
	_needle()
	_bomber()
