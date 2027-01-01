extends RefCounted

# Guard fire is external. Share the 48 existing wall voices, priority,
# occlusion and secondary quota, never the player's non-spatial attack.
const Personal := preload("res://scripts/stcs_audio.gd")
const BUS := &"Weapon"
var pool: AsterTurretAudio


func shot(source: Node3D, at: Vector3, key: StringName) -> void:
	pool.metrics.count(&"guard_events")
	if not pool.can_process():
		return
	var ear := pool._listener()
	var sniper := key == &"sniper"
	var mount := key == &"hmg"
	var limit := 160. if sniper else 110.
	if not ear or ear.global_position.distance_squared_to(at) >= limit * limit:
		return
	var distance := ear.global_position.distance_to(at)
	var unit := 12. if sniper or mount else 8.
	var level := -14. if mount else -16.
	var rms := -11. if sniper else -17.
	var main := pool._primary(ear.global_position, pool._score(distance, unit, limit, level + rms))
	if not main:
		pool.metrics.count(&"guard_pool")
		return
	var clips: Dictionary = AsterAudio05Bank.PROFILES[&"M75"] if mount else Personal.PROFILES[key]
	var dry: Array = AsterWeaponAudio.MountedReport.takes() if mount else clips[&"fire"]
	var index := pool._index(key, dry.size(), source)
	var pitch := AsterWeaponAudio.MOUNTED_PITCH + pool._rng.randf_range(-.018, .018) if mount else 1.
	pool._start(main, &"dry", dry[index], key, source, at, BUS, level, unit, limit, .10 if sniper else .045, rms)
	main.pitch_scale = pitch
	pool.metrics.count(&"guard_started")
	if mount and distance < 16.:
		var feed: Array = AsterWeaponAudio.MOUNTED_FEED
		_part(source, at, key, feed[pool._index(&"guard_feed", feed.size(), null)], .94)
	if distance < 36. and pool.acoustics:
		var wet := pool._spare()
		if wet:
			var zone := pool.acoustics.zone(at, source)
			var clip: AudioStreamWAV = clips[AsterWeaponAudio.REPLIES[zone] if mount else zone][index]
			var gain := 1. - smoothstep(unit, 36., distance)
			pool._start(wet, &"wet", clip, key, source, at, BUS, level - 5. + linear_to_db(maxf(gain, .0001)), unit, limit)
			wet.pitch_scale = pitch


func reload_progress(source: Node3D, key: StringName, before: float, after: float, duration: float) -> void:
	if key == &"hmg":
		for event: Array in AsterWeaponAudio.MOUNTED:
			if before < event[0] and after >= event[0]:
				var clips: Array = AsterAudio05Bank.ACTIONS[&"M75"][event[1]]
				_part(source, source.global_position + Vector3.UP, key, clips[pool._index(event[1], clips.size(), null)])
		return
	for cue: Array in AsterWeaponAudio.RELOAD[key]:
		var start: float = cue[0] - cue[1] / duration
		if before < start and after >= start:
			_part(source, source.global_position + Vector3.UP, key, Personal.ACTIONS[key][cue[2]])


func cycle(source: Node3D, previous: float, current: float, empty: bool) -> void:
	var point := source.global_position + Vector3.UP
	var opening := AsterWeaponAudio.EMPTY_LIFT if empty else AsterWeaponAudio.BOLT_START
	if previous < opening and current >= opening:
		_part(source, point, &"sniper", Personal.ACTIONS[&"sniper"][&"open"], 1.08)
	if not empty and previous < AsterWeaponAudio.BOLT_RETURN and current >= AsterWeaponAudio.BOLT_RETURN:
		_part(source, point, &"sniper", Personal.ACTIONS[&"sniper"][&"close"], 1.09)


func _part(source: Node3D, at: Vector3, key: StringName, clip: AudioStreamWAV, pitch := 1.) -> void:
	var ear := pool._listener()
	if not pool.can_process() or not ear or ear.global_position.distance_squared_to(at) >= 16. ** 2:
		return
	var voice := pool._spare()
	if voice:
		pool._start(voice, &"mech", clip, key, source, at, BUS, -14., 3., 16.)
		voice.pitch_scale = pitch
