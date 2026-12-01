class_name AsterAudioScore
extends Node

enum State { MENU, CALM, CONTACT, SIEGE, SUPER_TANK, CRITICAL, DEFEAT }
const CUES := ["menu", "calm", "contact", "siege", "supertank", "critical", "defeat"]
const LEVELS := [-18.0, -23.0, -21.0, -22.0, -20.0, -22.0, -16.0]
const PAUSES := [7.0, 24.0, 8.0, 17.0, 11.0, 15.0, INF]

var duck_db := 0.0
var _state := -1
var _deck: Array[AudioStreamPlayer] = []
var _active := 0
var _rest := 0.0
var _gain: Array[float] = [-68.0, -68.0]
var _variant := 0
var deck_events: Array[StringName] = [&"", &""]
var diagnostics
var review_overrides := {}
var _audition := false
var _active_level := 0.0

static func event_id(state: int) -> StringName:
	return StringName("music/" + CUES[state])

static func file_for(state: int, variant: int) -> String:
	return "score_%s_%02d.ogg" % [CUES[state], variant + 1]

func _ready() -> void:
	AsterAudioMix.ensure()
	for index in 2:
		var player := AudioStreamPlayer.new()
		player.bus = AsterAudioMix.MUSIC
		player.volume_db = -68.0
		player.finished.connect(_finished.bind(index))
		add_child(player)
		_deck.append(player)

func set_state(value: State) -> void:
	if value == _state:
		return
	_state = value
	_rest = 0.0 if value != State.CALM else 2.4
	_active = 1 - _active
	_deck[_active].stop()
	_gain[_active] = -54.0

func audition(state: int, variant: int, values: Dictionary) -> float:
	stop_audition()
	_state = state
	_rest = INF
	_audition = true
	return _start_deck(state, variant, values.get("pitch", 1.0), values.get("gain_db", LEVELS[state]))

func stop_audition() -> void:
	_state = -1
	_audition = false
	for player in _deck:
		player.stop()

func apply_diagnostic_filter() -> void:
	if diagnostics == null:
		return
	for index in _deck.size():
		if _deck[index].playing and not diagnostics.allowed(deck_events[index]):
			_deck[index].stop()
			if index == _active:
				_rest = 0.0

func _process(delta: float) -> void:
	if _state < 0:
		return
	var on: bool = AsterAudioMix.audible(AsterAudioMix.MUSIC) and (diagnostics == null or diagnostics.allowed(event_id(_state)))
	if on and not _deck[_active].playing and _rest < INF:
		_rest -= delta
		if _rest <= 0.0:
			_start()
	for index in 2:
		var deck := _deck[index]
		if not deck.playing:
			continue
		var playing := index == _active and on
		_gain[index] = move_toward(_gain[index], _active_level if playing else -68.0, delta * (24.0 if playing else 19.0))
		deck.volume_db = _gain[index] + duck_db
		if not playing and _gain[index] <= -68.0:
			deck.stop()

func _start() -> void:
	var values: Dictionary = review_overrides.get(event_id(_state), {})
	if _start_deck(_state, _variant % 2, values.get("pitch", 1.0), values.get("gain_db", LEVELS[_state])) <= 0.0:
		_rest = INF
		return
	_variant += 1

func _start_deck(state: int, variant: int, pitch: float, level: float) -> float:
	var clip := AsterAudioCatalog.load_sample(file_for(state, variant))
	if clip == null:
		clip = AsterAudioCatalog.load_sample(file_for(state, 0))
	if clip == null:
		return 0.0
	deck_events[_active] = event_id(state)
	_active_level = level
	_deck[_active].stream = clip
	_deck[_active].pitch_scale = pitch
	_deck[_active].volume_db = -54.0 + duck_db
	_gain[_active] = -54.0
	_deck[_active].play()
	return clip.get_length() / pitch

func _finished(index: int) -> void:
	if index == _active and _state >= 0 and not _audition:
		var values: Dictionary = review_overrides.get(event_id(_state), {})
		_rest = values.get("interval", PAUSES[_state])
