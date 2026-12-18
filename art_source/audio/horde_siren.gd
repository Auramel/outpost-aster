extends SceneTree

# Original two-row mechanical alarm. Render once offline, without external
# recordings, random noise, runtime synthesis or an audio import preset.
const RATE := 48000
const SECONDS := 6
const FRAMES := RATE * SECONDS
const DESTINATION := "res://assets/audio/base/horde_siren.res"

func _initialize() -> void:
	var dry := PackedFloat64Array()
	dry.resize(FRAMES)
	for i in FRAMES:
		dry[i] = _rotor(float(i) / RATE)
	var loop := PackedFloat64Array()
	loop.resize(FRAMES)
	var peak := 0.0
	for i in FRAMES:
		# Wrap reflections from the previous period into the first samples.
		loop[i] = dry[i] + .17 * dry[i - 2544] + .12 * dry[i - 8256] + .07 * dry[i - 13248]
		peak = maxf(peak, absf(loop[i]))
	var pcm := PackedByteArray()
	pcm.resize(FRAMES * 2)
	var power := 0.0
	for i in FRAMES:
		var sample := .68 * loop[i] / peak
		power += sample * sample
		pcm.encode_s16(i * 2, roundi(sample * 32767.0))
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = RATE
	clip.data = pcm
	clip.loop_begin = 0
	clip.loop_end = FRAMES
	clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
	var error := ResourceSaver.save(clip, DESTINATION)
	print("ALARM samples=", FRAMES, " RMS dBFS=", linear_to_db(sqrt(power / FRAMES)),
		" peak dBFS=", linear_to_db(.68), " seam delta=", pcm.decode_s16(0) - pcm.decode_s16(pcm.size() - 2))
	quit(error)

func _rotor(t: float) -> float:
	# Integral of the angular speed. Both port counts and the slow horn
	# rotation complete whole cycles, including the slight bearing flutter.
	var cycle := TAU * t / SECONDS
	var phase := TAU * 73.0 * t - SECONDS * (17.0 * sin(cycle) + 1.65 * sin(2.0 * cycle))
	phase += .023 * sin(31.0 * cycle) + .008 * sin(53.0 * cycle)
	var horn := .84 - .15 * cos(cycle) + .07 * sin(4.0 * cycle)
	var low := _row(5.0 * phase)
	var high := _row(6.0 * phase + .34)
	return horn * (low + .67 * high + .06 * sin(2.0 * phase))

func _row(angle: float) -> float:
	return sin(angle) + .31 * sin(2.0 * angle + .47) + .16 * sin(3.0 * angle + .86) + .07 * sin(4.0 * angle + .2)
