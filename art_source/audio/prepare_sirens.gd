extends SceneTree

# Run once on macOS with --headless --path . --script art_source/audio/prepare_sirens.gd
# Keep the first attack intact. Crossfade the tail into the matching phase just
# before loop_begin, so subsequent passes don't repeat the initial lead-in.
const RATE := 48000

func _initialize() -> void:
	var horde := _prepare("орда.mp3", "horde", 0, 1600, 44200, 1600)
	# First pulse at ~265 ms, last one ends at ~27900 ms. Replay 42 full beats.
	var breach := _prepare("жук на базе.mp3", "breach", 205, 650, 27950, 120)
	quit(0 if horde and breach else 1)

func _prepare(source: String, key: String, trim_ms: int, begin_ms: int, end_ms: int, fade_ms: int) -> bool:
	var input := ProjectSettings.globalize_path("res://art_source/audio/" + source)
	var scratch := ProjectSettings.globalize_path("res://.tools/tmp")
	DirAccess.make_dir_recursive_absolute(scratch)
	var wav := scratch.path_join("siren-%s-%d.wav" % [key, OS.get_process_id()])
	var log := []
	var status := OS.execute("/usr/bin/afconvert", ["-f", "WAVE", "-d", "LEI16@48000", "-c", "1", input, wav], log, true)
	var clip := AudioStreamWAV.load_from_file(wav) if status == 0 else null
	if FileAccess.file_exists(wav):
		DirAccess.remove_absolute(wav)
	if clip == null or clip.mix_rate != RATE or clip.stereo or clip.format != AudioStreamWAV.FORMAT_16_BITS:
		push_error("Cannot decode %s as mono PCM at 48 kHz. %s" % [source, log])
		return false
	var first := begin_ms * 48
	var end := end_ms * 48
	var overlap := fade_ms * 48
	var pcm := clip.data.slice(2 * trim_ms * 48, 2 * (trim_ms * 48 + end))
	if overlap > first or pcm.size() != 2 * end:
		push_error("Invalid loop points for " + source)
		return false
	for i in overlap:
		var phase := i * PI * 0.5 / (overlap - 1)
		var tail := (end - overlap + i) * 2
		var head := (first - overlap + i) * 2
		var value := pcm.decode_s16(tail) * cos(phase) + pcm.decode_s16(head) * sin(phase)
		if absf(value) >= 32767.0:
			push_error("Crossfade clips in " + source)
			return false
		pcm.encode_s16(tail, roundi(value))
	clip.data = pcm
	clip.loop_begin = first
	clip.loop_end = end
	clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
	var error := ResourceSaver.save(clip, "res://assets/audio/base/%s_siren.res" % key)
	print(key, " frames=", end, " loop_begin=", first, " saved=", error_string(error))
	return error == OK
