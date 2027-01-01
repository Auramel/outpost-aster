extends RefCounted
## A short, low receiver thump from the approved Audio-05 near takes.
## One processed sample per shot (player and crew). No doubled attack,
## extra mixer voice, or change to the portable M-75 and room recordings.
const PITCH := .69
const BANK := AsterAudio05Bank.PROFILES[&"M75"]
static var _near: Array[AudioStreamWAV] = []


static func prepare() -> void:
	if _near.is_empty():
		for take: AudioStreamWAV in BANK[&"near"]:
			_near.append(_shape(take))


static func takes() -> Array[AudioStreamWAV]:
	prepare()
	return _near


static func _shape(take: AudioStreamWAV) -> AudioStreamWAV:
	if take.stereo or take.format != AudioStreamWAV.FORMAT_16_BITS:
		push_error("Mounted report needs mono PCM16")
		return take
	var pcm := take.data
	var rate := float(take.mix_rate)
	# Keep the original crack. Emphasize the pressure wave around 85 Hz at
	# playback pitch, clearing the low end before the next 13 Hz belt cycle.
	var omega := TAU*85./(PITCH*rate)
	var alpha := sin(omega)/(2.*1.18)
	var b := alpha/(1.+alpha)
	var a1 := 2.*cos(omega)/(1.+alpha)
	var a2 := (1.-alpha)/(1.+alpha)
	var x1 := 0.
	var x2 := 0.
	var y1 := 0.
	var y2 := 0.
	for i in range(0,pcm.size(),2):
		var x := pcm.decode_s16(i)/32768.
		var low := b*(x-x2)+a1*y1-a2*y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = low
		var t := i/(2.*rate*PITCH)
		var weight := 1.-smoothstep(.032,.086,t)
		var value := x + low*(.45+2.35*weight)
		pcm.encode_s16(i,roundi(32767.*.78*tanh(value*1.52)))
	var shaped := AudioStreamWAV.new()
	shaped.format = take.format
	shaped.mix_rate = take.mix_rate
	shaped.data = pcm
	return shaped
