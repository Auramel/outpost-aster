extends RefCounted
## Shared observer for release packs before and after the Audio-05 changes.
## Count occupied players at physics boundaries. Never allocate per shot or record PCM here.
const Catalog = preload("res://scripts/weapon_tuning.gd")
const BUSES := [&"Master", &"Weapon", &"Turrets", &"Bugs", &"Machines", &"Environment", &"PlayerMovement"]

class Pool:
	var nodes: Array[Node] = []
	var peak := 0
	var sum := 0
	var saturated := 0
	var spatial_layers := false
	var extra_peak := 0
	var extra_sum := 0

	func sample() -> int:
		var count := 0
		var extras := 0
		for node in nodes:
			if node.playing:
				count += 1
				if spatial_layers and node.layer != &"dry":
					extras += 1
		extra_peak = maxi(extra_peak, extras)
		extra_sum += extras
		peak = maxi(peak, count)
		sum += count
		saturated += int(count == nodes.size())
		return count

var _game: Node
var _player: AsterPlayer
var _sources := {}
var _pools: Dictionary[String, Pool] = {}
var _before: Dictionary
var _ticks := 0
var _max_playing := 0
var _lmg := false
var _last_magazine := 0
var _spent := 0
var _reload := false
var _bus_peak := {}
var _sound_path: Object
var _start_count := Vector3i.ZERO

func setup(game: Node, key: int, lmg: bool) -> void:
	_game = game
	_player = game.player
	_sources = {"bugs":game.bug_movement_audio, "machines":game.machine_audio,
		"turrets":game.turret_audio, "weapon":_player.weapon_audio,
		"environment":game.environment_audio, "movement":_player.movement_audio}
	if "impact_audio" in game:
		_sources.impact = game.impact_audio
	if "acoustics" in game:
		_sound_path = game.acoustics
		if "--open-paths" in OS.get_cmdline_user_args():
			_sound_path.enabled = false
	var stream := key + 5
	for service in _sources.values():
		if "_rng" in service:
			service._rng.seed = stream
		stream += 1
	game.environment_audio._gust_wait = game.environment_audio._rng.randf_range(12., 22.)
	_lmg = lmg
	if lmg:
		var tuning: AsterTuning = _player.weapons.tunings[Catalog.Kind.LMG]
		if "enhanced" in tuning:
			tuning.set("enhanced", true)
		else:
			# The original Audio-05 pack had rank upgrades.
			for path in tuning.path_count():
				for rank in tuning.level_cap(path):
					tuning.apply_upgrade(path)
		_player.weapons.issue(Catalog.Kind.LMG)

func _group(name: String, voice: Node) -> String:
	match name:
		"weapon":
			if voice is AudioStreamPlayer and voice in _sources.weapon._shots:
				return "shots"
			if voice is AudioStreamPlayer3D and voice in _sources.weapon._casings:
				return "casings"
			if voice is AudioStreamPlayer and voice in _sources.weapon._mechanics:
				return "mechanics"
			return "reflections" if voice is AudioStreamPlayer else "blade"
		"machines": return "machine_events" if voice in _sources.machines._events else "machine_loops"
		"bugs": return "steps" if voice in _sources.bugs._step_voices else "wings"
	return name

func _snapshot() -> Dictionary:
	var snapshot := {}
	for name in _sources:
		var meter: AsterAudioMetrics = _sources[name].metrics
		snapshot[name] = meter.totals.duplicate()
		snapshot[name + "_cues"] = meter.cues.duplicate()
	if _lmg and "shot_stats" in _sources.weapon:
		snapshot.lmg = _sources.weapon.shot_stats[&"lmg"].duplicate()
	if _sound_path:
		snapshot.paths = _sound_path.stats().duplicate()
	return snapshot

func start() -> void:
	for name in _sources:
		var service: Node = _sources[name]
		for voice: Node in service.find_children("*", "", true, false):
			if voice is AudioStreamPlayer or voice is AudioStreamPlayer3D:
				var label := _group(name, voice)
				if not _pools.has(label):
					_pools[label] = Pool.new()
					_pools[label].spatial_layers = label in ["turrets", "impact"] and "layer" in voice
				_pools[label].nodes.append(voice)
	_before = _snapshot()
	_start_count = _game.assault.horde.launched
	_last_magazine = _player.magazine
	_game.get_tree().physics_frame.connect(_sample)
	if _lmg:
		Input.action_press(&"fire")

func _sample() -> void:
	_ticks += 1
	var playing := 0
	for label in _pools:
		playing += _pools[label].sample()
	_max_playing = maxi(_max_playing, playing)
	if _ticks % 6 == 0:
		for bus: StringName in BUSES:
			var idx := AudioServer.get_bus_index(bus)
			var peak := maxf(AudioServer.get_bus_peak_volume_left_db(idx, 0), AudioServer.get_bus_peak_volume_right_db(idx, 0))
			_bus_peak[bus] = maxf(_bus_peak.get(bus, -200.), peak)
	if _lmg:
		_spent += maxi(0, _last_magazine - _player.magazine)
		_last_magazine = _player.magazine
		if not _reload and _player.reload_left > 0.:
			_reload = true
			Input.action_release(&"fire")

func finish() -> void:
	_game.get_tree().physics_frame.disconnect(_sample)
	_sample()
	if _lmg:
		Input.action_release(&"fire")
	var occupied := {}
	for name in _pools:
		var pool: Pool = _pools[name]
		occupied[name] = {"limit":pool.nodes.size(), "peak":pool.peak, "mean":float(pool.sum)/_ticks,
			"full_ticks":pool.saturated}
		if pool.spatial_layers:
			occupied[name].extra_peak = pool.extra_peak
			occupied[name].extra_mean = float(pool.extra_sum)/_ticks
	var counts := _snapshot()
	for name in counts:
		for key in counts[name]:
			# Gauges and whole-match high water marks are not additive.
			if key not in [&"peak_rays", &"active", &"loop_peak_active", &"peak"]:
				counts[name][key] -= _before[name].get(key, 0)
	print("AUDIO05 ", JSON.stringify({"counts":counts, "pools":occupied, "peak":_max_playing, "ticks":_ticks,
		"bus_peak_db":_bus_peak, "rate":AudioServer.get_mix_rate(), "stereo":AudioServer.get_speaker_mode() == AudioServer.SPEAKER_MODE_STEREO,
		"spent":_spent, "reloaded":_reload and _player.magazine == _player.magazine_capacity(),
		"paths":_sound_path.enabled if _sound_path else false,
		"horde":_game.assault.horde.active, "launched":_start_count}))
