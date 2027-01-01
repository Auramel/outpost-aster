extends SceneTree

const OUTPOST := preload("res://scenes/outpost.tscn")
const REVIEW := preload("res://scenes/map_review.tscn")
# Sand-patch centers from Source/floodlights.py, in glTF coordinates.
const SOURCE_EMITTERS := [
	Vector3(-54.00525, 38.83433, -.68313), Vector3(-25.14612, 34.39257, -.68030),
	Vector3(-17.48538, 16.58194, 22.40695), Vector3(1.48459, 16.59230, 22.41271),
	Vector3(13.03750, 26.65366, 17.15601), Vector3(24.10921, 26.65260, 18.89354), Vector3(35.22176, 26.64198, 17.53040),
]
const SOURCE_SPILL := [
	Vector3(-54.5, 0, 47.0), Vector3(-34.5, 0, 51.8), Vector3(-16.5, 0, 51.3), Vector3(.4, 0, 53.0),
	Vector3(16.1, 0, 54.4), Vector3(33.0, 0, 55.0), Vector3(52.7, 0, 48.3),
]

var _checks := 0
var _failures := 0

func _initialize() -> void:
	call_deferred(&"_run")

func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-canyon-lights-%d.cfg" % OS.get_process_id())
	var game := OUTPOST.instantiate() as AsterOutpost
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	await physics_frame
	await physics_frame
	_check_schedule(game.daylight)
	_check_film(game)
	_check_base_lighting(game)
	var rig := game.get_node_or_null("RedCanyonFloodlights") as Node3D
	_expect(rig != null, "match uses the Red Canyon floodlight fittings")
	if rig != null:
		_check_fittings(game, rig)
		_check_storm_shelter(game)
	current_scene = null
	game.free()
	var review := REVIEW.instantiate() as AsterOutpost
	root.add_child(review)
	current_scene = review
	await process_frame
	_check_base_lighting(review)
	var review_rig := review.get_node_or_null("RedCanyonFloodlights")
	_expect(review_rig != null and review_rig.find_children("CanyonFlood*", "SpotLight3D", true, false).size() == 7,
		"map review builds the same seven floodlights as a match")
	current_scene = null
	review.free()
	print("ASTER RED CANYON LIGHTS %d/%d" % [_checks - _failures, _checks])
	quit(int(_failures > 0))

func _check_schedule(cycle: AsterDaylight) -> void:
	for stamp in [0.0, 48.0, 149.99, 150.0, 252.0, 300.0, 348.0, 599.99, 600.0]:
		cycle.set_clock(stamp, true)
		var time := fposmod(stamp, 600.0)
		_expect(cycle.special_waves_available() == (time >= 150.0), "independent assault schedule at %s" % stamp)
		_expect(cycle.phase_remaining() > 0.0 and cycle.phase_remaining() <= cycle.phase_length(), "phase timer at %s" % stamp)
		_expect(is_zero_approx(cycle.moonlight * cycle.sunlight), "one direct source at %s" % stamp)
	cycle.set_clock(149.99)
	cycle.advance(.02)
	_expect(cycle.special_waves_available() and cycle.phase_title() == "ДЕНЬ", "specials unlock without waiting for the sky update")
	cycle.set_clock(599.99)
	cycle.advance(.02)
	_expect(not cycle.special_waves_available() and cycle.phase_title() == "РАССВЕТ", "wrap both clocks")

func _check_film(game: Node) -> void:
	var film: ColorRect = game.film
	var grade := film.material as ShaderMaterial
	var sky: AsterDaylight = game.daylight
	_expect(film.visible and film.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and film.get_parent() == game.hud.get_parent() and film.get_index() < game.hud.get_index(),
		"film is below the HUD and lets input through")
	sky.set_clock(AsterDaylight.BLUE_PEAK, true)
	var fill: Color = game.player.weapon_fill.light_color
	var far_limit := sky._environment.fog_depth_end
	_expect(is_equal_approx(grade.get_shader_parameter(&"moon"), 1.0)
		and fill.b > fill.r and sky._sun.light_color.b > sky._sun.light_color.r, "clear moon grades the scene and weapon")
	sky.storm_strength = 1.0
	sky.set_clock(AsterDaylight.BLUE_PEAK, true)
	_expect(is_zero_approx(grade.get_shader_parameter(&"moon")) and sky._environment.fog_depth_end < far_limit,
		"dust masks the lunar tint")
	sky.storm_strength = 0.0
	sky.set_clock(384.0, true)
	_expect(is_zero_approx(grade.get_shader_parameter(&"moon")) and game.player.weapon_fill.light_color != fill
		and is_equal_approx(sky._environment.fog_depth_end, far_limit), "moonset restores local lighting and clear range")

func _check_base_lighting(scene: AsterOutpost) -> void:
	var base := scene.get_node("RedCanyonFortress")
	var cycle := scene.daylight
	var bounce := scene.get_node("AuthoredNightPracticals/Moon • cliff bounce") as SpotLight3D
	cycle.set_clock(AsterDaylight.BLUE_PEAK)
	var peak := cycle._environment.ambient_light_energy
	_expect(cycle._sun.visible and bounce.visible and bounce.light_energy > 0.0
		and bounce not in cycle._fixtures, "moon and cliff reflection rise together in " + scene.name)
	cycle.set_clock(384.0)
	var floor_energy := cycle._environment.ambient_light_energy
	_expect(not cycle._sun.visible and not bounce.visible and is_zero_approx(bounce.light_energy)
		and floor_energy > 0.0 and floor_energy < peak * .25, "moonset leaves only faint ambient light in " + scene.name)
	cycle.set_clock(0.0)
	var rising := cycle._environment.ambient_light_energy
	cycle.set_clock(300.0)
	_expect(rising > floor_energy and rising < peak and cycle._environment.ambient_light_energy < rising,
		"dawn lifts ambient above the unlit horizon in " + scene.name)
	var deck := scene.get_node("AuthoredNightPracticals").find_children("DeckFill*", "OmniLight3D", true, false)
	var covered := not deck.is_empty()
	for point: Vector3 in [Vector3(0, 7, 0), Vector3(15.36, 8.3, -4.7), Vector3(-22, 7, 5), Vector3(21, 5, 11),
			Vector3(-16, 2.5, 18), Vector3(31, 16, -3), Vector3(8, 17, -24)]:
		var lit := false
		for fill: OmniLight3D in deck:
			if fill in cycle._fixtures and fill.visible and fill.light_energy > 0.0 and fill.global_position.distance_to(point) < fill.omni_range * .85:
				lit = true
		covered = covered and lit
	_expect(covered, "local fill reaches the court, lift, both walls and service decks in " + scene.name)
	var confined := true
	for fill: OmniLight3D in deck:
		confined = confined and not fill.shadow_enabled and fill.global_position.z + fill.omni_range < 30.0
	_expect(confined, "base fill ends before the canyon approaches in " + scene.name)
	# Four columns of nine LEDs were part of the bridge mesh, not Light3D nodes.
	var bridge := base.get_node("R5/BridgeStructure") as MeshInstance3D
	var body := scene.get_node("BridgeStructureCollision_Shape01") as StaticBody3D
	var hull := (body.get_child(0) as CollisionShape3D).shape as ConcavePolygonShape3D
	_expect(_clear_telemetry(bridge.mesh.get_faces()), "removed status indicators behind the screens in " + scene.name)
	_expect(_clear_telemetry(hull.get_faces()), "removed indicator collisions in " + scene.name)
	var lamps := base.find_children("*", "OmniLight3D", true, false)
	_expect(lamps.size() == 16 and base.find_children("ClinicLight_*", "OmniLight3D", true, false).size() == 4
		and base.find_children("OpsRoom_*", "OmniLight3D", true, false).size() == 8
		and scene.find_children("OpsRoom_Communications*", "", true, false).is_empty()
		and base.find_children("OpsRoom_Telemetry*", "OmniLight3D", true, false).is_empty()
		and base.find_children("RouteLamp_*", "OmniLight3D", true, false).is_empty()
		and base.find_children("R5Depot_Light_*", "OmniLight3D", true, false).size() == 4,
		"clinic, bridge and depot lights appear once, removed stair and telemetry lights are absent in " + scene.name)
	scene.daylight.set_clock(75.0)
	var energy := {}
	for lamp: OmniLight3D in lamps:
		energy[lamp] = lamp.light_energy
	scene.daylight.set_clock(384.0)
	var controlled := true
	for lamp: OmniLight3D in lamps:
		controlled = controlled and lamp.visible and lamp in scene.daylight._fixtures \
			and energy[lamp] > 0.0 and lamp.light_energy > energy[lamp]
	_expect(controlled, "all fortress lamps follow both lunar phases in " + scene.name)

func _clear_telemetry(faces: PackedVector3Array) -> bool:
	const FORMER_BANK := AABB(Vector3(9.78, 16.4, 1.8), Vector3(.06, 1.19, 3.78))
	for point in faces:
		if FORMER_BANK.has_point(point) or AABB(Vector3(22.75,16.3,.89),Vector3(.75,1.56,4.83)).has_point(point):
			return false
	return not faces.is_empty()

func _check_fittings(game: AsterOutpost, rig: Node3D) -> void:
	var lamps := rig.find_children("CanyonFlood*", "SpotLight3D", true, false)
	_expect(lamps.size() == 7 and rig.find_children("Mount*", "MeshInstance3D", true, false).size() == 7
		and rig.find_children("Optic*", "MeshInstance3D", true, false).size() == 7,
		"seven native lamps use fourteen supplied hardware meshes")
	if lamps.size() != SOURCE_EMITTERS.size():
		return
	for index in range(lamps.size()):
		var light := lamps[index] as SpotLight3D
		var point: Vector3 = light.get_meta(&"red_canyon_target")
		var expected := AsterRedCanyon.authored(SOURCE_SPILL[index])
		var axis := light.global_position.direction_to(expected)
		var contact := AsterArt.ray(game.get_world_3d(), light.global_position, expected + axis * 2.0,
			AsterArt.SOLID | AsterArt.TURRET_FIRE_COVER)
		var reaches_sand: bool = (not contact.is_empty() and contact.position.distance_to(expected) < .75
			and contact.collider.get_meta(AsterArt.FOOTSTEP_SURFACE, &"") == &"sand")
		var source_origin := AsterRedCanyon.authored(SOURCE_EMITTERS[index])
		var mounted := light.global_position.distance_to(source_origin) < .001
		if index == 0:
			var drum_lamp := rig.get_node("Lamp01") as Node3D
			var new_anchor := AsterRedCanyon.authored(Vector3(-54.0,
				AsterCanyonFortress.west_crown_source_height(40.0), -3.207))
			mounted = (drum_lamp.global_position.distance_to(new_anchor) < .001
				and light.global_position.distance_to(new_anchor) < 1.7)
		_expect(light in game.daylight._fixtures and light.has_meta(&"night_glass") and reaches_sand
			and mounted
			and point.distance_to(expected) < .001 and axis.dot(-light.global_basis.z) > .99999
			and light.spot_range > light.global_position.distance_to(expected),
			"%s preserves the source aim and reaches its patch of sand" % light.name)
		if not reaches_sand:
			print("  target=", expected, " contact=", contact.get("position", Vector3.INF), " collider=", contact.get("collider", null))
	for profile in [AsterGraphics.Quality.LOW, AsterGraphics.Quality.MEDIUM, AsterGraphics.Quality.HIGH, AsterGraphics.Quality.ULTRA]:
		game.daylight.apply_graphics(AsterGraphics.profile(profile))
		var shadow := 0
		var shafts := 0
		for node in lamps:
			var light := node as SpotLight3D
			var beam: MeshInstance3D = light.get_meta(&"red_canyon_shaft")
			shadow += int(light.shadow_enabled)
			shafts += int(beam.visible)
		_expect(shadow == [0, 0, 4, 7][profile]
			and shafts == (7 if profile >= AsterGraphics.Quality.HIGH and AsterGraphics.forward_plus() else 0),
			"profile %d keeps the expected shadow and dust budgets" % profile)
	game.daylight.set_clock(75.0)
	var bright: float = lamps[0].light_energy
	_expect(not game.daylight.dark and game.daylight.phase_length() == 204.0 and bright > 0.0
		and lamps.all(func(light: SpotLight3D) -> bool: return light.visible and light.light_energy > 0.0),
		"all spots remain active in the daylight")
	game.daylight.set_clock(384.0)
	_expect(game.daylight.dark and game.daylight.phase_length() == 252.0 and lamps[0].light_energy > bright
		and lamps.all(func(light: SpotLight3D) -> bool: return light.visible and light.light_energy > 0.0),
		"all spots brighten in the deep night")
	var beam: MeshInstance3D = lamps[0].get_meta(&"red_canyon_shaft")
	var material := beam.material_override as ShaderMaterial
	var clear_scatter: float = material.get_shader_parameter(&"scattering")
	var clear_reach: float = material.get_shader_parameter(&"draw_distance")
	game.daylight._storm_wait = 0.0
	game.daylight.advance(.1)
	game.daylight.advance(5.1)
	var storm_scatter: float = material.get_shader_parameter(&"scattering")
	var storm_reach: float = material.get_shader_parameter(&"draw_distance")
	_expect(game.daylight.storm_active() and game.daylight.storm_strength >= .99
		and (storm_scatter < clear_scatter and storm_reach < clear_reach if beam.visible else is_equal_approx(storm_scatter, clear_scatter)),
		"stock weather controls dust scattering and visible reach")

func _check_storm_shelter(game: Node) -> void:
	var weather: AsterDaylight = game.daylight
	var dust: AsterBattleDust = game.dust
	var eye: Camera3D = game.player.eye
	var rooms := {
		"port window": Vector3(13.02, 17.39, 10.48), "starboard window": Vector3(20.37, 17.73, 9.16),
		"drone deck doorway inside": Vector3(24.35, 17.73, 4.381),
		"consoles": Vector3(16.64, 17.73, 7.36), "upper lift": Vector3(15.36, 17.73, -5.10),
		"lower lift": Vector3(15.36, 8.57, -4.92), "ward": Vector3(-7.05, 8.59, -11.0),
		"clinic canopy": Vector3(-7.64, 8.59, -4.25), "west walkway": Vector3(-11, 8.57, -2),
		"gate passage": Vector3(0, 1.56, 13.8), "ramp": Vector3(0, 3.8, 8),
		"supply": Vector3(0, 8.57, -7),
	}
	var far_limit := weather._environment.fog_depth_end
	var detection := weather.turret_detection_range(120.0)
	for spot: String in rooms:
		eye.global_position = rooms[spot]
		dust.storm(.3, eye)
		weather.advance(.3)
		_expect(weather.sheltered and weather._environment.fog_depth_begin >= 20.0
			and not dust._storm_path_clear(eye.global_position, 1.0, .35), spot + " excludes airborne sand")
	_expect(is_equal_approx(weather._environment.fog_depth_end, far_limit)
		and is_equal_approx(weather.turret_detection_range(120.0), detection),
		"sheltering keeps exterior storm visibility and detection limits")
	for point in [Vector3(0, 8.57, .196), Vector3(31.4, 17.75, -1.69), Vector3(0, 1.55, 40)]:
		eye.global_position = point
		dust.storm(.3, eye)
		weather.advance(.3)
		_expect(not weather.sheltered and is_equal_approx(weather._environment.fog_depth_begin, 4.0),
			"storm resumes in open air at " + str(point))
	_expect(dust._storm_path_clear(Vector3(0, 17.5, 33), 3.5, 1.2), "wind blows outside the bridge")
	_expect(not dust._storm_path_clear(Vector3(11, 17.4, 17), 3.5, 1.2),
		"expanding edges cannot graze the bridge even when the centre starts outside")
	_expect(not dust._storm_path_clear(Vector3(1, 17.4, 5), .7, 1.2),
		"wind cannot transport a cloud through the side window")

func _expect(condition: bool, label: String) -> void:
	_checks += 1
	_failures += int(not condition)
	print("PASS " if condition else "FAIL ", label)
