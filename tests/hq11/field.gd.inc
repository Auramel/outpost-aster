
# Diagnostic headless runs only. No changes to the measured application.
var _h11_query := KinematicCollision3D.new()
var _h11_wadi: FileAccess
var _h11 := {"survey":[], "offscreen_kills":0, "floor":0, "over4mm":0, "above4mm":0,
	"no_sand":0, "max_under_mm":0., "max_above_mm":0., "nearest":INF, "over4mm_direct":0}

func _h11_begin() -> void:
	if mode == "storm":
		_h11_wadi = FileAccess.open(out + ".wadi", FileAccess.WRITE)
		assert(_h11_wadi != null)
		_h11_wadi.store_var(["step", "actor", "generation", "phase", "state", "pos", "velocity",
			"slide", "on_floor", "sand_normal", "map_y", "short", "upper"])

func _h11_check(bug: AsterBug, lift: float, length: float) -> Array:
	var from := bug.global_transform
	from.origin.y += lift
	if not bug.test_move(from, Vector3.DOWN * length, _h11_query, bug.safe_margin):
		return []
	var p := from.origin + _h11_query.get_travel()
	return [p, _h11_query.get_normal(), bug._sand != null and bug._sand._sand.has(_h11_query.get_collider_rid()),
		_h11_query.get_collider_rid().get_id(), _h11_query.get_collider_shape_index()]

func _h11_floor(bug: AsterBug, phase: String, slide: bool) -> void:
	if _h11_wadi == null or absi(step - 9702) > 120 or bug.state == &"carried":
		return
	var p := bug.global_position
	var gap := Vector2(p.x + 34.45, p.z - 129.01).length()
	if gap > 6.:
		return
	var y := AsterRedCanyon.height(p.x, p.z, p.y)
	var short := _h11_check(bug, .05, .1)
	var upper := _h11_check(bug, maxf(0., y - p.y) + .50, maxf(0., y - p.y) + 1.)
	_h11_wadi.store_var([step, bug.get_instance_id(), bug.generation, phase, bug.state, p,
		bug.velocity, slide, bug.is_on_floor(), bug._sand_normal, y, short, upper])
	_h11.nearest = minf(_h11.nearest, gap)
	_h11.floor += 1
	if upper.is_empty() or not upper[2]:
		_h11.no_sand += 1
		return
	var dy: float = (upper[0].y - p.y) * 1000.
	_h11.max_under_mm = maxf(_h11.max_under_mm, dy)
	_h11.max_above_mm = maxf(_h11.max_above_mm, -dy)
	_h11.over4mm += int(dy >= 4.)
	_h11.above4mm += int(dy <= -4.)
	if phase == "post" and not slide and absf(dy) >= 4.:
		_h11.over4mm_direct += 1

func _h11_loss(bug: AsterBug) -> void:
	if not eye.is_position_in_frustum(bug.hit_point()):
		_h11.offscreen_kills += 1

func _h11_tick() -> void:
	if step < 10080 or step > 10920 or step % 120 != 0:
		return
	var row := {"step":step, "live":0, "processing":0, "frustum":0, "registered":0, "aim_hit":0,
		"offscreen_processing":0, "offscreen_registered":0, "offscreen_hit":0}
	var world := eye.get_world_3d()
	for actor: AsterBug in assault.enemies:
		if actor.hp <= 0.:
			continue
		row.live += 1
		var point := actor.hit_point()
		var inside := eye.is_position_in_frustum(point)
		var active := actor.is_physics_processing() and actor.can_process()
		row.processing += int(active)
		row.frustum += int(inside)
		row.offscreen_processing += int(active and not inside)
		var area := actor._direct_area
		if not area.is_inside_tree() or not (area.collision_layer & AsterArt.BUG_ORGAN):
			continue
		if PhysicsServer3D.area_get_space(area.get_rid()) != world.space:
			continue
		row.registered += 1
		row.offscreen_registered += int(not inside)
		# One exact ray per aim point. No trigger, projectile or damage.
		var hit := AsterBallistics.trace(world, EYE, point, COVER)
		if hit.get("collider") == actor:
			row.aim_hit += 1
			row.offscreen_hit += int(not inside)
	_h11.survey.append(row)

func _h11_finish() -> void:
	if _h11_wadi != null:
		_h11_wadi.close()
	if not is_finite(_h11.nearest):
		_h11.nearest = null
	_siege.h11 = _h11
	print("HQ11 FIELD ", JSON.stringify(_h11))
