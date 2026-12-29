extends SceneTree

# The reference uses the indexed surface triangles, never collision geometry.
# Pixel centres on a square orthographic grid, one-pixel silhouette band reported separately.
const GAME := preload("res://scenes/outpost.tscn")
const Kind = AsterBug.Kind
const SIZE := 120
const VIEWS := {
	"front": Vector3.BACK, "left": Vector3.RIGHT, "back": Vector3.FORWARD,
	"right": Vector3.LEFT, "wall": Vector3(.38, -.78, 1.0),
}
const SITE := Vector3(0, 10, 35)
const ORIGIN_DISTANCE := 14.0
const ID_STRIDE := 32

var game: Node
var out: String
var failed := false
var meshes := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--capture-dir" not in args:
		quit(2)
		return
	out = args[args.find("--capture-dir")+1]
	DirAccess.make_dir_recursive_absolute(out)
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-silhouette-%d.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	seed(723)
	game = GAME.instantiate()
	root.add_child(game)
	game.assault.set_physics_process(false)
	game.set_physics_process(false)
	game.set_process(false)
	game.environment_audio.set_process(false)
	await physics_frame
	for kind in Kind.size():
		var poses := ["walk","windup","strike"]
		match kind:
			Kind.FLYER, Kind.KAMIKAZE:
				poses = ["cruise","dive","launch","damaged_wing"]
			Kind.TRANSPORTER:
				poses = ["cruise","carry","launch","damaged_wing"]
			Kind.RAM:
				poses = ["walk","dig","ram_windup","ram_charge"]
			Kind.TANK:
				poses = ["cave","walk","strike"]
			Kind.CATAPULT:
				poses = ["walk","catapult_dig","catapult_throw"]
			Kind.SHOOTER:
				poses = ["walk","shooter_aim","strike"]
			Kind.GROUND:
				poses.append("lost_leg")
		if kind >= Kind.REAPER:
			poses = ["phase0","phase1","phase2"]
		for pose in poses:
			var actors := _place(kind,pose)
			await physics_frame
			await physics_frame
			for subject in actors:
				subject.force_update_transform()
				for area: Area3D in subject.find_children("*","Area3D",true,false):
					area.force_update_transform()
			var parts := _parts(actors)
			for view in VIEWS:
				_inspect(actors,parts,pose,view)
			print("ASTER SILHOUETTE ", AsterFaunaModels.FAMILIES[kind]," ",pose," views=",VIEWS.size())
			if pose == "carry":
				(actors[0] as AsterSpecialFlyer)._release(1.2)
			for actor in actors:
				actor.awards_kill = false
				game.assault._remove_enemy(actor)
				actor.free()
			if failed:
				quit(1)
				return
	game.free()
	quit()

func _place(kind: int, pose: String) -> Array[AsterBug]:
	var actor: AsterBug = game.assault.spawn_enemy(SITE,kind)
	var actors: Array[AsterBug] = [actor]
	actor.set_physics_process(false)
	actor._phase = .28
	actor._stride_phase = .34
	actor.rotation.y = .37
	actor.velocity = Vector3(0,0,-2.8)
	if actor.rig != null:
		var times := [.08, .39, .74]
		match kind:
			Kind.REAPER: times = [.08, 1.5, 2.5]
			Kind.STARBREAKER: times = [.08, 62. / 24., 3.15]
			Kind.STORMCALLER: times = [.08, 43. / 24., 3.7]
		actor.rig.pose(times[int(pose.right(1))])
		return actors
	# Changing capsule dimensions invalidates the previous support. Fit
	# first, then supply the same flat test floor for every planted clip.
	if pose == "cave":
		(actor as AsterSpecialBug)._fit_tank(true)
	if actor._run_clip != null:
		actor._sand_normal = Vector3.UP
		actor._sand_stride = .05
	var ticks := 1
	match pose:
		"walk":
			actor._stride_weight = 1.0
		"cave":
			actor.state = &"incoming"
		"windup":
			actor.velocity = Vector3.ZERO
			actor._attack_target = game.player
			actor._windup_left = .031
		"strike":
			actor.velocity = Vector3.ZERO
			actor._strike_left = .23
			actor._melee_strike = true
		"dig":
			actor.state = &"dig"
			actor.velocity = Vector3.ZERO
			(actor as AsterSpecialBug)._action_left = game.balance.ram_dig_time * .5
		"ram_charge","ram_windup":
			actor.state = StringName(pose)
			actor.velocity = Vector3.FORWARD * 6.0 if pose == "ram_charge" else Vector3.ZERO
		"catapult_dig","catapult_throw","shooter_aim":
			var special := actor as AsterSpecialBug
			actor.velocity = Vector3.ZERO
			actor.state = StringName(pose)
			special._action_left = .062
			if kind == Kind.CATAPULT:
				if pose == "catapult_dig":
					special._action_left = AsterSpecialBug.DIG_TIME * .5
				special._rock.show()
		"cruise","dive":
			actor.state = StringName(pose)
			actor._phase = .11 if pose == "cruise" else -.69
			actor.velocity = Vector3(1,-5,-5) if pose == "dive" else Vector3(0,0,-4)
			ticks = 10 if pose == "dive" else 1
		"launch":
			(actor as AsterFlyingBug).launch_from_nest()
			actor.velocity = Vector3.ZERO
		"damaged_wing","lost_leg":
			var zone := AsterDamage.Zone.WING if pose == "damaged_wing" else AsterDamage.Zone.LEG
			for organ in actor._organs:
				if organ.zone == zone:
					actor._damage_organ(organ,organ.hp * .75 if zone == AsterDamage.Zone.WING else organ.hp)
					break
		"carry":
			var passenger: AsterBug = game.assault.spawn_enemy(SITE,Kind.GROUND)
			passenger.set_physics_process(false)
			passenger._phase = .64
			passenger._stride_phase = .34
			var carrier := actor as AsterSpecialFlyer
			carrier._passenger = passenger
			passenger.transport = carrier
			passenger.begin_carry()
			carrier.state = &"transport_delivery"
			carrier._hold_passenger()
			actors.append(passenger)
			ticks = 15
	for tick in ticks:
		for bug in actors:
			bug._update_pose(1.0/60.0)
	return actors

# Read the render buffers directly. Mesh.get_faces() rounds vertices when building its TriangleMesh.
func _triangles(mesh: Mesh) -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if arrays[Mesh.ARRAY_INDEX] == null:
			points.append_array(vertices)
		else:
			for index in arrays[Mesh.ARRAY_INDEX]:
				points.append(vertices[index])
	return points

func _parts(actors: Array[AsterBug]) -> Array:
	var result := []
	for slot in actors.size():
		var actor := actors[slot]
		var ids := {}
		for i in actor._organs.size():
			for visual in actor._organs[i].visuals:
				ids[visual] = i
		for part: MeshInstance3D in actor._look.find_children("*","MeshInstance3D",true,false):
			if not part.is_visible_in_tree():
				continue
			var module: StringName = part.get_parent().name if actor.rig != null else AsterFaunaModels._cache[actor.kind].find_key(part.mesh)
			var key := String(module)
			if key in ["Jaw","Fore","Mid","Hind","WingPrimary","WingTrailing","GripFore","GripRear","FlightLegs","Fork","Hammer","Talon"]:
				key += "_L" if part.basis.determinant() < 0 else "_R"
			var index: int = ids.get(part,-1)
			var zone: String = AsterDamage.Zone.keys()[actor._organs[index].zone] if index >= 0 else "BODY"
			if not meshes.has(part.mesh):
				meshes[part.mesh] = _triangles(part.mesh)
			var points: PackedVector3Array = part.global_transform * meshes[part.mesh]
			result.append({"slot":slot, "part":key, "id":slot*ID_STRIDE+index+2, "zone":zone, "points":points, "mesh":part})
	return result

func _inspect(actors: Array[AsterBug], parts: Array, pose: String, view: String) -> void:
	var actor := actors[0]
	var direction: Vector3 = (actor.global_basis * VIEWS[view]).normalized()
	var across := direction.cross(Vector3.UP).normalized()
	var down := direction.cross(across).normalized()
	var axes := Basis(across,down,direction)
	var world := actor.get_world_3d()
	var projection := Transform3D(axes,SITE).affine_inverse()
	var projected := []
	var bounds := AABB()
	var metadata := []
	var by_mesh := {}
	for part in parts:
		var points: PackedVector3Array = projection * part.points
		for point in points:
			bounds = bounds.expand(point)
		projected.append(points)
		by_mesh[part.mesh] = projected.size()
		metadata.append({"slot":part.slot, "part":part.part, "id":part.id, "zone":part.zone})
	var center := bounds.get_center()
	var span := maxf(bounds.size.x,bounds.size.y)
	var pitch := (span + maxf(.72,span*.22)) / SIZE
	var start := center - Vector3.ONE * (SIZE-1) * pitch * .5
	start.z = -ORIGIN_DISTANCE
	var origin := SITE + axes * start
	var depth := PackedFloat32Array()
	var reference := PackedByteArray()
	var actual := PackedByteArray()
	var distance := PackedFloat32Array()
	var normals := PackedVector3Array()
	var angle := PackedFloat32Array()
	var surface := PackedByteArray()
	depth.resize(SIZE*SIZE)
	depth.fill(INF)
	reference.resize(SIZE*SIZE)
	actual.resize(SIZE*SIZE)
	distance.resize(SIZE*SIZE)
	normals.resize(SIZE*SIZE)
	angle.resize(SIZE*SIZE)
	surface.resize(SIZE*SIZE)
	var grid := Transform3D(Basis.IDENTITY,-start).scaled(Vector3(1.0/pitch,1.0/pitch,1.0))
	for i in projected.size():
		_raster(grid * projected[i],i+1,depth,reference,normals,pitch)
	for y in SIZE:
		for x in SIZE:
			var pixel := x+y*SIZE
			var from := origin + across * (x*pitch) + down * (y*pitch)
			var hit := AsterBallistics.trace(world,from,from+direction*2.0*ORIGIN_DISTANCE,AsterArt.ENEMY)
			if hit.is_empty():
				continue
			var collider: CollisionObject3D = hit.collider
			var target: Node = collider if collider is AsterBug else AsterArt.hit_target(collider)
			var slot := actors.find(target)
			if slot == -1 or not hit.normal.is_finite() or not hit.position.is_finite():
				printerr("FAIL foreign target or invalid hit ",hit)
				failed = true
				return
			actual[pixel] = slot*ID_STRIDE+int(hit.get("organ",collider.get_meta(&"organ",-1)))+2
			distance[pixel] = direction.dot(hit.position-from)
			surface[pixel] = by_mesh.get(hit.get("surface"),0)
			if reference[pixel]:
				angle[pixel] = rad_to_deg((axes * normals[pixel]).angle_to(hit.normal))
	var family: String = AsterFaunaModels.FAMILIES[actor.kind]
	var file := FileAccess.open(out.path_join("-".join([family,pose,view])+".bin"),FileAccess.WRITE)
	file.store_line(JSON.stringify({"kind":family,"pose":pose,"view":view,"size":SIZE,"parts":metadata,
		"pitch":pitch,"from":[origin.x,origin.y,origin.z],"x":[across.x,across.y,across.z],
		"y":[down.x,down.y,down.z],"direction":[direction.x,direction.y,direction.z]}))
	file.store_buffer(reference)
	file.store_buffer(actual)
	file.store_buffer(depth.to_byte_array())
	file.store_buffer(distance.to_byte_array())
	file.store_buffer(angle.to_byte_array())
	file.store_buffer(surface)
	file.close()

# Orthographic interpolation in screen space. Keep the foremost material surface, including two-sided wings.
func _raster(points: PackedVector3Array, part: int, depth: PackedFloat32Array, reference: PackedByteArray,
		normals: PackedVector3Array, pitch: float) -> void:
	for i in range(0,points.size(),3):
		var a := points[i]
		var b := points[i+1]
		var c := points[i+2]
		var x0 := maxi(0,ceili(minf(a.x,minf(b.x,c.x))))
		var x1 := mini(SIZE-1,floori(maxf(a.x,maxf(b.x,c.x))))
		var y0 := maxi(0,ceili(minf(a.y,minf(b.y,c.y))))
		var y1 := mini(SIZE-1,floori(maxf(a.y,maxf(b.y,c.y))))
		if x1 < x0 or y1 < y0:
			continue
		var ab := b-a
		var ac := c-a
		var det := ab.x*ac.y-ab.y*ac.x
		if absf(det) < 1e-10:
			continue
		var normal := (ab.cross(ac) * Vector3(1.0,1.0,pitch)).normalized()
		if normal.z > 0:
			normal = -normal
		for y in range(y0,y1+1):
			for x in range(x0,x1+1):
				var u := ((x-a.x)*ac.y-(y-a.y)*ac.x)/det
				var v := ((y-a.y)*ab.x-(x-a.x)*ab.y)/det
				if u < 0 or v < 0 or u+v > 1:
					continue
				var t := a.z+u*ab.z+v*ac.z
				var pixel := x+y*SIZE
				if t < depth[pixel]:
					depth[pixel] = t
					reference[pixel] = part
					normals[pixel] = normal
