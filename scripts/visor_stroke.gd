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

# A scanline across the pane. Each sample stores the exterior load removed
# at last contact, its time, and the same centre used by the hand pose.
var image: Image
var texture: ImageTexture
var time := 0.
var last := -1
var overflow := Vector3.ZERO
var dirty := false

func reset() -> void:
	image = null
	texture = null
	time = 0.
	overflow = Vector3.ZERO
	last = -1
	dirty = false

func advance(from: float, to: float, dirt: Vector3) -> void:
	if to < TOUCH or from >= LIFT or to <= from:
		return
	if from < TOUCH:
		last = -1
	if image == null:
		image = Image.create(SAMPLES, 2, false, Image.FORMAT_RGBAF)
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
