class_name AsterDaylight
extends Node3D

const LIGHT_NIGHT_LENGTH := 150.0
const DARK_NIGHT_LENGTH := 450.0
const CYCLE_LENGTH := LIGHT_NIGHT_LENGTH + DARK_NIGHT_LENGTH
# The assault uses the original 150/450 second schedule independently of the sky.
const PHASE_STARTS := [0.0, 48.0, 252.0, 300.0, 348.0, CYCLE_LENGTH]
const PHASE_NAMES := ["РАССВЕТ", "ДЕНЬ", "ЗАКАТ", "СИНИЙ ЧАС", "НОЧЬ"]
const BLUE_PEAK := 324.0
const DARK_AMBIENT := 0.035
const DEEP_NIGHT_AMBIENT := 0.006
const DEEP_NIGHT_EXPOSURE := 0.88
const MOONLIT_AMBIENT := 0.19
const MOONLIT_LAMP_GAIN := 0.68
const MOON_ALBEDO := preload("res://assets/art/moon_albedo.jpg")
const SKY_SHADER := preload("res://assets/art/canyon_sky.gdshader")

var elapsed := 0.0
var dark := false
var storm_strength := 0.0
var solar_heat := 0.0
var moonlight := 0.0
var sunlight := 0.0
var sky_brightness := 0.0
var sheltered := false
var _shelter_blend := 0.0
var _weather: AsterBalance
var _weather_rng := RandomNumberGenerator.new()
var _storm_wait := 0.0
var _clear_duration := 0.0
var _storm_left := 0.0
var _storm_duration := 0.0
var _view_distance := 180.0
var _quality := AsterGraphics.Quality.ULTRA
var _draw_dust_shafts := false
var _update_left := 0.0
var _applied_orbit := -1.0
var _applied_storm := -1.0
var _lamp_gain := -1.0
var _shafts: Array[ShaderMaterial] = []
var _environment := Environment.new()
var render_sample: AsterGraphics.BufferSample
var _sky := ShaderMaterial.new()
var _grade := ShaderMaterial.new()
var _weapon_fill: OmniLight3D
var _sun := DirectionalLight3D.new()
var _moon_bounce: Light3D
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
	_environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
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
	_grade.shader = preload("res://assets/art/blue_hour.gdshader")
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_max_distance = 115.0
	_sun.shadow_bias = 0.055
	_sun.shadow_normal_bias = 1.24
	_sun.shadow_blur = 1.18
	_sun.directional_shadow_blend_splits = true
	add_child(_sun)
	set_clock(0.0)

func add_film_pass(layer: CanvasLayer, weapon_fill: OmniLight3D) -> ColorRect:
	_weapon_fill = weapon_fill
	var film := ColorRect.new()
	film.name = "BlueHour"
	film.material = _grade
	film.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(film)
	film.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return film

func bind_fixtures(world: Node3D) -> void:
	_fixtures.clear()
	_shafts.clear()
	_moon_bounce = null
	add_fixtures(world)

# Only newly attached subtrees need discovery. A full rebuild still clears
# the registry and all lamps see the same clock, including between ticks.
func add_fixtures(branch: Node3D) -> void:
	for fixture: Light3D in branch.find_children("*", "Light3D", true, false):
		if fixture.has_meta(&"moon_bounce"):
			_moon_bounce = fixture
		elif fixture.has_meta(&"night_energy"):
			_fixtures.append(fixture)
			if fixture.has_meta(&"red_canyon_shaft"):
				var shaft := fixture.get_meta(&"red_canyon_shaft") as MeshInstance3D
				_shafts.append(shaft.material_override as ShaderMaterial)
			_apply_fixture_quality(fixture)
	set_clock(elapsed, true)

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
	_applied_storm = -1.0
	_weather_rng.randomize()
	_storm_wait = _weather_rng.randf_range(balance.first_storm_delay.x, balance.first_storm_delay.y)
	_clear_duration = _storm_wait

func advance(delta: float) -> bool:
	elapsed += delta
	var storm_started := _advance_weather(delta)
	var cover := move_toward(_shelter_blend, 1.0 if sheltered else 0.0, delta * 4.0)
	if cover != _shelter_blend:
		_shelter_blend = cover
		_update_fog_start()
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
	if _storm_wait > .00000001:
		return false
	_storm_duration = _weather_rng.randf_range(_weather.storm_duration.x, _weather.storm_duration.y)
	_storm_left = _storm_duration
	return true

static func _is_dark(seconds: float) -> bool:
	return fposmod(seconds, CYCLE_LENGTH) >= PHASE_STARTS[3]

func special_waves_available() -> bool:
	return fposmod(elapsed, CYCLE_LENGTH) >= LIGHT_NIGHT_LENGTH

func set_view_distance(distance: float) -> void:
	_view_distance = distance
	_environment.fog_mode = Environment.FOG_MODE_DEPTH
	_environment.fog_density = 1.0
	_apply_shadow_distance()
	set_clock(elapsed, true)

func apply_graphics(settings: Dictionary) -> void:
	_quality = settings.shadows as AsterGraphics.Quality
	var advanced := _quality >= AsterGraphics.Quality.HIGH
	_environment.ssao_enabled = settings.ao > 0 and AsterGraphics.forward_plus()
	_environment.ssr_enabled = settings.reflections > 0 and AsterGraphics.forward_plus()
	_environment.ssr_max_steps = [24, 24, 48, 96][settings.reflections]
	_environment.glow_enabled = settings.lighting >= AsterGraphics.Quality.MEDIUM
	var shafts_were_visible := _draw_dust_shafts
	_draw_dust_shafts = settings.lighting >= AsterGraphics.Quality.HIGH and AsterGraphics.forward_plus()
	_sun.shadow_enabled = _quality != AsterGraphics.Quality.LOW
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if advanced else DirectionalLight3D.SHADOW_ORTHOGONAL
	_apply_shadow_distance()
	for fixture in _fixtures:
		_apply_fixture_quality(fixture)
	if _draw_dust_shafts and not shafts_were_visible:
		_update_shafts()

func _apply_shadow_distance() -> void:
	_sun.directional_shadow_max_distance = maxf(.1, minf(AsterGraphics.SHADOW_DISTANCE[_quality], _view_distance * .72))

func _apply_fixture_quality(fixture: Light3D) -> void:
	var shadow := bool(fixture.get_meta(&"night_shadow", false))
	if _quality == AsterGraphics.Quality.HIGH:
		shadow = shadow and bool(fixture.get_meta(&"red_canyon_high_shadow", true))
	fixture.shadow_enabled = _quality >= AsterGraphics.Quality.HIGH and shadow
	if fixture.has_meta(&"red_canyon_shaft"):
		var shaft := fixture.get_meta(&"red_canyon_shaft") as MeshInstance3D
		shaft.visible = _draw_dust_shafts

func storm_active() -> bool:
	return _storm_left > 0.0

# Weather advances before the assault on each physics tick. Arrival on
# the first storm frame therefore fails. Keep double precision here.
func clear_through(seconds: float) -> bool:
	return not storm_active() and (_weather == null or _storm_wait > seconds + .00000001)

func storm_countdown() -> Vector2:
	return Vector2(_storm_left, _storm_duration) if storm_active() else Vector2(maxf(0.0, _storm_wait), _clear_duration)

func _phase_index() -> int:
	var time := fposmod(elapsed, CYCLE_LENGTH)
	for index in PHASE_NAMES.size():
		if time < PHASE_STARTS[index + 1]:
			return index
	return 0

func phase_title() -> String:
	return PHASE_NAMES[_phase_index()]

func phase_length() -> float:
	var index := _phase_index()
	return PHASE_STARTS[index + 1] - PHASE_STARTS[index]

func phase_remaining() -> float:
	return PHASE_STARTS[_phase_index() + 1] - fposmod(elapsed, CYCLE_LENGTH)

# Calibrated against the optical 44 m limit. Integrated gun sensors retain
# the existing six metres of contrast margin. Display settings cannot change it.
func visual_range(nominal: float, infrared: bool, illuminated := false) -> float:
	var light := maxf(sunlight, moonlight * .38)
	var night_factor := 1. if infrared or illuminated else lerpf(.69, 1., smoothstep(0., .6, light))
	var dust := _weather.storm_visibility if _weather != null else 44.
	var cap := dust + (6. if infrared else 0.)
	var visibility := nominal * night_factor
	return lerpf(visibility, minf(visibility * (.62 if not infrared else 1.), cap), storm_strength)

func turret_detection_range(rated_range: float) -> float:
	if _weather == null or storm_strength <= 0.0:
		return rated_range
	var storm_limit := _weather.storm_visibility + _weather.storm_turret_visibility_bonus
	return lerpf(rated_range, minf(rated_range, storm_limit), storm_strength)

func _storm_view_distance() -> float:
	return minf(_view_distance, _weather.storm_visibility) if _weather != null else _view_distance

func _update_fog_start() -> void:
	# Keep the air clear inside the bridge and covered passages. The far limit
	# and the storm's gameplay visibility remain the same on both sides.
	var clear_start := _view_distance * 4.45 * lerpf(.04, .07, sky_brightness)
	var storm_start := lerpf(4.0, minf(24.0, _storm_view_distance() * .55), _shelter_blend)
	_environment.fog_depth_begin = lerpf(clear_start, storm_start, storm_strength)

func set_clock(seconds: float, force_refresh := false) -> void:
	elapsed = seconds
	dark = _is_dark(seconds)
	var time := fposmod(seconds, CYCLE_LENGTH)
	# No sky redraws during the stable stretch of night.
	var orbit := minf(time, 378.0) if time < 570.0 else time
	if not force_refresh and orbit == _applied_orbit and storm_strength == _applied_storm:
		return
	_applied_orbit = orbit
	_applied_storm = storm_strength
	var solar_arc := clampf(time / PHASE_STARTS[3], 0.0, 1.0)
	var height := sin(PI * solar_arc) if solar_arc < 1.0 else 0.0
	var sunward := Vector3(-cos(PI * solar_arc), height * 1.28, 0.67).normalized()
	var morning := time - CYCLE_LENGTH if time > 540.0 else time
	var daylight := smoothstep(-24.0, 42.0, morning) * (1.0 - smoothstep(258.0, 315.0, time))
	if time > 540.0:
		daylight = smoothstep(-24.0, 42.0, morning)
	sunlight = smoothstep(0.0, 0.34, height)
	var heat := smoothstep(0.12, 0.86, height)
	solar_heat = heat * (1.0 - storm_strength)
	var lunar_arc := clampf((time - PHASE_STARTS[3]) / (PHASE_STARTS[4] - PHASE_STARTS[3]), 0.0, 1.0)
	var proximity := maxf(0.0, sin(lunar_arc * PI))
	var moonward := Vector3(lerpf(-1.05, 1.05, lunar_arc), lerpf(-0.16, 0.43, proximity), 1.0).normalized()
	var moon_radius := lerpf(0.021, 0.054, proximity)
	moonlight = pow(proximity, 1.5) * smoothstep(0.0, 0.13, moonward.y)
	sky_brightness = maxf(daylight, moonlight)
	var direct_moon := moonlight * (1.0 - storm_strength * 0.62)
	var clear_moon := smoothstep(0.0, 0.5, moonlight) * (1.0 - storm_strength)
	_sun.basis = Basis.looking_at(-sunward if sunlight > 0.0 else -moonward, Vector3.UP)
	_sky.set_shader_parameter(&"sunward", sunward)
	_sky.set_shader_parameter(&"daylight", daylight)
	_sky.set_shader_parameter(&"heat", heat)
	_grade.set_shader_parameter(&"moon", clear_moon)
	if _weapon_fill != null:
		_weapon_fill.light_color = Color("#c9d8eb").lerp(Color("#4390c1"), clear_moon)
	_sun.light_color = Color("#a9bfe9").lerp(Color("#58caff"), clear_moon)
	_sun.light_specular = lerpf(1.0, 1.85, clear_moon)
	_sun.light_energy = direct_moon * lerpf(0.36, 0.59, clear_moon)
	if sunlight > 0.0:
		_sun.light_color = Color("#ffac69").lerp(Color("#fff1d2"), heat)
		_sun.light_specular = lerpf(0.85, 1.12, heat)
		_sun.light_energy = sunlight * lerpf(1.05, 2.45, heat) * (1.0 - .94 * storm_strength)
	_sun.visible = _sun.light_energy > 0.0001
	if _moon_bounce != null:
		_moon_bounce.visible = direct_moon > 0.0001
		_moon_bounce.light_energy = direct_moon * MOONLIT_LAMP_GAIN * float(_moon_bounce.get_meta(&"moon_bounce"))
	var darkness := smoothstep(PHASE_STARTS[4], 378.0, time) * (1.0 - smoothstep(570.0, CYCLE_LENGTH, time))
	var lunar_fill := Color("#b1b8c5").lerp(Color("#839ac7"), clear_moon)
	_environment.ambient_light_color = Color("#5582ca").lerp(lunar_fill, moonlight)
	var ambient_floor := lerpf(DARK_AMBIENT, DEEP_NIGHT_AMBIENT, darkness)
	_environment.ambient_light_energy = lerpf(ambient_floor, MOONLIT_AMBIENT, moonlight) * (1.0 - storm_strength * 0.42)
	_environment.tonemap_exposure = lerpf(1.0, DEEP_NIGHT_EXPOSURE, darkness)
	var clear_air := Color("#0c1726").lerp(Color("#03050a"), darkness).lerp(Color("#504d6c"), moonlight)
	var dust := Color("#0c0b11").lerp(Color("#050407"), darkness).lerp(Color("#655563"), moonlight)
	var skylight := Color("#93acc4").lerp(Color("#bdd4ee"), heat)
	_environment.ambient_light_color = _environment.ambient_light_color.lerp(skylight, daylight)
	_environment.ambient_light_energy = lerpf(_environment.ambient_light_energy, lerpf(.32, .62, heat) * (1.0 - .5 * storm_strength), daylight)
	_environment.tonemap_exposure = lerpf(_environment.tonemap_exposure, .94, daylight)
	clear_air = clear_air.lerp(Color("#dd9d66").lerp(Color("#dfc5a6"), heat), daylight)
	dust = dust.lerp(Color("#a6764a"), daylight)
	_environment.fog_light_color = clear_air.lerp(dust, storm_strength)
	_environment.fog_sun_scatter = sunlight * .11 + moonlight * lerpf(.021, .035, storm_strength)
	if _environment.fog_mode == Environment.FOG_MODE_DEPTH:
		var storm_range := _storm_view_distance()
		var canyon_view := _view_distance * 4.45
		# A faint cool haze separates distant ridges from the unlit foreground.
		_update_fog_start()
		_environment.fog_depth_end = lerpf(canyon_view, storm_range, storm_strength)
		_environment.fog_depth_curve = lerpf(lerpf(.85, 1.42, sky_brightness), 1.25, storm_strength)
		_environment.fog_aerial_perspective = sky_brightness * lerpf(.25, .18, storm_strength)
	else:
		_environment.fog_density = lerpf(0.0044, 0.0030, sky_brightness)
	_environment.fog_sky_affect = lerpf(0.045, 0.34, storm_strength)
	_sky.set_shader_parameter(&"dust_storm", storm_strength)
	_sky.set_shader_parameter(&"moonward", moonward)
	_sky.set_shader_parameter(&"moon_radius", moon_radius)
	_sky.set_shader_parameter(&"moonlight", moonlight)
	_sky.set_shader_parameter(&"darkness", darkness)
	var lamp := lerpf(1.0, MOONLIT_LAMP_GAIN, sky_brightness)
	if force_refresh or lamp != _lamp_gain:
		_lamp_gain = lamp
		for light in _fixtures:
			light.visible = true
			light.light_energy = lamp * float(light.get_meta(&"night_energy"))
			if light.has_meta(&"night_glass"):
				var glass := light.get_meta(&"night_glass") as StandardMaterial3D
				glass.emission_energy_multiplier = lamp * float(light.get_meta(&"night_glass_strength", 2.3))
	if _draw_dust_shafts:
		_update_shafts()

func _update_shafts() -> void:
	var shaft_scattering := 0.051 * _lamp_gain * lerpf(1.0, 0.72, storm_strength)
	var shaft_view := lerpf(minf(145.0, _view_distance), minf(34.0, _storm_view_distance()), storm_strength)
	for scattering in _shafts:
		scattering.set_shader_parameter(&"scattering", shaft_scattering)
		scattering.set_shader_parameter(&"draw_distance", shaft_view)
