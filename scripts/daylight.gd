class_name AsterDaylight
extends Node3D

const LIGHT_NIGHT_LENGTH := 150.0
const DARK_NIGHT_LENGTH := 450.0
const CYCLE_LENGTH := LIGHT_NIGHT_LENGTH + DARK_NIGHT_LENGTH
const LIGHT_NIGHT_TITLE := "СВЕТЛАЯ НОЧЬ"
const DARK_NIGHT_TITLE := "НОЧЬ"
const MOON_ARC_MARGIN := 38.0
const MOON_ALBEDO := preload("res://assets/art/moon_albedo.jpg")
const SKY_SHADER := preload("res://assets/art/canyon_sky.gdshader")
const HORIZON_SHADER := preload("res://assets/art/canyon_horizon.gdshader")

var elapsed := 0.0
var dark := false
var storm_strength := 0.0
var _weather: AsterBalance
var _weather_rng := RandomNumberGenerator.new()
var _storm_wait := 0.0
var _clear_duration := 0.0
var _storm_left := 0.0
var _storm_duration := 0.0
var _view_distance := 180.0
var _quality := AsterGraphics.Quality.ULTRA
var _update_left := 0.0
var _environment := Environment.new()
var render_sample: AsterGraphics.BufferSample
var _sky := ShaderMaterial.new()
var _horizon_material := ShaderMaterial.new()
var _horizon: MeshInstance3D
var _sun := DirectionalLight3D.new()
var _fixtures: Array[Light3D] = []

func _ready() -> void:
	var atmosphere := WorldEnvironment.new()
	var sky := Sky.new()
	_sky.shader = SKY_SHADER
	_sky.set_shader_parameter("panorama", AsterModels.SKY)
	_sky.set_shader_parameter("moon_albedo", MOON_ALBEDO)
	sky.sky_material = _sky
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	_environment.background_mode = Environment.BG_SKY
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.fog_enabled = true
	_environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_environment.tonemap_white = 2.75
	_environment.glow_enabled = true
	_environment.glow_intensity = 0.57
	_environment.ssao_enabled = true
	_environment.ssao_radius = 0.95
	_environment.ssao_intensity = 1.31
	_environment.ssao_power = 1.17
	atmosphere.environment = _environment
	render_sample = AsterGraphics.attach_sample(atmosphere)
	add_child(atmosphere)
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_max_distance = 115.0
	_sun.shadow_bias = 0.055
	_sun.shadow_normal_bias = 1.24
	_sun.shadow_blur = 1.18
	_sun.directional_shadow_blend_splits = true
	add_child(_sun)
	_horizon = AsterModels.attach(self, &"canyon_horizon", Vector3.ZERO, Vector3.ONE, false)
	_horizon_material.shader = HORIZON_SHADER
	_horizon.material_override = _horizon_material
	set_clock(0.0)

func bind_fixtures(world: Node3D) -> void:
	_fixtures.clear()
	for fixture: Light3D in world.find_children("*", "Light3D", true, false):
		if fixture.has_meta(&"night_energy"):
			_fixtures.append(fixture)
			_apply_fixture_quality(fixture)
	set_clock(elapsed)

static func fixture(light: Light3D, lens: MeshInstance3D = null) -> void:
	light.set_meta(&"night_energy", light.light_energy)
	light.set_meta(&"night_shadow", light.shadow_enabled)
	if lens != null:
		var glass := lens.material_override.duplicate() as StandardMaterial3D
		glass.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		glass.albedo_color = Color("#7d94a2")
		glass.emission_enabled = true
		glass.emission = Color("#cfeaff")
		lens.material_override = glass
		light.set_meta(&"night_glass", glass)
	light.hide()

func setup_weather(balance: AsterBalance) -> void:
	_weather = balance
	_weather_rng.randomize()
	_storm_wait = _weather_rng.randf_range(balance.first_storm_delay.x, balance.first_storm_delay.y)
	_clear_duration = _storm_wait

func advance(delta: float) -> bool:
	elapsed += delta
	var storm_started := _advance_weather(delta)
	_update_left -= delta
	if _update_left <= 0.0 or dark != _is_dark(elapsed):
		_update_left = 0.21 if _storm_left > 0.0 else 0.42
		set_clock(elapsed)
	return storm_started

func _advance_weather(delta: float) -> bool:
	if _weather == null:
		return false
	if _storm_left > 0.0:
		_storm_left = maxf(0.0, _storm_left - delta)
		storm_strength = smoothstep(0.0, 5.0, minf(_storm_left, _storm_duration - _storm_left))
		if _storm_left == 0.0:
			_storm_wait = _weather_rng.randf_range(_weather.storm_clear_time.x, _weather.storm_clear_time.y)
			_clear_duration = _storm_wait
			_update_left = 0.0
		return false
	_storm_wait -= delta
	if _storm_wait > 0.0:
		return false
	_storm_duration = _weather_rng.randf_range(_weather.storm_duration.x, _weather.storm_duration.y)
	_storm_left = _storm_duration
	return true

static func _is_dark(seconds: float) -> bool:
	return fposmod(seconds, CYCLE_LENGTH) >= LIGHT_NIGHT_LENGTH

func set_view_distance(distance: float) -> void:
	_view_distance = distance
	_environment.fog_mode = Environment.FOG_MODE_DEPTH
	_environment.fog_density = 1.0
	_apply_shadow_distance()
	set_clock(elapsed)

func apply_graphics(settings: Dictionary) -> void:
	_quality = settings.shadows as AsterGraphics.Quality
	var advanced := _quality >= AsterGraphics.Quality.HIGH
	_environment.ssao_enabled = settings.ao > 0 and AsterGraphics.forward_plus()
	_environment.ssr_enabled = settings.reflections > 0 and AsterGraphics.forward_plus()
	_environment.ssr_max_steps = [24, 24, 48, 96][settings.reflections]
	_environment.glow_enabled = settings.lighting >= AsterGraphics.Quality.MEDIUM
	_sun.shadow_enabled = _quality != AsterGraphics.Quality.LOW
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if advanced else DirectionalLight3D.SHADOW_ORTHOGONAL
	_apply_shadow_distance()
	for fixture in _fixtures:
		_apply_fixture_quality(fixture)

func _apply_shadow_distance() -> void:
	_sun.directional_shadow_max_distance = maxf(.1, minf(AsterGraphics.SHADOW_DISTANCE[_quality], _view_distance * .72))

func _apply_fixture_quality(fixture: Light3D) -> void:
	fixture.shadow_enabled = _quality >= AsterGraphics.Quality.HIGH and bool(fixture.get_meta(&"night_shadow", false))

func storm_active() -> bool:
	return _storm_left > 0.0

func storm_countdown() -> Vector2:
	return Vector2(_storm_left, _storm_duration) if storm_active() else Vector2(maxf(0.0, _storm_wait), _clear_duration)

func phase_title() -> String:
	return DARK_NIGHT_TITLE if dark else LIGHT_NIGHT_TITLE

func phase_length() -> float:
	return DARK_NIGHT_LENGTH if dark else LIGHT_NIGHT_LENGTH

func phase_remaining() -> float:
	var phase_end := CYCLE_LENGTH if dark else LIGHT_NIGHT_LENGTH
	return phase_end - fposmod(elapsed, CYCLE_LENGTH)

func turret_detection_range(rated_range: float) -> float:
	if _weather == null or storm_strength <= 0.0:
		return rated_range
	var storm_limit := _storm_view_distance() + _weather.storm_turret_visibility_bonus
	return lerpf(rated_range, minf(rated_range, storm_limit), storm_strength)

func _storm_view_distance() -> float:
	return minf(_view_distance, _weather.storm_visibility) if _weather != null else _view_distance

func set_clock(seconds: float) -> void:
	elapsed = seconds
	dark = _is_dark(seconds)
	# The visible arc starts and ends below the horizon, outside the shorter phase.
	var time := fposmod(seconds + MOON_ARC_MARGIN, CYCLE_LENGTH)
	var orbit := clampf(time / (LIGHT_NIGHT_LENGTH + MOON_ARC_MARGIN * 2.0), 0.0, 1.0)
	var proximity := sin(orbit * PI)
	var moonward := Vector3(lerpf(-1.05, 1.05, orbit), lerpf(-0.16, 0.43, proximity), 1.0).normalized()
	var moon_radius := lerpf(0.021, 0.054, proximity)
	var moonlight := pow(maxf(proximity, 0.0), 1.5) * smoothstep(0.0, 0.13, moonward.y)
	_sun.basis = Basis.looking_at(-moonward, Vector3.UP)
	_sun.light_color = Color("#a9bfe9")
	_sun.light_energy = moonlight * 0.68 * (1.0 - storm_strength * 0.62)
	_sun.visible = _sun.light_energy > 0.01
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	_environment.ambient_light_color = Color("#526990").lerp(Color("#91abd6"), moonlight)
	_environment.ambient_light_energy = lerpf(0.015, 0.15, moonlight) * (1.0 - storm_strength * 0.42)
	var clear_air := Color("#071022").lerp(Color("#546889"), moonlight)
	var dust := Color("#130f17").lerp(Color("#655563"), moonlight)
	_environment.fog_light_color = clear_air.lerp(dust, storm_strength)
	_environment.fog_sun_scatter = moonlight * lerpf(.10, .035, storm_strength)
	if _environment.fog_mode == Environment.FOG_MODE_DEPTH:
		var storm_range := _storm_view_distance()
		_environment.fog_depth_begin = lerpf(_view_distance * lerpf(.39, .28, moonlight), 4.0, storm_strength)
		_environment.fog_depth_end = lerpf(_view_distance, storm_range, storm_strength)
		_environment.fog_depth_curve = lerpf(lerpf(2.35, 2.0, moonlight), 1.25, storm_strength)
		_environment.fog_aerial_perspective = moonlight * lerpf(.33, .18, storm_strength)
	else:
		_environment.fog_density = lerpf(0.0044, 0.0030, moonlight)
	_environment.fog_sky_affect = lerpf(0.045, 0.34, storm_strength)
	_sky.set_shader_parameter(&"dust_storm", storm_strength)
	_sky.set_shader_parameter(&"moonward", moonward)
	_sky.set_shader_parameter(&"moon_radius", moon_radius)
	_sky.set_shader_parameter(&"moonlight", moonlight)
	_horizon_material.set_shader_parameter(&"clear_distance", _view_distance)
	_horizon_material.set_shader_parameter(&"moonward", moonward)
	_horizon_material.set_shader_parameter(&"moonlight", moonlight)
	_horizon_material.set_shader_parameter(&"storm", storm_strength)
	_horizon.visible = storm_strength < 0.99
	var lamp := lerpf(1.0, 0.68, moonlight)
	for light in _fixtures:
		light.visible = true
		light.light_energy = lamp * float(light.get_meta(&"night_energy"))
		if light.has_meta(&"night_glass"):
			var glass := light.get_meta(&"night_glass") as StandardMaterial3D
			glass.emission_energy_multiplier = lamp * 2.3
