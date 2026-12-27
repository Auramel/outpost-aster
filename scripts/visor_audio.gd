extends AudioStreamPlayer

# One local take contains reach, contact, drag and release, timed to WIPE_TIME.
const CLOTH := preload("res://assets/audio/visor/cloth.wav")
const DAMP := preload("res://assets/audio/visor/damp.wav")
const Weather := preload("res://scripts/operator_weather.gd")
const LEVEL_DB := -4.
const FADE_OUT := .020

var metrics := AsterAudioMetrics.new()
var _fade: Tween

func _init() -> void:
	name = "VisorWipe"
	bus = &"PlayerMovement"

static func damp_glass(weather: Weather) -> bool:
	# Only the exterior touches the glove. Include late splashes and fresh
	# streaks, but not condensation or permanent stains outside the arc.
	var stroke := weather.stroke
	var blood := weather.deposits.y + stroke.overflow.y
	if stroke.image == null:
		return blood > 0.
	for i in stroke.SAMPLES:
		var lifted := stroke.image.get_pixel(i, 0)
		if blood > lifted.g or (stroke.time - lifted.a < stroke.FADE and stroke.image.get_pixel(i, 1).b > 0.):
			return true
	return false

func begin(weather: Weather) -> void:
	if _fade:
		_fade.kill()
		_fade = null
	stop()
	var damp := damp_glass(weather)
	stream = DAMP if damp else CLOTH
	volume_db = LEVEL_DB
	play()
	metrics.count(&"started")
	metrics.count_cue(&"damp" if damp else &"cloth")

func cancel() -> void:
	if not playing or _fade:
		return
	# A pause cancels the gesture. Do not resume a leftover tail on return.
	_fade = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade.tween_property(self, "volume_db", -70., FADE_OUT)
	_fade.tween_callback(stop)
