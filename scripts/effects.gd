class_name AsterEffects
extends Node3D

const Burst = preload("res://assets/fx01/kit/burst.gd")
const Gas = preload("res://assets/fx01/kit/gas.gd")
const Heat = preload("res://assets/fx01/kit/heat.gd")
const Flash = preload("res://assets/fx02/kit/flash.gd")
const Salvo = preload("res://assets/fx02/kit/salvo.gd")
const Ports = preload("res://assets/fx02/kit/ports.gd")
const Charge = preload("res://assets/fx03/kit/charge.gd")
const Fx03Flash = preload("res://assets/fx03/kit/flash.gd")
const Flight = preload("res://assets/fx03/kit/flight.gd")
const Fx04Salvo = preload("res://assets/fx04/kit/salvo.gd")
const Fx04Flare = preload("res://assets/fx04/kit/flare.gd")
const Gear = preload("res://assets/fx04/kit/gear.gd")
const COUNT := 32
const FLASH_SIZE := 64
const GUN_LIGHT_COUNT := 4
const FUME_COUNT := 48
const BLAST_COUNT := 12
const SCORCH_LIMIT := 32
const ROCKET_BLAST := preload("res://assets/art/rocket_blast.gdshader")
const BARRAGE_WAVE := preload("res://assets/art/barrage_wave.gdshader")
const KAMIKAZE_RESIDUE := preload("res://assets/art/kamikaze_residue.gdshader")

class Fume:
	var peak := .62
	var operator_gas := false
	var sprite: Sprite3D
	var velocity := Vector3.ZERO
	var age := 0.0
	var duration := 0.0
	var size := 0.0

class Blast:
	var plate: MeshInstance3D
	var plume: MeshInstance3D
	var embers: GPUParticles3D
	var light: OmniLight3D
	var wave: MeshInstance3D
	var energy := 4.5
	var point := Vector3.ZERO
	var normal := Vector3.UP
	var age := 0.0
	var size := 0.0
	var duration := 0.0
	var drift := Vector3.ZERO
	var gust_offset := Vector3.ZERO
	var tall := false

var squall := Vector3.ZERO
var daylight: AsterDaylight
var operator: AsterPlayer
var gear := Gear.new()
var payload_fx := preload("res://scripts/payload_fx.gd").new()
var quality := AsterGraphics.Quality.ULTRA
var _blast_rng := RandomNumberGenerator.new()
static var _blast_noise: ImageTexture
var _blasts: Array[Blast] = []
var _scorches: Array[MeshInstance3D] = []
var _pending_scorches: Array[Vector4] = []
var _next_blast := 0
var _fumes: Array[Fume] = []
var _next_fume := 0
var _gas_budget := Burst.GasBudget.new()
# Unmounted charges for scripted shots without a turret.
var _rocket_flash := Charge.new(true)
var _artillery_flash := Charge.new(false)
var _residue := ShaderMaterial.new()
var _behind_eyepiece := false
static var _flash_texture: ImageTexture
static var _jet_texture: ImageTexture
static var _rifle_flash_mesh: ArrayMesh
var _beams: Array[MeshInstance3D] = []
var _sparks: Array[MeshInstance3D] = []
var _muzzles: Array[Sprite3D] = []
var _gun_jets: Array[MeshInstance3D] = []
var _gun_lights: Array[OmniLight3D] = []
var _gun_light_left := PackedFloat32Array()
var _next_gun_light := 0
var _time: Array[float] = []
var _next := 0

static func prepare_fire() -> void:
	Burst.prepare()
	Heat.prepare()
	Flash.prepare(Burst.ATLAS)
	Fx03Flash.prepare(Burst.ATLAS)
	Fx04Flare.prepare(Burst.ATLAS)
	Ports.prepare()

func _physics_process(delta: float) -> void:
	_gas_budget.tick(delta)

func _ready() -> void:
	prepare_fire()
	gear.setup(self)
	payload_fx.setup(self)
	visibility_changed.connect(_sync_visibility)
	for slot in range(COUNT):
		_beams.append(AsterArt.box(self, Vector3.ONE, Vector3.ZERO, AsterArt.CYAN, true))
		_sparks.append(AsterArt.primitive(self, "orb", Vector3.ONE, Vector3.ZERO, AsterArt.AMBER, true))
		_muzzles.append(muzzle_sprite(self, Vector3.ZERO))
		_gun_jets.append(rifle_flash(self, Vector3.ZERO))
		_time.append(0.0)
		_hide(slot)

	for index in range(GUN_LIGHT_COUNT):
		var flare := OmniLight3D.new()
		flare.light_color = Color("#ffc18a")
		flare.omni_range = 4.4
		flare.omni_attenuation = 1.7
		add_child(flare)
		flare.hide()
		_gun_lights.append(flare)
		_gun_light_left.append(0.0)

	_residue.shader = KAMIKAZE_RESIDUE
	var mask := AsterBattleDust.puff_texture()
	for slot in range(FUME_COUNT):
		var sprite := Sprite3D.new()
		sprite.texture = mask
		sprite.pixel_size = 1.0 / sprite.texture.get_width()
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sprite.hide()
		add_child(sprite)
		var fume := Fume.new()
		fume.sprite = sprite
		_fumes.append(fume)

	if _blast_noise == null:
		var noise := FastNoiseLite.new()
		noise.seed = 45217
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.frequency = 0.042
		var image := noise.get_seamless_image(128, 128)
		image.generate_mipmaps()
		_blast_noise = ImageTexture.create_from_image(image)
	var fireball := QuadMesh.new()
	var flame := ShaderMaterial.new()
	flame.shader = ROCKET_BLAST
	flame.set_shader_parameter(&"turbulence", _blast_noise)
	fireball.material = flame
	var shock := QuadMesh.new()
	var ring := ShaderMaterial.new()
	ring.shader = BARRAGE_WAVE
	ring.set_shader_parameter(&"turbulence", _blast_noise)
	shock.material = ring
	var ember_mesh := BoxMesh.new()
	ember_mesh.size = Vector3(.018, .14, .018)
	var ember_finish := StandardMaterial3D.new()
	ember_finish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ember_finish.vertex_color_use_as_albedo = true
	ember_mesh.material = ember_finish
	var embers := ParticleProcessMaterial.new()
	embers.direction = Vector3.UP
	embers.spread = 76.0
	embers.gravity = Vector3.DOWN * 13.5
	embers.initial_velocity_min = 4.0
	embers.initial_velocity_max = 13.5
	embers.damping_min = 2.0
	embers.damping_max = 6.0
	embers.particle_flag_align_y = true
	embers.scale_min = .38
	embers.scale_max = 1.42
	var palette := Gradient.new()
	palette.offsets = PackedFloat32Array([0.0, .21, .64, 1.0])
	palette.colors = PackedColorArray([Color(3.4, 1.60, .58), Color(1.8, .59, .125), Color(.57, .135, .035), Color(.077, .034, .016)])
	var embers_ramp := GradientTexture1D.new()
	embers_ramp.gradient = palette
	embers.color_ramp = embers_ramp
	for index in range(BLAST_COUNT):
		var blast := Blast.new()
		blast.plate = _blast_layer(fireball)
		blast.plume = _blast_layer(fireball)
		blast.plume.set_instance_shader_parameter(&"flame_scale", 0.0)
		blast.wave = _blast_layer(shock)
		if DisplayServer.get_name() != "headless":
			blast.embers = GPUParticles3D.new()
			blast.embers.emitting = false
			blast.embers.one_shot = true
			blast.embers.explosiveness = .87
			blast.embers.amount = 22
			blast.embers.lifetime = .67
			blast.embers.visibility_aabb = AABB(Vector3(-13, -3, -13), Vector3(26, 17, 26))
			blast.embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			blast.embers.process_material = embers
			blast.embers.draw_pass_1 = ember_mesh
			add_child(blast.embers)
		blast.light = OmniLight3D.new()
		blast.light.light_color = Color("#ffad5c")
		blast.light.omni_attenuation = 1.6
		add_child(blast.light)
		blast.light.hide()
		_blasts.append(blast)

func _claim(life: float) -> int:
	var slot := _next
	_next = (_next + 1) % COUNT
	_hide(slot)
	_time[slot] = life
	return slot

func repair_beam(from: Vector3, hit: Vector3, secondary := false) -> void:
	var offset := hit - from
	if offset.length_squared() < 0.0001:
		return
	var slot := _claim(0.078)
	var beam := _beams[slot]
	var color := Color("#569dc0") if secondary else AsterArt.CYAN
	var thickness := 0.013 if secondary else 0.023
	beam.material_override = AsterArt.material(color, true)
	beam.global_position = from + offset * 0.5
	beam.look_at(hit, _up_for(offset.normalized()))
	beam.scale = Vector3(thickness, thickness, offset.length())
	beam.show()
	_spark(slot, hit, color, 0.050 if secondary else 0.085)

func flash(origin: Vector3, direction: Vector3, size := 1.0, tint := Color.WHITE) -> void:
	var slot := _claim(0.043)
	var muzzle := _muzzles[slot]
	muzzle.global_position = origin + direction * 0.16
	muzzle.scale = Vector3.ONE * randf_range(0.79, 1.14) * size
	muzzle.modulate = tint
	muzzle.show()
	muzzle_gas(origin, direction, true)

# Guard reports use the same meshes as the operator. Lighting, smoke and
# flashes come from the wall's bounded pools, keeping the player's quota.
func garrison_flash(origin: Vector3, direction: Vector3, barrel: Burst.Barrel, salvo: Fx04Salvo = null) -> void:
	if not is_visible_in_tree():
		return
	var camera := get_viewport().get_camera_3d()
	var d := camera.global_position.distance_squared_to(origin) if camera else INF
	var slot := _claim(salvo.lifetime() if salvo else .032)
	var jet := _gun_jets[slot]
	jet.mesh = Fx04Flare.select(salvo) if salvo else Burst.select(barrel.variant, false, true)
	jet.global_position = origin
	jet.look_at(origin + direction, _up_for(direction))
	jet.show()
	if d > 34. ** 2 or not camera.is_position_in_frustum(origin):
		return
	if not AsterArt.ray(get_world_3d(), camera.global_position, origin, AsterArt.SOLID | AsterArt.ACCESS).is_empty():
		return
	var tint: Color = Fx04Flare.COLOR[salvo.profile] if salvo else Color("#ffc18a")
	_gun_light(origin + direction * .11, tint, 1.8, .036)
	if _gas_budget.offer(barrel, d, true, true):
		if salvo:
			Fx04Flare.write_gas(salvo, _claim_fume(false), origin, direction, _gas_wind())
		else:
			Gas.write(_claim_fume(false), Gas.Kind.RIFLE, origin, direction, barrel.variant, true, _gas_wind())


func thresher_flash(origin: Vector3, direction: Vector3, light_surfaces: bool,
		barrel: Burst.Barrel = null, incendiary := false) -> void:
	# Keep the old standard (angle, size) and incendiary (size only) RNG sequences.
	var roll := 0.0 if incendiary else randf_range(-PI, PI)
	var size := randf_range(.79, 1.14) if incendiary else randf_range(.86, 1.13)
	var camera := get_viewport().get_camera_3d()
	var distance_sq := camera.global_position.distance_squared_to(origin) if camera != null else INF
	var slot := _claim(.043 if incendiary else .050)
	var jet := _gun_jets[slot]
	jet.mesh = Burst.select(barrel.variant if barrel != null else 0, true, false, distance_sq > 24.0 ** 2, incendiary)
	jet.global_position = origin
	jet.look_at(origin + direction, _up_for(direction))
	jet.rotate_object_local(Vector3.FORWARD, roll)
	jet.scale = Vector3(1.26, 1.26, 1.10) * size
	jet.show()
	if barrel != null and distance_sq <= 19.0 ** 2 and camera.is_position_in_frustum(origin):
		var clear := AsterArt.ray(get_world_3d(), camera.global_position, origin, AsterArt.SOLID | AsterArt.ACCESS).is_empty()
		if _gas_budget.offer(barrel, distance_sq, clear):
			Gas.write(_claim_fume(false), Gas.Kind.TURRET, origin, direction, barrel.variant, false, _gas_wind())
	if not light_surfaces or distance_sq > 34.0 ** 2:
		return
	_gun_light(origin + direction * .20, Color("#ffc18a"), 4.0, .056)

func _gun_light(point: Vector3, color: Color, energy: float, duration: float) -> void:
	var index := _next_gun_light
	_next_gun_light = (index + 1) % GUN_LIGHT_COUNT
	var flare := _gun_lights[index]
	flare.global_position = point
	flare.light_color = color
	flare.light_energy = energy
	flare.show()
	_gun_light_left[index] = duration

func salvo_flash(origin: Vector3, direction: Vector3, state: Salvo, special: bool, permitted := true) -> void:
	# Dragonfly's size roll follows the four ejection draws even with FX hidden.
	var roll := 1.0 if state.gauss else randf_range(.79, 1.14)
	if not permitted or not is_visible_in_tree():
		state.request_gas(_gas_budget, INF, false)
		return
	var camera := get_viewport().get_camera_3d()
	var distance_sq := camera.global_position.distance_squared_to(origin) if camera != null else INF
	var slot := _claim(Flash.lifetime(state.gauss))
	Flash.write_jet(_gun_jets[slot], state, special, origin, direction, distance_sq, roll)
	var clear := distance_sq <= Salvo.GAS_RANGE_SQ and camera.is_position_in_frustum(origin) \
		and AsterArt.ray(get_world_3d(), camera.global_position, origin, AsterArt.SOLID | AsterArt.ACCESS).is_empty()
	if state.request_gas(_gas_budget, distance_sq, clear):
		Flash.write_gas(_claim_fume(false), state, origin, direction, _gas_wind())
	if state.gauss and distance_sq <= 42.0 ** 2:
		var tint := Color("#67d7ff") if special else Color("#c6e7ff")
		_gun_light(origin + direction * .32, tint, 5.8, .063)

func rocket_flash(origin: Vector3, direction: Vector3, cluster := false,
		state: Charge = null, permitted := true) -> void:
	if state == null:
		state = _rocket_flash
		state.fired(0)
	_heavy_flash(state, cluster, origin, direction, permitted)

func artillery_flash(origin: Vector3, direction: Vector3, special := false,
		state: Charge = null, permitted := true) -> void:
	if state == null:
		state = _artillery_flash
		state.fired(0)
	_heavy_flash(state, special, origin, direction, permitted)

func _heavy_flash(state: Charge, special: bool, point: Vector3, axis: Vector3, permitted: bool) -> void:
	# Keep the original rocket's single size draw even with graphics suppressed.
	var roll := randf_range(.79, 1.14) if state.rocket else 1.0
	if not permitted or not is_visible_in_tree():
		state.request_gas(_gas_budget, INF, false)
		return
	var camera := get_viewport().get_camera_3d()
	var distance_sq := camera.global_position.distance_squared_to(point) if camera != null else INF
	var slot := _claim(Fx03Flash.lifetime(state.rocket))
	Fx03Flash.write_jet(_gun_jets[slot], state, special, point, axis, distance_sq, roll)
	# Geometry uses the depth buffer. The unshadowed light and gas also need a clear view.
	var clear := distance_sq <= Fx03Flash.FAR_SQ and camera.is_position_in_frustum(point) \
		and AsterArt.ray(get_world_3d(), camera.global_position, point, AsterArt.SOLID | AsterArt.ACCESS).is_empty()
	if state.request_gas(_gas_budget, distance_sq, clear):
		Fx03Flash.write_gas(_claim_fume(false), state, point, axis, _gas_wind())
	if clear:
		if state.rocket:
			_gun_light(point + axis * .20, Color("#ffb77d"), 4.0, .056)
		else:
			var tint := Color("#ff7244") if special else Color("#ffc18a")
			_gun_light(point + axis * .46, tint, 9.0, .084)

func rocket_trail(bullet: AsterBallistics.Round, step: float) -> void:
	var allowed := is_visible_in_tree() and bullet.flight_age <= Flight.TRAIL_STOP
	if allowed and is_instance_valid(bullet.source) and bullet.source is AsterTurret:
		allowed = bullet.source._fire_fx_visible
	var camera := get_viewport().get_camera_3d() if allowed else null
	var distance_sq := camera.global_position.distance_squared_to(bullet.position) if camera != null else INF
	var seen := distance_sq <= Charge.GAS_RANGE_SQ and camera.is_position_in_frustum(bullet.position)
	# Always advance the sampling clock, even if a wisp is outside the frustum or over budget.
	if Flight.offer_trail(bullet, step, _gas_budget, distance_sq, seen):
		Fx03Flash.write_trail(_claim_fume(false), bullet.flight_pose(),
			int(bullet.flight_age / Flight.TRAIL_STEP), _gas_wind())

func muzzle_gas(origin: Vector3, direction: Vector3, heavy: bool) -> void:
	var size := 0.63 if heavy else 0.50
	var plume := direction * (3.45 if heavy else 2.80) + Vector3.UP * 0.39
	var front := origin + direction * (0.21 if heavy else 0.35)
	_fume(front, plume, size, 0.47 if heavy else 0.37, Color("#afa59a"))
	if not heavy:
		_fume(front + direction * 0.14 + Vector3.UP * 0.065, plume * 0.76, size * 0.83, 0.53, Color("#a49c91"))

func _gas_wind() -> Vector3:
	var wind := Vector3(.50, 0, -.29)
	return wind.lerp(AsterBattleDust.STORM_WIND, daylight.storm_strength) if daylight != null else wind

func garrison_station_gas(barrel: Burst.Barrel, origin: Vector3, direction: Vector3, tail: bool) -> void:
	if not is_visible_in_tree() or (not tail and barrel._gas_lock > .00001):
		return
	var camera := get_viewport().get_camera_3d()
	var d := camera.global_position.distance_squared_to(origin) if camera else INF
	if d > 19. ** 2 or not camera.is_position_in_frustum(origin):
		return
	if not AsterArt.ray(get_world_3d(), camera.global_position, origin, AsterArt.SOLID | AsterArt.ACCESS).is_empty():
		return
	if _gas_budget.request(true, d, true):
		if not tail:
			barrel._gas_lock = .31
		Gas.write(_claim_fume(false), Gas.Kind.TAIL if tail else Gas.Kind.TURRET, origin, direction,
			barrel.variant, false, _gas_wind())

func rifle_gas(barrel: Burst.Barrel, origin: Vector3, direction: Vector3, aimed: bool, tail := false, mounted := false) -> void:
	var camera := get_viewport().get_camera_3d()
	var seen := camera != null and camera.is_position_in_frustum(origin)
	var allowed := _gas_budget.request(false, 0.0, seen) if tail else _gas_budget.offer(barrel, 0.0, seen, aimed)
	if allowed:
		var kind := Gas.Kind.TURRET if mounted else Gas.Kind.RIFLE
		Gas.write(_claim_fume(true), Gas.Kind.TAIL if tail else kind, origin, direction,
			barrel.variant, aimed, _gas_wind())

func operator_gas(state: Fx04Salvo, point: Vector3, axis: Vector3, clear: bool) -> void:
	if state.request_gas(_gas_budget, clear and is_visible_in_tree()):
		Fx04Flare.write_gas(state, _claim_fume(true), point, axis, _gas_wind())

func clear_operator_gas() -> void:
	for fume in _fumes:
		if fume.operator_gas:
			fume.sprite.hide()

func _sync_visibility() -> void:
	if not is_visible_in_tree():
		gear.reset()
		clear_operator_gas()

func _claim_fume(operator_gas: bool) -> Fume:
	# Reserve a live rifle wisp through a wrap of the shared dust/impact ring.
	var fume: Fume
	for index in FUME_COUNT:
		fume = _fumes[_next_fume]
		_next_fume = (_next_fume + 1) % FUME_COUNT
		if not fume.operator_gas or not fume.sprite.visible:
			break
	fume.operator_gas = operator_gas
	return fume

func _fume(at: Vector3, velocity: Vector3, size: float, duration: float, color: Color) -> void:
	var fume := _claim_fume(false)
	Burst.restore_card(fume.sprite, AsterBattleDust.puff_texture())
	fume.peak = .62
	fume.sprite.global_position = at
	fume.sprite.modulate = Color(color, 0.0)
	fume.sprite.scale = Vector3.ONE * size * 0.48
	fume.velocity = velocity
	fume.size = size
	fume.duration = duration
	fume.age = 0.0
	fume.sprite.show()

static func _muzzle_texture() -> ImageTexture:
	if _flash_texture == null:
		var pixels := Image.create_empty(FLASH_SIZE, FLASH_SIZE, false, Image.FORMAT_RGBA8)
		for row in range(FLASH_SIZE):
			for column in range(FLASH_SIZE):
				var p := (Vector2(column + 0.5, row + 0.5) / FLASH_SIZE - Vector2(0.5, 0.5)) * 2.0
				var radius := p.length()
				var spokes := pow(absf(cos(p.angle() * 3.0 + 0.21)), 17.0)
				var core := 1.0 - smoothstep(0.05, 0.39, radius)
				var flame := 1.0 - smoothstep(0.06, 0.26 + spokes * 0.65, radius)
				var color := Color("#ffc371").lerp(Color("#fff9dd"), core)
				color.a = clampf(core + flame * (0.54 + spokes * 0.46), 0.0, 1.0)
				pixels.set_pixel(column, row, color)
		pixels.generate_mipmaps()
		_flash_texture = ImageTexture.create_from_image(pixels)
	return _flash_texture

static func muzzle_sprite(parent: Node3D, point: Vector3) -> Sprite3D:
	var flash_node := Sprite3D.new()
	flash_node.position = point
	flash_node.texture = _muzzle_texture()
	flash_node.pixel_size = 1.0 / FLASH_SIZE
	flash_node.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	flash_node.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	flash_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(flash_node)
	return flash_node

static func _jet_mask() -> ImageTexture:
	if _jet_texture == null:
		var pixels := Image.create_empty(FLASH_SIZE, FLASH_SIZE, false, Image.FORMAT_RGBA8)
		for row in range(FLASH_SIZE):
			var along := (row + 0.5) / FLASH_SIZE
			var flare := 0.18 + 0.79 * sin(PI * pow(along, 0.66))
			for column in range(FLASH_SIZE):
				var across := (column + 0.5) / FLASH_SIZE * 2.0 - 1.0
				var turbulence := sin(along * 39.0 + across * 13.0) * 0.048 + sin(along * 91.0 - across * 23.0) * 0.025
				var edge := absf(across + turbulence) / flare
				var core := (1.0 - smoothstep(.08, .72, edge)) * (1.0 - along * .7)
				var density := (1.0 - smoothstep(.49, 1.0, edge)) * (1.0 - smoothstep(.63, 1.0, along))
				var color := Color("#ffab57").lerp(Color("#fff6d7"), core)
				color.a = density
				pixels.set_pixel(column, row, color)
		pixels.generate_mipmaps()
		_jet_texture = ImageTexture.create_from_image(pixels)
	return _jet_texture

static func _flash_finish(texture: Texture2D, intensity: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_texture = texture
	material.albedo_color = Color(intensity, intensity, intensity)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return material

static func rifle_flash(parent: Node3D, muzzle: Vector3) -> MeshInstance3D:
	if _rifle_flash_mesh == null:
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for angle: float in [0.0, PI / 3.0, PI * 2.0 / 3.0]:
			var radius := Vector3(cos(angle), sin(angle), 0.0) * .126
			var root := radius * .30
			var wide := Vector3.FORWARD * .12
			var tip := Vector3.FORWARD * .42
			_flash_quad(surface, [-root, root, wide + radius, wide - radius], 0.0, .34)
			_flash_quad(surface, [wide - radius, wide + radius, tip + root, tip - root], .34, 1.0)
		surface.set_material(_flash_finish(_jet_mask(), 1.65))
		_rifle_flash_mesh = surface.commit()

		var spark := SurfaceTool.new()
		spark.begin(Mesh.PRIMITIVE_TRIANGLES)
		var face := Vector3.FORWARD * 0.076
		var right := Vector3.RIGHT * 0.132
		var up := Vector3.UP * 0.132
		_flash_quad(spark, [face - right + up, face + right + up, face + right - up, face - right - up])
		spark.set_material(_flash_finish(_muzzle_texture(), 1.7))
		spark.commit(_rifle_flash_mesh)
	var flash_node := MeshInstance3D.new()
	flash_node.mesh = _rifle_flash_mesh
	flash_node.position = muzzle
	flash_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(flash_node)
	return flash_node

static func _flash_quad(surface: SurfaceTool, corners: Array[Vector3], start_v := 0.0, end_v := 1.0) -> void:
	var uv := [Vector2(0, start_v), Vector2(1, start_v), Vector2(1, end_v), Vector2(0, end_v)]
	for corner in [0, 1, 2, 0, 2, 3]:
		surface.set_uv(uv[corner])
		surface.add_vertex(corners[corner])

func artillery_impact(point: Vector3, normal: Vector3) -> void:
	# Rocks and eggs kick dust and chipped stone away from the contact plane.
	payload_fx.spray(point + normal * .08, normal, 14, 8.6, .18, Color("#d2a471"), 1.65, .34)
	for index in range(5):
		var bearing := index * TAU / 5.0
		var drift := Vector3(cos(bearing), 0.85, sin(bearing))
		_fume(point + drift * 0.72, drift * 2.05, 2.22 + index * 0.42, 1.44 + index * 0.24, Color("#514a42"))

func rocket_impact(point: Vector3, normal: Vector3, radius: float, airborne := false) -> void:
	_blast_at(point, normal, radius, false)
	if not airborne:
		_queue_scorch(point, radius * 0.83, false)

func burning_chitin(point: Vector3, velocity: Vector3) -> void:
	_spark(_claim(0.072), point + Vector3.UP * 0.10, Color("#ff9859"), 0.11)
	_fume(point, velocity * 0.35 + Vector3.UP * 1.45, 0.42, 0.59, Color("#554137"))

func piercing_impact(point: Vector3, normal: Vector3) -> void:
	_spark(_claim(0.076), point + normal * 0.10, Color("#fff2cb"), 0.18)
	_fume(point, normal * 0.82 + Vector3.UP * 0.53, 0.38, 0.28, Color("#af9e83"))

func fragmentation_impact(point: Vector3, normal: Vector3) -> void:
	_spark(_claim(0.10), point + normal * 0.10, Color("#fff2da"), 0.34)
	_fume(point + normal * 0.20, normal * 1.14 + Vector3.UP * 0.56, 1.13, 0.55, Color("#57504c"))
	for index in range(4):
		var eject := Vector3(randf_range(-1.0, 1.0), randf_range(-0.45, 0.86), randf_range(-1.0, 1.0)).normalized()
		_spark(_claim(0.06 + index * 0.03), point + eject * 0.39, Color("#ffe4ad"), 0.09)
		_fume(point + eject * 0.31, eject * 3.3, 0.60, 0.35 + index * 0.07, Color("#a69788"))

func cluster_impact(point: Vector3, normal: Vector3, radius: float) -> void:
	# Keep the original random sample count, with jitter around the four deployed arms.
	var start := (randf() - .5) * .19
	for index in range(4):
		var bearing := start + index * TAU * 0.25
		var outward := Vector3(cos(bearing), 0, sin(bearing))
		var at := point + outward * radius * randf_range(.52, .60)
		var floor_hit := AsterArt.ray(get_world_3d(), at + Vector3.UP * 1.6, at + Vector3.DOWN * 2.5, AsterArt.SOLID)
		if floor_hit.is_empty() or floor_hit.normal.y < 0.48:
			continue
		at = floor_hit.position + Vector3.UP * 0.16
		if point.distance_to(at) >= radius or not AsterArt.ray(get_world_3d(), point + normal * .08, at, AsterArt.SOLID).is_empty():
			continue
		payload_fx.spray(at, floor_hit.normal, 7, 5., .14, Color("#ffb972"), 1.5)
		_spark(_claim(0.13), at, Color("#ffb96c"), 0.42)
		_fume(at, outward * 1.22 + Vector3.UP * 1.40 + normal * 0.30, 0.88, 0.87 + index * 0.11, Color("#8e7760"))

func barrage_impact(point: Vector3, normal: Vector3, radius: float) -> void:
	_blast_at(point, normal, radius * 1.28, true)
	_queue_scorch(point, radius, true)

func _queue_scorch(point: Vector3, radius: float, merge: bool) -> void:
	if merge:
		for pending in _pending_scorches:
			if point.distance_squared_to(Vector3(pending.x, pending.y, pending.z)) < radius * radius * 0.29:
				return
	if _pending_scorches.size() < BLAST_COUNT:
		_pending_scorches.append(Vector4(point.x, point.y, point.z, radius))

func _blast_layer(mesh: QuadMesh) -> MeshInstance3D:
	var layer := MeshInstance3D.new()
	layer.mesh = mesh
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.hide()
	add_child(layer)
	return layer

func _blast_at(point: Vector3, normal: Vector3, size: float, superheavy: bool) -> void:
	var blast := _blasts[_next_blast]
	_next_blast = (_next_blast + 1) % BLAST_COUNT
	blast.age = 0.0
	blast.gust_offset = Vector3.ZERO
	blast.point = point
	blast.normal = normal
	blast.size = size
	blast.duration = 4.8 if superheavy else 2.9
	blast.energy = 7.0 if superheavy else 4.5
	blast.tall = superheavy
	var camera := get_viewport().get_camera_3d()
	var nearby := camera != null and camera.global_position.distance_squared_to(point) < (38.0 + size) ** 2
	var layered := nearby and quality >= (AsterGraphics.Quality.MEDIUM if superheavy else AsterGraphics.Quality.HIGH)
	var storm := daylight.storm_strength if daylight != null else 0.0
	blast.drift = Vector3(0.48, 0.0, -0.28) * lerpf(1.0, 11.0, storm)
	blast.drift += Vector3(_blast_rng.randf_range(-.39, .34), 0.0, _blast_rng.randf_range(-.38, .34))
	var smoke := Color("#665849").srgb_to_linear().lerp(Color("#867260").srgb_to_linear(), storm)
	if daylight != null and daylight.dark:
		smoke = smoke.lerp(Color("#24242a").srgb_to_linear(), .88)
	for layer in [blast.plate, blast.plume]:
		layer.set_instance_shader_parameter(&"smoke_tone", Vector3(smoke.r, smoke.g, smoke.b))
		layer.set_instance_shader_parameter(&"variation", _blast_rng.randf())
		layer.set_instance_shader_parameter(&"contact_fade", clampf(size * .15, .32, 1.55))
	blast.plate.show()
	blast.plume.visible = layered
	if blast.embers != null:
		blast.embers.visible = layered
		if layered:
			blast.embers.global_position = point + normal * .45 + Vector3.UP * .30
			blast.embers.amount_ratio = 1.0 if superheavy else .50
			blast.embers.restart()
	blast.wave.visible = superheavy
	if superheavy:
		var floor_hit := AsterArt.ray(get_world_3d(), point + Vector3.UP * 0.24, point + Vector3.DOWN * 3.0, AsterArt.SOLID | AsterArt.ACCESS)
		var floor_normal: Vector3 = floor_hit.normal if not floor_hit.is_empty() else Vector3.UP
		var floor_point: Vector3 = floor_hit.position if not floor_hit.is_empty() else point
		var basis := Basis.looking_at(-floor_normal, _up_for(floor_normal)).scaled_local(Vector3.ONE * size * 3.8)
		blast.wave.global_transform = Transform3D(basis, floor_point + floor_normal * 0.33)
		blast.wave.set_instance_shader_parameter(&"progress", 0.0)
	blast.light.visible = nearby
	if nearby:
		blast.light.global_position = point + normal * 0.80 + Vector3.UP * 0.35
		blast.light.omni_range = size * 2.5
	_update_blast(blast, camera)

func _update_blast(blast: Blast, camera: Camera3D) -> void:
	var age := blast.age
	var progress := age / blast.duration
	var bloom := 1.0 - exp(-age * 6.5)
	var extent := blast.size * (0.69 + bloom * 0.92 + progress * 0.92)
	var center := blast.point + blast.normal * 0.4 + Vector3.UP * (extent * 0.27 + progress * blast.size * 0.37)
	var orientation := camera.global_basis if is_instance_valid(camera) else Basis.IDENTITY
	var motion := blast.drift * age * smoothstep(0.08, 1.05, age) + blast.gust_offset
	blast.plate.global_transform = Transform3D(orientation.scaled_local(Vector3(extent, extent * 0.91, 1.0)), center + motion * 0.6)
	blast.plate.set_instance_shader_parameter(&"age", age * (0.86 if blast.tall else 1.25))
	blast.plate.set_instance_shader_parameter(&"fade", 1.0 - smoothstep(0.16, 0.97, progress))
	if blast.plume.visible:
		var lift := blast.size * (0.13 + progress * 0.68)
		var soot := center + Vector3.UP * lift + motion
		var plume_width := extent * (0.42 + progress * 0.59)
		var plume_height := plume_width * (1.2 if blast.tall else 0.95)
		blast.plume.global_transform = Transform3D(orientation.scaled_local(Vector3(plume_width, plume_height, 1.0)), soot)
		blast.plume.set_instance_shader_parameter(&"age", age)
		blast.plume.set_instance_shader_parameter(&"fade", smoothstep(0.18, 0.85, age) * (1.0 - smoothstep(0.44, 1.0, progress)))
	if blast.light.visible:
		if age >= 0.23:
			blast.light.hide()
		else:
			blast.light.light_energy = blast.energy * (1.0 - age / 0.23) ** 2
	if blast.wave.visible:
		if age >= 0.68:
			blast.wave.hide()
		else:
			blast.wave.set_instance_shader_parameter(&"progress", age / 0.68)

func kamikaze_impact(point: Vector3, radius: float) -> void:
	_blast_at(point, Vector3.UP, radius * .44, false)
	payload_fx.spray(point, Vector3.UP, 13, 9.4, .14, Color("#dc713a"), 2.4, .28)
	for index in range(6):
		var angle := index * TAU / 6.0
		var direction := Vector3(cos(angle), 0.24, sin(angle))
		_fume(point + direction * 0.3, direction * 4.6, 1.42 + index * 0.083, 0.55 + index * 0.074, Color("#ae702c"))
	_ground_residue(point, radius)

func set_eyepiece(visible_mask: bool) -> void:
	if visible_mask == _behind_eyepiece:
		return
	_behind_eyepiece = visible_mask
	_residue.set_shader_parameter(&"eyepiece", visible_mask)

func _ground_residue(point: Vector3, radius: float, scorch := false) -> void:
	var above := point + Vector3.UP * 0.15 if scorch else point
	var below := point + Vector3.DOWN * (2.8 if scorch else 120.0)
	var ground := AsterArt.ray(get_world_3d(), above, below, AsterArt.SOLID | AsterArt.ACCESS)
	if ground.is_empty() or (scorch and ground.normal.y < 0.57):
		return
	var center: Vector3 = ground.position
	var height := point.y - center.y
	var reach := maxf(radius * 0.39, sqrt(maxf(0.0, radius * radius - height * height)))
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cells := PackedInt32Array()
	var supported := PackedByteArray()
	var sample_top := Vector3.UP * (2.0 if scorch else 0.6)
	var sample_bottom := Vector3.DOWN * (2.0 if scorch else 0.77)
	const STEPS := 8
	for z in range(STEPS + 1):
		for x in range(STEPS + 1):
			var uv := Vector2(x, z) / STEPS
			var sample := center + Vector3(uv.x * 2.0 - 1.0, 0, uv.y * 2.0 - 1.0) * reach
			var floor_hit := AsterArt.ray(get_world_3d(), sample + sample_top, sample + sample_bottom, AsterArt.SOLID | AsterArt.ACCESS)
			var has_floor: bool = not floor_hit.is_empty() and floor_hit.normal.y > 0.57
			if has_floor:
				sample = floor_hit.position
			sample.y += 0.060 if scorch else 0.023
			vertices.append(to_local(sample))
			uvs.append(uv)
			supported.append(int(has_floor))
	for z in range(STEPS):
		for x in range(STEPS):
			var corner := z * (STEPS + 1) + x
			var far_corner := corner + STEPS + 1
			if scorch and (supported[corner] + supported[corner + 1] + supported[far_corner] + supported[far_corner + 1] < 4):
				continue
			cells.append_array(PackedInt32Array([corner, corner + 1, far_corner, corner + 1, far_corner + 1, far_corner]))
	if cells.is_empty():
		return
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = cells
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var stain := MeshInstance3D.new()
	stain.mesh = mesh
	stain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stain.material_override = _residue
	add_child(stain)
	var fade := stain.create_tween()
	if scorch:
		if _scorches.size() >= SCORCH_LIMIT:
			_scorches.pop_front().queue_free()
		_scorches.append(stain)
		stain.set_instance_shader_parameter(&"scorched", true)
		stain.set_instance_shader_parameter(&"variation", randf())
		stain.set_instance_shader_parameter(&"heat", 1.0)
		stain.set_instance_shader_parameter(&"fade", 1.0)
		fade.tween_method(func(value: float) -> void: stain.set_instance_shader_parameter(&"heat", value), 1.0, 0.0, 2.3)
		fade.tween_interval(9.7)
		fade.tween_method(func(value: float) -> void: stain.set_instance_shader_parameter(&"fade", value), 1.0, 0.0, 5.0)
		fade.tween_callback(func() -> void:
			_scorches.erase(stain)
			stain.queue_free())
	else:
		fade.tween_method(func(value: float) -> void: stain.set_instance_shader_parameter(&"fade", value), 1.0, 0.0, 2.0).set_delay(4.3)
		fade.tween_callback(stain.queue_free)

func impact(point: Vector3, normal: Vector3) -> void:
	_spark(_claim(0.035), point + normal * 0.047, AsterArt.AMBER, 0.11)

func ricochet(point: Vector3, normal: Vector3) -> void:
	var tangent := normal.cross(_up_for(normal)).normalized()
	_spark(_claim(0.066), point + normal * 0.06, Color("#fff7c4"), 0.11)
	_spark(_claim(0.047), point + normal * 0.14 + tangent * 0.11, AsterArt.AMBER, 0.060)
	_spark(_claim(0.036), point + normal * 0.10 - tangent * 0.13, AsterArt.AMBER, 0.047)

func _spark(slot: int, point: Vector3, color: Color, size: float) -> void:
	var spark := _sparks[slot]
	spark.global_position = point
	spark.material_override = AsterArt.material(color, true)
	spark.scale = Vector3.ONE * size
	spark.show()

func _up_for(direction: Vector3) -> Vector3:
	return Vector3.UP if absf(direction.y) < 0.98 else Vector3.RIGHT

func _hide(slot: int) -> void:
	_time[slot] = 0.0
	_beams[slot].hide()
	_sparks[slot].hide()
	_muzzles[slot].hide()
	var jet := _gun_jets[slot]
	jet.hide()
	if jet.mesh != _rifle_flash_mesh:
		jet.mesh = _rifle_flash_mesh
	jet.scale = Vector3.ONE
	jet.material_override = null
	_muzzles[slot].scale = Vector3.ONE
	_muzzles[slot].modulate = Color.WHITE

func _process(delta: float) -> void:
	var tip := Vector3.INF
	if gear.repairing() and is_instance_valid(operator):
		tip = operator.repair_tip()
	gear.tick(delta, tip)
	payload_fx.draw(self, delta)
	if not _pending_scorches.is_empty():
		var scar: Vector4 = _pending_scorches.pop_front()
		_ground_residue(Vector3(scar.x, scar.y, scar.z), scar.w, true)
	for slot in range(COUNT):
		if _time[slot] <= 0.0:
			continue
		_time[slot] -= delta
		if _time[slot] <= 0.0:
			_hide(slot)

	for index in range(GUN_LIGHT_COUNT):
		if _gun_light_left[index] <= 0.0:
			continue
		_gun_light_left[index] = maxf(0.0, _gun_light_left[index] - delta)
		_gun_lights[index].light_energy = 4.0 * (_gun_light_left[index] / .056) ** 2
		_gun_lights[index].visible = _gun_light_left[index] > 0.0

	var camera := get_viewport().get_camera_3d()
	for blast in _blasts:
		if not blast.plate.visible:
			continue
		blast.age += delta
		blast.gust_offset += squall * delta * smoothstep(.07, .8, blast.age)
		if blast.age >= blast.duration:
			blast.plate.hide()
			blast.plume.hide()
			blast.light.hide()
			blast.wave.hide()
		else:
			_update_blast(blast, camera)

	for fume in _fumes:
		if not fume.sprite.visible:
			continue
		fume.age += delta
		if fume.age >= fume.duration:
			fume.sprite.hide()
			continue
		var progress := fume.age / fume.duration
		fume.sprite.position += (fume.velocity * (1.0 - progress * 0.76) + squall * smoothstep(.03, .4, progress)) * delta
		fume.sprite.scale = Vector3.ONE * fume.size * (0.48 + progress * 1.58)
		fume.sprite.modulate.a = Gas.opacity(progress, fume.peak)
