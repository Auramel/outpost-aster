class_name AsterAudioMetrics
extends RefCounted

var totals: Dictionary[StringName, int] = {}
var cues: Dictionary[StringName, int] = {}

func count(event: StringName, amount := 1) -> void:
	totals[event] = totals.get(event, 0) + amount

func count_cue(cue: StringName) -> void:
	cues[cue] = cues.get(cue, 0) + 1
