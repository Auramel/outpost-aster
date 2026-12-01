extends Node

var _effect: AudioEffectCapture
var _file: FileAccess
var _path := ""
var _frames := 0
var _peak := 0.0
var _nonzero := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	AsterAudioMix.ensure()
	_effect = AudioEffectCapture.new()
	_effect.buffer_length = 1.6
	AudioServer.add_bus_effect(0, _effect)

func start(path: String) -> void:
	_path = path
	_effect.clear_buffer()
	_frames = 0
	_peak = 0.0
	_nonzero = 0
	_file = FileAccess.open(path, FileAccess.WRITE)
	assert(_file != null, "Cannot write capture to %s" % path)
	_file.store_buffer("RIFF".to_ascii_buffer())
	_file.store_32(0)
	_file.store_buffer("WAVEfmt ".to_ascii_buffer())
	_file.store_32(16)
	_file.store_16(1)
	_file.store_16(2)
	var rate := roundi(AudioServer.get_mix_rate())
	_file.store_32(rate)
	_file.store_32(rate * 4)
	_file.store_16(4)
	_file.store_16(16)
	_file.store_buffer("data".to_ascii_buffer())
	_file.store_32(0)

func _process(_delta: float) -> void:
	if _file == null:
		return
	var count := _effect.get_frames_available()
	if count == 0:
		return
	var frames := _effect.get_buffer(count)
	var interleaved := PackedByteArray()
	interleaved.resize(count * 4)
	for index in count:
		var sample := frames[index]
		var peak := maxf(absf(sample.x), absf(sample.y))
		_peak = maxf(_peak, peak)
		_nonzero += int(peak > 0.0001)
		interleaved.encode_s16(index * 4, roundi(clampf(sample.x, -1.0, 1.0) * 32767.0))
		interleaved.encode_s16(index * 4 + 2, roundi(clampf(sample.y, -1.0, 1.0) * 32767.0))
	_file.store_buffer(interleaved)
	_frames += count

func stop() -> void:
	if _file == null:
		return
	_process(0.0)
	_file.seek(4)
	_file.store_32(36 + _frames * 4)
	_file.seek(40)
	_file.store_32(_frames * 4)
	_file.close()
	_file = null
	print("ASTER AUDIO CAPTURE %s | frames=%d | signal_frames=%d | peak_dbfs=%.2f | discarded=%d" % [
		_path, _frames, _nonzero, linear_to_db(maxf(0.000001, _peak)), _effect.get_discarded_frames()])

func _exit_tree() -> void:
	stop()
	for index in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, index) == _effect:
			AudioServer.remove_bus_effect(0, index)
			break
