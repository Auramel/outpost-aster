extends SceneTree

const Damage := preload("res://scripts/swarm_damage.gd")
const DT := 1. / 60.
const FRONT := 1

# Independent reconstruction from the original rig before native interpolation.
class View extends "res://scripts/swarm_march_view.gd":
	var atlas: Image
	var surfaces: Array[TriangleMesh] = []
	var meshes: Array[Mesh] = []
	var organs: Array[int] = []

	func _rig(model: AsterBug, image: Image, pool: Object) -> bool:
		atlas = image
		for piece in model._parts:
			surfaces.append(piece.surface)
			meshes.append(piece.visual.mesh)
			organs.append(piece.organ)
		return super._rig(model, image, pool)

	func placements(data: PackedFloat32Array, slot: int) -> Array[Transform3D]:
		var result: Array[Transform3D] = []
		var start := slot * 16
		var frame := data[start + 12] * SAMPLES
		var left := mini(floori(frame), SAMPLES - 1)
		var track := int(data[start + 13])
		var base := Transform3D.IDENTITY
		for r in 3:
			for c in 3:
				base.basis[c][r] = data[start + r * 4 + c]
			base.origin[r] = data[start + r * 4 + 3]
		for part in surfaces.size():
			var joint := Transform3D.IDENTITY
			for r in 3:
				var row := (track * surfaces.size() + part) * 3 + r
				var color := atlas.get_pixel(left, row).lerp(atlas.get_pixel(left + 1, row), frame - left)
				for c in 3:
					joint.basis[c][r] = color[c]
				joint.origin[r] = color.a
			result.append(base * joint)
		return result

	# Exhaustive reference, independent of the native spatial index and bounds.
	func reference(poses: Array[Transform3D], from: Vector3, to: Vector3) -> Dictionary:
		var nearest := {}
		for part in surfaces.size():
			var inverse := poses[part].affine_inverse()
			var hit := surfaces[part].intersect_segment((inverse * from) * AsterBug.SURFACE_SCALE,
				(inverse * to) * AsterBug.SURFACE_SCALE)
			if hit.is_empty():
				continue
			var point: Vector3 = poses[part] * (Vector3(hit.position) / AsterBug.SURFACE_SCALE)
			if from.distance_squared_to(point) < from.distance_squared_to(nearest.get("position", to)):
				nearest = {"position":point, "part":part}
		return nearest

var game: Node
var balance: AsterBalance
var pool := AsterSwarmMarch.new()
var view: View
var damage := Damage.new()
var deaths := []
var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _died(id: int, source: Node3D, area: bool, position: Vector3) -> void:
	_check(pool.resolve(id) == -1 and pool.track(id).is_empty(), "invalidated before payout")
	deaths.append([id, source, area, position])

func _setup() -> bool:
	if is_instance_valid(view):
		view.free()
	var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
	# Put the rear fighter first so nearest-hit ordering cannot follow slot order.
	var starts := PackedVector3Array([Vector3(0, 0, 170), Vector3(0, 0, 164), Vector3(8, 0, 170)])
	var goals := PackedVector3Array([Vector3(0, 0, 70), Vector3(0, 0, 70), Vector3(8, 0, 70)])
	var spacing := Vector3(AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
	if not pool.setup(sand.faces, starts, goals, PackedFloat32Array([.39, .73, .86]), balance.ground_speed, spacing):
		return false
	if not pool.battle(game.get_world_3d(), sand._clearance, PackedFloat32Array([1., 1., 1.]),
			AsterRedCanyon.CAVE_THROAT_DEPTH, AsterBalance.MARCH_COMBAT_RADIUS):
		return false
	view = View.new()
	game.add_child(view)
	if not view.setup(game, starts.size(), true, pool):
		return false
	damage.setup(game, pool)
	pool.reindex()
	view.update_instances(pool.instances())
	return true

func _rendered(label: String) -> void:
	var data := pool.instances()
	view.render_parts(null)
	var expected := []
	for slot in data.size() / 16:
		var poses := view.placements(data, slot)
		var mask := int(data[slot * 16 + 14])
		for i in poses.size():
			var organ := view.organs[i]
			if organ < 0 or not mask & (1 << organ):
				expected.append([view.meshes[i], poses[i], data[slot * 16 + 13] != 1.])
	var count := 0
	for batch in view._batches:
		count += batch.visible_instance_count
	_check(count == expected.size(), label + " visible pieces")
	# The dummy renderer has no backing instance buffer.
	if DisplayServer.get_name() == "headless":
		return
	for batch in view._batches:
		for i in batch.visible_instance_count:
			var pose := batch.get_instance_transform(i)
			var flags := batch.get_instance_color(i)
			var match_at := -1
			for j in expected.size():
				var item: Array = expected[j]
				if item[0] == batch.mesh and pose.is_equal_approx(item[1]) and (flags.g > .5) == item[2]:
					match_at = j
					break
			_check(match_at >= 0 and (flags.r > .5) == (pose.basis.determinant() < 0.), label + " pose and winding")
			_check(batch.custom_aabb.grow(.001).encloses(pose * batch.mesh.get_aabb()), label + " posed bounds")
			if match_at >= 0:
				expected.remove_at(match_at)
	_check(expected.is_empty(), label + " no pieces lost")

func _lods() -> void:
	var all: Array[Plane] = []
	var eye := Transform3D(Basis.IDENTITY, Vector3(0, 20, 120))
	# Pixel size grows at wider FOV. No parts may vanish at a boundary.
	for pixel in [.00001, .0014, .005, 0.]:
		_check(pool.render_parts(eye, all, true, pixel), "split LOD pages")
		var total := 0
		var changed := 0
		for batch in view._batches:
			if not batch.visible_instance_count:
				continue
			total += batch.visible_instance_count
			if not view.meshes.has(batch.mesh):
				changed += batch.visible_instance_count
		_check(total == 3 * view.meshes.size(), "one copy per posed part")
		_check((changed > 0) == (pixel > .001), "zoom and fallback restore source meshes")
	var verts := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	var pair := PackedByteArray([0,0,1,0,2,0,0,0,2,0,1,0])
	var slices := pool.facing_indices(verts, pair)
	_check(slices.size() == 17, "view directions")
	var body := view.meshes[0] as ArrayMesh
	var levels := view._levels(body, 1., true, true)
	var shadows: Array = body.shadow_mesh.get("_surfaces")[0].lods
	var width := slices.size() + 1
	_check(levels.size() == 2 and levels[0].size() == 1 + width * shadows.size() / 2, "one shadow LOD per view")
	if levels.size() == 2:
		for i in range(1, levels[0].size()):
			var mesh: ArrayMesh = levels[0][i]
			var source: PackedByteArray = shadows[2 * ((i - 1) / width) + 1]
			_check(mesh.shadow_mesh != null and mesh.shadow_mesh.get("_surfaces")[0].index_data == source, "unchanged shadow indices")
	_check(slices[3] == pair.slice(0, 6) and slices[4] == pair.slice(6), "clockwise winding on opposite axes")
	_check(pool.facing_indices(verts, pair.slice(0, 4)).is_empty(), "incomplete triangle")
	_check(pool.facing_indices(verts, PackedByteArray([0,0,1,0,3,0])).is_empty(), "bad index")

func _geometry() -> Dictionary:
	_rendered("intact")
	var hidden: Array[Plane] = [Plane(Vector3.BACK, 50.)]
	var state := pool.instances()
	_check(pool.render_parts(Transform3D.IDENTITY, hidden, false), "outside the camera")
	for batch in view._batches:
		_check(batch.visible_instance_count == 0, "no off-screen upload on Low")
	_check(pool.render_parts(Transform3D.IDENTITY, hidden, true), "off-screen shadow pass")
	var casters := 0
	for batch in view._batches:
		if batch.visible_instance_count:
			_check(batch.mesh == view.meshes[0], "only shells cast")
			casters += batch.visible_instance_count
	_check(casters == 3, "off-screen casters retained once")
	_check(pool.render_parts(Transform3D.IDENTITY, hidden, true, .0014), "distant shadow pass")
	casters = 0
	for batch in view._batches:
		if batch.visible_instance_count:
			_check(batch.mesh is ArrayMesh and batch.mesh.shadow_mesh != null, "full shadow proxy")
			casters += batch.visible_instance_count
	_check(casters == 3, "distant shells retained once")
	_lods()
	_check(pool.instances() == state, "culling preserves simulation")
	var origin := pool.positions()[FRONT]
	var poses := view.placements(pool.instances(), FRONT)
	var hits := {}
	var gap := false
	var matched := 0
	for height: float in [.141, .237, .42, .63, .82, 1.1, 1.35, 1.55]:
		var entered := false
		var space := false
		for step in range(-48, 49):
			var at := origin + Vector3(0, height, step * .032)
			var from := at + Vector3.LEFT * 2.
			var to := at + Vector3.RIGHT * 2.
			var expected := view.reference(poses, from, to)
			var hit := pool.trace(from, to)
			if expected.is_empty():
				_check(hit.is_empty(), "ray through open space at %s" % at)
				space = entered
				continue
			if space and height < .3:
				gap = true
			entered = true
			if hit.is_empty():
				_check(false, "missed surface at %s" % at)
				continue
			_check(hit.swarm_id == pool.handle(FRONT) and hit.part == expected.part and
				expected.position.distance_to(hit.position) < .001 and hit.normal.x <= 0., "nearest R2 surface at %s" % at)
			matched += 1
			var key := "leg" if hit.organ > 0 else ("tail" if hit.organ == 0 else "body")
			if not hits.has(key) and (key != "body" or hit.part == 0):
				hit.start = from
				hit.end = to
				hits[key] = hit
	_check(gap and matched > 0, "bounded gap between feet")
	_check(hits.has_all(["leg", "tail", "body"]), "distinct organ and shell intersections")
	return hits

func _shoot(hit: Dictionary, amount: float, penetration: float) -> bool:
	return damage.hit(hit.swarm_id, hit.part, amount, hit.position, hit.normal, penetration, game.player)

func _injuries(hits: Dictionary) -> void:
	var id := pool.handle(FRONT)
	var hp := balance.ground_hp
	_check(_shoot(hits.body, .5, 0.), "ricochet")
	hp -= .5 * AsterDamage.MIN_FRACTION
	_check(is_equal_approx(pool.health(id), hp) and pool.wounds().is_empty(), "minimum damage without wound")
	_check(not _shoot(hits.body, 8., INF), "penetration")
	hp -= 8.
	view.update_instances(pool.instances())
	_check(is_equal_approx(pool.health(id), hp) and view._wounds.visible_instance_count == 1, "attached wound")
	var next: int = game.bug_fx._next_drop
	for i in 12:
		damage.advance(DT)
	_check(game.bug_fx._next_drop != next, "blood drip")
	var mask := 0
	for key: String in ["leg", "tail"]:
		var hit: Dictionary = hits[key]
		var strength := balance.leg_hp if key == "leg" else balance.tail_hp
		var armor := balance.ground_zone_armor[AsterDamage.Zone.LEG if key == "leg" else AsterDamage.Zone.TAIL]
		_shoot(hit, strength * .5 + armor, 0.)
		hp -= strength * .5
		_check(is_equal_approx(pool.health(id), hp) and int(pool.instances()[FRONT * 16 + 14]) == mask, key + " armor")
		for i in 12:
			damage.advance(DT)
		_shoot(hit, strength * .5, INF)
		hp -= strength * .5
		mask |= 1 << int(hit.organ)
		for i in 12:
			damage.advance(DT)
		var data := pool.instances()
		_check(int(data[FRONT * 16 + 14]) == mask and is_equal_approx(data[FRONT * 16 + 15], 1. - hp / balance.ground_hp), key + " loss")
		var after := pool.trace(hit.start, hit.end)
		_check(after.is_empty() or after.organ != hit.organ, key + " removed from trace")
		_rendered(key + " detached")
		_shoot(hit, 20., INF)
		_check(is_equal_approx(pool.health(id), hp), key + " stale part rejected")
	damage.hit(id, -1, 12., pool.aim(FRONT)[0], Vector3.UP, 2., game.player, true)
	hp -= AsterDamage.after_armor(12., balance.ground_zone_armor[AsterDamage.Zone.BODY], 2.)
	_check(is_equal_approx(pool.health(id), hp), "area uses body protection")

func _occlusion() -> void:
	for i in 12:
		damage.advance(DT)
	var id := pool.handle(FRONT)
	var rear := pool.handle(0)
	var pos := pool.positions()[FRONT]
	var front := pool.aim(FRONT)[0]
	var back := pool.aim(0)[0]
	var axis := front.direction_to(back)
	var from := front - axis * 2.
	var to := back + axis * 2.
	var hit := pool.trace(from, to)
	_check(hit.get("swarm_id") == id, "near fighter covers rear")
	if hit.is_empty():
		return
	_check(pool.trace(from, hit.position - axis * .01).is_empty(), "segment stops before surface")
	_shoot(hit, 1e5, INF)
	_shoot(hit, 1e5, INF)
	_check(deaths == [[id, game.player, false, pos]], "one synchronous death")
	_check(pool.falling_count() == 1 and pool.instances()[FRONT * 16 + 13] == 1., "death clip")
	_rendered("falling")
	_check(pool.trace(from, to).get("swarm_id") == rear, "same-step bullet reaches rear")
	for i in 30:
		pool.decay(DT)
	_check(pool.falling_count() == 0 and pool.instances().size() == 32 and pool.wounds().is_empty(), "removed corpse and wound")
	_rendered("expired")

func _burn() -> void:
	var id := pool.handle(2)
	var point := pool.aim(2)[0]
	var period := roundi(balance.incendiary_tick_period / DT)
	var duration := roundi(balance.incendiary_duration / DT)
	var hp := balance.ground_hp
	damage.ignite(id, point, Vector3.UP, game.player)
	for i in period - 1:
		damage.advance(DT)
	_check(pool.health(id) == hp, "no early fire damage")
	damage.ignite(id, point, Vector3.UP, game.core)
	game.effects.payload_fx.draw(game.effects, DT)
	_check(game.effects.payload_fx._light_count > 0, "native ember rendered")
	damage.advance(DT)
	_check(pool.health(id) == hp - balance.incendiary_tick_damage, "refresh keeps tick phase")
	for i in duration:
		damage.advance(DT)
	hp -= floori(float(duration + period - 1) / period) * balance.incendiary_tick_damage
	_check(pool.health(id) == hp and pool.embers(PackedInt64Array([id]))[1].is_zero_approx(), "fire expires")
	damage.hit(id, -1, hp - 1., Vector3.INF, Vector3.UP, INF)
	damage.ignite(id, point, Vector3.UP, game.player)
	damage.ignite(id, point, Vector3.UP, game.core)
	for i in period * 2:
		damage.advance(DT)
	_check(deaths.size() == 2 and deaths[1][0] == id and deaths[1][1] == game.core and not deaths[1][2], "burn payout to latest source")

func _reuse() -> bool:
	var old := pool.handle(0)
	var point := pool.aim(0)[0]
	damage.hit(old, -1, 12., point, Vector3.UP, INF, game.player, true)
	damage.ignite(old, point, Vector3.UP, game.player)
	if not _setup():
		return false
	var fresh := pool.handle(0)
	_check(fresh != old and pool.resolve(old) == -1 and pool.resolve(fresh) == 0, "generation changed")
	damage.hit(old, -1, 1e5, point, Vector3.UP, INF, game.player, true)
	damage.ignite(old, point, Vector3.UP, game.player)
	for i in 60:
		damage.advance(DT)
	game.effects.payload_fx.draw(game.effects, DT)
	_check(pool.health(fresh) == balance.ground_hp and pool.wounds().is_empty() and deaths.size() == 2 and
		game.effects.payload_fx._embers.is_empty(), "stale hit, fire and wounds cannot cross generation")
	_check(pool.instances()[FRONT * 16 + 14] == 0., "new limbs intact")
	return true

func _run() -> void:
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.process_mode = Node.PROCESS_MODE_DISABLED
	balance = game.balance
	damage.died.connect(_died)
	if _setup():
		var hits := _geometry()
		if hits.has_all(["leg", "tail", "body"]):
			_injuries(hits)
		_occlusion()
		_burn()
		_check(_reuse(), "second setup")
	else:
		_check(false, "initial setup")
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("SWARM DAMAGE CHECKS ", checks, " failures=", failures)
	quit(int(failures > 0))
