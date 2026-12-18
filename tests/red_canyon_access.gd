extends SceneTree

# The command stair joins the lift on the right, and the deck has a notch and
# two diagonal returns. Sliding along a rail can legitimately change direction.
const FLIGHT_EDGE := [
	Vector2(25.14, 8.01), Vector2(34.20, 8.01), Vector2(36.62, 6.12),
	Vector2(36.62, 1.71), Vector2(35.65, .68), Vector2(36.48, -.26),
	Vector2(36.48, -7.03), Vector2(36.10, -7.41), Vector2(25.54, -7.41),
	Vector2(25.14, -7.02),
]
const SPIRE_EDGE := [
	Vector2(-2.65, -18.86), Vector2(-2.65, -9.28), Vector2(-1.97, -8.28),
	Vector2(5.08, -8.28), Vector2(5.77, -9.28), Vector2(5.77, -9.82),
	Vector2(6.02, -9.82), Vector2(6.59, -9.04), Vector2(14.11, -9.04),
	Vector2(14.76, -9.96), Vector2(14.76, -18.59), Vector2(14.48, -18.86),
]


var game: Node3D
var player: AsterPlayer
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-r4-guards-%d.cfg" % OS.get_process_id())
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player = game.player
	await _frames(3)
	_check_sockets()
	_check_command_room()
	_check_court_edge()
	await _walk("Court to command wall", Vector3(7.5, 7.02, 1.4585), Vector3(9.82, 7.02, 1.4585))
	for offset in [-.70, 0.0, .70]:
		await _walk("drone deck", Vector3(24.28, 16.1824, 4.381 + offset), Vector3(27.4, 16.1928, 4.381 + offset))
	await _walk("east", Vector3(30.36, 5.296, -1.64), Vector3(37.52, 5.296, -1.64))
	await _walk("rear", Vector3(-27.8, 16.86, -24.33), Vector3(33.18, 16.86, -24.33))
	for data: Array in [
		["Clinic steps", Vector3(-9.45, 11.38, -2.61), Vector3(-8.1, 11.38, -3.95)],
		["Clinic stairs", Vector3(-10.95, 12.17, -2.61), Vector3(-11.82, 12.17, -3.95)],
		["Clinic lower", Vector3(-5.15, 9.68, -2.55), Vector3(-5.15, 9.68, -3.95)],
		["Clinic diagonal", Vector3(-5.15, 9.68, -2.55), Vector3(-5.98, 9.68, -3.95)],
		["Clinic upper", Vector3(-12.29, 12.324, -1.91), Vector3(-12.29, 12.324, -3.95)],
		["Clinic seam", Vector3(-12.29, 12.324, -1.91), Vector3(-13.27, 12.324, -3.95)],
		["Command top stairs", Vector3(11.9, 16.18, -4.18), Vector3(12.32, 16.18, -5.64)],
		["Command gallery", Vector3(15.74, 16.19, -4.22), Vector3(14.55, 16.19, -5.58)],
		["Command seam", Vector3(12.9, 16.196, -3.13), Vector3(13.71, 16.196, -5.63)],
		["Command 4", Vector3(12.80, 13.137, -3.13), Vector3(12.80, 13.137, -5.63)],
		["Command 4 diagonal", Vector3(12.80, 13.137, -3.13), Vector3(13.71, 13.137, -5.63)],
		["Command 5", Vector3(7.84, 14.667, -3.13), Vector3(7.84, 14.667, -5.63)],
		["Command 6", Vector3(12.9, 16.196, -3.13), Vector3(12.9, 16.196, -5.63)],
		["Command 6 diagonal", Vector3(12.9, 16.196, -3.13), Vector3(14.20, 16.196, -5.63)],
		["East", Vector3(37.0, 5.296, -1.04), Vector3(37.0, 5.296, -3.32)],
		["East end", Vector3(37.0, 5.296, -1.04), Vector3(38.37, 5.296, -3.32)],
		["Flight notch forward", Vector3(34.15, 16.20, 1.9), Vector3(36.16, 16.20, 1.23)],
		["Flight notch aft", Vector3(34.15, 16.20, -1.7), Vector3(36.15, 16.20, .12)],
		["Flight aft return", Vector3(27.5, 16.20, -6.69), Vector3(25.46, 16.20, -7.12)],
		["Flight front", Vector3(31.5, 16.20, 5.50), Vector3(31.5, 16.20, 8.01)],
		["Flight chamfer", Vector3(33.8, 16.20, 5.05), Vector3(35.39, 16.20, 7.05)],
		["Flight notch", Vector3(33.9, 16.20, .71), Vector3(35.65, 16.20, .68)],
		["Flight front corner", Vector3(27.30, 16.20, 6.17), Vector3(25.60, 16.20, 8.0)],
		["Flight rear chamfer", Vector3(34.56, 16.20, -5.24), Vector3(36.32, 16.20, -7.22)],
		["Flight rear", Vector3(32, 16.20, -5.42), Vector3(32, 16.20, -7.41)],
		["Flight end", Vector3(27.5, 16.20, -3.50), Vector3(25.14, 16.20, -3.50)],
		["Gallery", Vector3(9.36, 16.86, -24.31), Vector3(9.36, 16.86, -26.59)],
		["Spire left", Vector3(-.25, 13.333, -10.65), Vector3(-2.31, 13.333, -8.78)],
		["Spire chamfer", Vector3(3.64, 13.333, -10.41), Vector3(5.43, 13.333, -8.78)],
		["Spire seam", Vector3(5.91, 13.333, -12.05), Vector3(5.91, 13.333, -9.82)],
		["Spire right", Vector3(7.71, 13.333, -11.21), Vector3(6.31, 13.333, -9.43)],
		["Spire rear", Vector3(10, 13.333, -16.37), Vector3(10, 13.333, -18.86)],
		["West centre", Vector3(-19.1, 12.324, 4.65), Vector3(-21.47, 12.324, 4.65)],
		["West left", Vector3(-19.1, 12.324, 4.65), Vector3(-21.47, 12.324, 3.20)],
		["West right", Vector3(-19.1, 12.324, 4.65), Vector3(-21.47, 12.324, 6.21)],
	]:
		await _jump(data[0], data[1], data[2])
	print("R4 GUARDS checks=", checks, " failures=", failures)
	current_scene = null
	game.queue_free()
	await process_frame
	# Fixed-step headless tests outrun the audio mixer. Let the final playback
	# handles retire before Godot checks the resource list.
	for frame in range(8):
		OS.delay_msec(12)
		await process_frame
	quit(int(failures > 0))


func _span(center: Vector3, axis: Vector3) -> float:
	var world := game.get_world_3d()
	var low := AsterArt.ray(world, center, center - axis * 3.0, AsterArt.SOLID)
	var high := AsterArt.ray(world, center, center + axis * 3.0, AsterArt.SOLID)
	if low.is_empty() or high.is_empty():
		return 0.0
	return high.position.distance_to(low.position)


func _check_command_room() -> void:
	var main := Vector3(16.875, 17, -1.025)
	var deck := Vector3(25.43, 17, 4.381)
	var width := _span(main, Vector3.RIGHT)
	var height := _span(main, Vector3.UP)
	_expect(width > 2.27 and absf(_span(deck, Vector3.BACK) - width) < .002, "matching entry widths")
	_expect(height > 1.93 and absf(_span(deck, Vector3.UP) - height) < .002, "matching entry heights")
	for spot: Vector3 in [Vector3(14, 17, 6.6), Vector3(24.1, 17, 4.381)]:
		_expect(absf(_span(spot, Vector3.UP) - 2.5604) < .002, "raised command ceiling at " + str(spot))


func _check_court_edge() -> void:
	var world := game.get_world_3d()
	# Follow the sloping wall, its buttress and the gaps between the posts.
	for z in [1.01, 1.4585, 2.1, 2.3, 3.8, 5.1, 5.8, 6.65, 7.15]:
		var start := Vector3(8.82, 7.04, z)
		var wall := AsterArt.ray(world, start, start + Vector3.RIGHT * 3.0, AsterArt.SOLID)
		var supported := not wall.is_empty()
		while supported and start.x < wall.position.x - .01:
			var floor_hit := AsterArt.ray(world, start, start + Vector3.DOWN * .05, AsterArt.SOLID)
			supported = not floor_hit.is_empty() and absf(floor_hit.position.y - 7.02) < .002
			start.x += .02
		_expect(supported, "Court floor reaches the command wall at Z=" + str(z))


func _check_sockets() -> void:
	# Use the R4 footprint of each family. Sample each ring against the actual
	# collision layer after the game has mounted the destructible sections.
	var radii := [0.0, .65835, .99985, .9325, .6462, 1.8463]
	var world := game.get_world_3d()
	var samples := 0
	for site: Dictionary in AsterOutpost.DEFENSE_POSITIONS.data:
		var center := Vector3(site.godot_m[0], site.godot_m[1], site.godot_m[2])
		var radius: float = radii[int(site.tier)]
		var misses := 0
		var deviation := 0.0
		for ray in range(24):
			var along := Vector3.RIGHT.rotated(Vector3.UP, PI * (ray + .33) / 12.0)
			for offset in range(1, 21):
				var point := center + along * radius * (offset / 20.0)
				var hit := AsterArt.ray(world, point + Vector3.UP * .15, point - Vector3.UP * .15, AsterArt.SOLID)
				samples += 1
				if hit.is_empty():
					misses += 1
				else:
					deviation = maxf(deviation, absf(hit.position.y - center.y))
		_expect(misses == 0 and deviation < .002, "%s missing %d, max error %.6f m" % [site.id, misses, deviation])
	_expect(samples == 11040, "All 23 socket footprints sampled")


func _warp(start: Vector3) -> void:
	player.velocity = Vector3.ZERO
	player.global_position = start + Vector3.UP * .05
	await _frames(9)


func _walk(label: String, start: Vector3, finish: Vector3) -> void:
	await _warp(start)
	for target: Vector3 in [finish, start]:
		Input.action_press(&"forward")
		var grounded := true
		var budget := ceili(start.distance_to(finish) * 12.0) + 60
		for tick in range(budget):
			var diff := AsterArt.horizontal(target - player.global_position)
			if diff.length() < .58:
				break
			player.rotation.y = atan2(-diff.x, -diff.z)
			await physics_frame
			grounded = grounded and player.is_on_floor()
		Input.action_release(&"forward")
		await _frames(14)
		var pos := player.global_position
		_expect(grounded and pos.distance_to(target) < .20, "%s -> %s actual %s" % [label, target, pos])


func _inside(zone: String, p: Vector3) -> bool:
	match zone:
		"West":
			return p.x > -21.33 and p.z > 3.03 and p.z < 6.38 and p.y > 12.15
		"East":
			return p.x < 38.37 and p.z > -3.32 and p.y > 5.12
		"Gallery":
			return p.z > -26.59 and p.y > 16.68
		"Clinic":
			return p.x > -13.33 and p.x < -4.20 and p.z > -3.95 and p.y > 9.5
		"Flight":
			return p.y > 16.0 and Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), FLIGHT_EDGE)
		"Command":
			return p.x > 6.83 and p.y > 12.98 and (p.z > -5.63 or p.x > 14.47)
		"Spire":
			return p.y > 13.16 and Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), SPIRE_EDGE)
	return false


func _jump(label: String, start: Vector3, end: Vector3) -> void:
	await _warp(start)
	var zone := label.get_slice(" ", 0)
	var direction := start.direction_to(end)
	player.rotation.y = atan2(-direction.x, -direction.z)
	var inside := player.is_on_floor()
	var jumps := 0
	var sprint := false
	var crouch := false
	Input.action_press(&"forward")
	Input.action_press(&"sprint")
	for tick in range(175):
		if tick in [9, 55, 103]:
			Input.action_press(&"jump")
		if tick in [10, 56, 104]:
			Input.action_release(&"jump")
		if tick == 155:
			Input.action_press(&"crouch")
		await physics_frame
		sprint = sprint or player.sprinting
		crouch = crouch or player.crouching
		if tick in [10, 56, 104] and player.velocity.y > 0.0:
			jumps += 1
		if inside and not _inside(zone, player.global_position):
			print("Crossed ", label, " at frame ", tick, " position ", player.global_position)
			inside = false
	Input.action_release(&"forward")
	Input.action_release(&"sprint")
	Input.action_release(&"crouch")
	await _frames(15)
	_expect(inside and sprint and crouch and jumps >= 2 and player.is_on_floor(),
		"%s position %s jumps %s sprint %s crouch %s" % [label, player.global_position, jumps, sprint, crouch])


func _frames(count: int) -> void:
	for frame in range(count):
		await physics_frame


func _expect(condition: bool, label: String) -> void:
	checks += 1
	failures += int(not condition)
	print("%s %s" % ["PASS" if condition else "FAIL", label])
