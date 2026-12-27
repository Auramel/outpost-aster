extends RefCounted

# The pose and the visor sample the same contact arc. Full-screen UV,
# stable across aspect ratios. Only the contact portion leaves a trace.
const TOUCH := .20
const LIFT := .80

const SAMPLES := 128
const FADE := 1.55

static func center(progress: float) -> Vector2:
	return point(smoothstep(TOUCH, LIFT, progress))

static func point(t: float) -> Vector2:
	return Vector2(.22 + .56*t, .55 - .14*sin(PI*t))

# Four rows, sampled at their centres in visor.gdshader. A column remembers
# its load/time, arc height and stain, finger tracks, and palm pressure.
# A later, interrupted pass must not move prints further along the arc.
var image: Image
var texture: ImageTexture
var time := 0.
var last := -1
var overflow := Vector3.ZERO
var dirty := false
var _roll := 0.

func reset() -> void:
	image = null
	texture = null
	time = 0.
	overflow = Vector3.ZERO
	last = -1
	dirty = false
	_roll = 0.

func _leave_print(i: int) -> void:
	var t := float(i) / (SAMPLES - 1)
	var angle := _roll + 4.3*t
	var pressure := .96 - .17*(1. - smoothstep(0., .23, t)) - .21*smoothstep(.71, 1., t)
	pressure += .04*sin(angle)
	# Each pad rolls onto the glass at a different height as the wrist turns.
	var tilt := .016*(t - .5) + .009*sin(angle)
	var pads := Color(
		(-.19 + tilt + .007*sin(angle + 3.*t))*pressure,
		(-.15 + .8*tilt - .011*cos(angle))*pressure,
		(-.103 + .4*tilt + .009*sin(2.*angle))*pressure,
		(-.055 + .2*tilt - .014*sin(angle))*pressure)
	# Heel, thumb and the weave offset travel with the glove, not the camera.
	var grip := Color(pressure, .116 + .018*sin(angle), .028*cos(angle), _roll/TAU)
	# If the previous pass stopped here, ease back into the dirty area.
	# Leave the old side, the amount lifted and local fading times intact.
	if i > 0:
		var previous := image.get_pixel(i-1, 3)
		if previous.r > 0. and absf(previous.a - grip.a) > .001:
			pads = image.get_pixel(i-1, 2).lerp(pads, .26)
			grip = previous.lerp(grip, .26)
	image.set_pixel(i, 2, pads)
	image.set_pixel(i, 3, grip)

func advance(from: float, to: float, dirt: Vector3) -> void:
	if to < TOUCH or from >= LIFT or to <= from:
		return
	if from < TOUCH:
		last = -1
		# Change the grip once per pass without consuming the gameplay RNG.
		_roll = fposmod(_roll + 2.39996323, TAU)
	if image == null:
		image = Image.create(SAMPLES, 4, false, Image.FORMAT_RGBAF)
		image.fill(Color.TRANSPARENT)
		for index in SAMPLES:
			image.set_pixel(index, 0, Color(0, 0, 0, -FADE))
			image.set_pixel(index, 1, Color(point(float(index)/(SAMPLES-1)).y, 0, 0, 0))
	var load_now := dirt + overflow
	var final := floori(smoothstep(TOUCH, LIFT, to) * (SAMPLES-1))
	for i in range(last+1, final+1):
		var old := image.get_pixel(i, 0)
		var fresh := (load_now - Vector3(old.r,old.g,old.b)).clamp(Vector3.ZERO,Vector3.ONE)
		var uv := image.get_pixel(i, 1)
		var amount := clampf(fresh.x*.6 + fresh.y*.9 + fresh.z*.5,0.,1.)
		if amount > 0.:
			image.set_pixel(i, 0, Color(load_now.x, load_now.y, load_now.z, time))
			image.set_pixel(i, 1, Color(uv.r, amount, fresh.y, fresh.z))
			_leave_print(i)
		dirty = true
	last = final

func finish(dirt: Vector3) -> void:
	if image == null:
		return
	for i in SAMPLES:
		var old := image.get_pixel(i, 0)
		# Negative values retain deposits which arrived behind the glove.
		var left := (dirt + overflow - Vector3(old.r,old.g,old.b)).clamp(Vector3.ZERO,Vector3.ONE)
		image.set_pixel(i, 0, Color(-left.x,-left.y,-left.z,old.a))
	overflow = Vector3.ZERO
	last = -1
	dirty = true

func sample_map() -> ImageTexture:
	if image != null and dirty:
		if texture == null:
			texture = ImageTexture.create_from_image(image)
		else:
			texture.update(image)
		dirty = false
	return texture
