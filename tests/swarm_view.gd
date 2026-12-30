extends "res://tests/swarm_fixture.gd"

func exercise() -> void:
	_closed()
	_expand()

func _pack(tris: Array) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(tris.size() * 2)
	for j in tris.size():
		bytes.encode_u16(j * 2, tris[j])
	return bytes

func _full(verts: PackedVector3Array, tris: Array, label: String) -> void:
	var raw := _pack(tris)
	var cuts := pool.facing_indices(verts, raw, true)
	check(cuts.size() == 17 and cuts.all(func(cut): return cut == raw), label)

func _closed() -> void:
	var verts := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP, Vector3.BACK])
	var tris := [0,1,2, 0,2,3, 0,3,1, 1,3,2]
	var raw := _pack(tris)
	var cuts := pool.facing_indices(verts, raw, true)
	check(cuts.size() == 17 and cuts[3].size() < raw.size() and cuts[3].slice(0, 6) == raw.slice(0, 6), "closed outward winding")
	_full(verts, tris.slice(3), "missing face")
	_full(verts, [0,2,1] + tris.slice(3), "flipped face")
	_full(verts, [0,2,1, 0,3,2, 0,1,3, 1,2,3], "inside out")
	_full(verts, tris + [0,1,2], "non-manifold edge")
	_full(verts, tris + [0,0,1], "degenerate seam")
	var split := PackedVector3Array()
	for i in tris:
		split.append(verts[i])
	var welded := pool.facing_indices(split, _pack(range(tris.size())), true)
	check(welded.size() == 17 and welded[3].size() == cuts[3].size(), "coincident UV seams")
	split[0] += Vector3.RIGHT * .000001
	_full(split, range(tris.size()), "small gap retained")
	var partial := pool.facing_indices(verts + split, _pack(tris + range(4, 16)), true)
	check(partial[3].size() == raw.size() * 2, "shared non-manifold components retained")
	for j in split.size():
		split[j] += Vector3.RIGHT * 3.
	partial = pool.facing_indices(verts + split, _pack(tris + range(4, 16)), true)
	check(partial[3] == cuts[3] + _pack(range(4, 16)), "independent open part preserved")

func _visible() -> int:
	var total := 0
	for batch in view._batches:
		total += batch.visible_instance_count
	return total

func _poses() -> Dictionary:
	var poses := {}
	for batch in view._batches:
		for i in batch.visible_instance_count:
			var key := [batch.mesh, batch.get_instance_transform(i), batch.get_instance_color(i)]
			poses[key] = poses.get(key, 0) + 1
	return poses

func _add(kinds: PackedInt32Array) -> bool:
	var start := PackedVector3Array()
	var goals := PackedVector3Array()
	var rates := PackedVector3Array()
	var lanes := PackedVector2Array()
	for j in kinds.size():
		var p := at(j % 13 - 6, 60 + j / 13)
		if kinds[j] in ground.air.FLYING:
			p.y += 15.
		start.append(p)
		goals.append(at(p.x, 25))
		rates.append(Vector3(.01 * (j % 90), j * .12, 1.))
		lanes.append(Vector2.ZERO)
	return pool.reinforce(start, goals, rates, lanes, 1., kinds)

func _expand() -> void:
	var kinds := range(K.STORMCALLER + 1)
	var points := []
	for k in kinds:
		points.append(at(k - 6, 60))
	if not spawn(kinds, points):
		return
	var ready := pool.open_roster()
	check(ready, "register all templates")
	if not ready:
		return
	pool.reindex()
	view.render_parts(null)
	var before := pool.view_metrics()
	print("EMPTY ", before)
	check(_visible() == 0 and before.active_pages == 0 and before.allocated_pages < 512, "no quota-sized reserves")
	var wave := PackedInt32Array(kinds)
	for j in 160:
		wave.append(K.GROUND if j < 100 else K.FLYER)
	check(_add(wave), "accept mixed wave")
	pool.reindex()
	view.render_parts(null)
	var population := pool.composition()
	var total := _visible()
	var full := pool.view_metrics()
	print("MIXED ", full)
	check(not population.has(0) and population[K.GROUND] == 101 and population[K.FLYER] == 61, "all kinds admitted")
	check(total == full.parts and total > 1600 and full.allocated_pages > before.allocated_pages, "grow and attach in same frame")
	var camera := Camera3D.new()
	trial.add_child(camera)
	camera.position = Vector3(0, 12, 5)
	camera.look_at(Vector3(0, 6, 65))
	view.render_parts(camera)
	var far_view := pool.view_metrics()
	print("CAMERA ", far_view)
	check(_visible() == total and far_view.parts == total, "no missing parts in LOD groups")
	view.render_parts(null)
	var restored := pool.view_metrics()
	check(_visible() == total and restored.single_saved + restored.closed_saved == 0, "source geometry restored")
	var warmed: int = restored.allocated_pages
	for turn in 3:
		view.render_parts(camera)
		view.render_parts(null)
	check(pool.view_metrics().allocated_pages == warmed and _visible() == total, "repeat LOD changes reuse pages")
	var old := trial.get_viewport().get_camera_3d()
	camera.make_current()
	view.render_parts(camera)
	var masked := pool.view_metrics()
	check(masked.parts == total and _visible() == total, "camera culling conserves all instances")
	view.render_parts(null)
	check(_visible() == total, "station preview restores original geometry")
	if old:
		old.make_current()
	check(not pool.view_lights(-1., PackedVector3Array()), "invalid spatial partition")
	check(not pool.view_lights(8., PackedVector3Array([Vector3.ZERO])), "malformed light")
	var unsplit := _poses()
	check(view._cluster(8., true), "enable shadow partitions")
	view.render_parts(null)
	check(_visible() == total and _poses() == unsplit, "secondary cameras retain all original poses")
	view.render_parts(camera)
	var clustered := _poses()
	view._cluster(0., false)
	view.render_parts(camera)
	check(_poses() == clustered, "stable transforms with and without spatial grouping")
	var planes := camera.get_frustum()
	var eye := camera.get_camera_transform()
	check(pool.render_parts(eye, planes, true, .0014), "perspective LOD selection")
	var savings := pool.view_metrics()
	check(savings.single_saved > 0 and savings.closed_saved > 0 and savings.mirrored_saved > 0, "directional closed and mirrored cuts active")
	planes[0] = Plane(Vector3.UP, 5.)
	check(pool.render_parts(eye, planes, true, .0014) and pool.view_metrics().closed_saved < savings.closed_saved, "near plane protects clipped skins")
	camera.free()
	for handle in pool.role_handles(K.GROUND):
		pool.damage_hit(handle, -1, 1e6, Vector3.INF, Vector3.UP, INF, false)
	pool.reindex()
	view.render_parts(null)
	check(not id(K.GROUND) and _visible() == total, "keep all falling parts")
	pool.decay(2.)
	pool.reindex()
	view.render_parts(null)
	var lost: int = ground.stats[K.GROUND].organs.size() * 101
	check(_visible() == total - lost, "retire all empty pages")
	check(_add(PackedInt32Array([K.GROUND])), "new generation")
	pool.reindex()
	view.render_parts(null)
	check(_visible() == total - lost + ground.stats[K.GROUND].organs.size() and pool.view_metrics().allocated_pages >= warmed, "reuse smaller wave")
