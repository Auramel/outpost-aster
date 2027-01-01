extends SceneTree
# --headless --fixed-fps 60 --script tests/audio05_operator.gd -- --automated
# Drive the same weapon and collision code as a match, with a fixed test listener.
const Catalog = preload("res://scripts/weapon_tuning.gd")
const Kind = Catalog.Kind
const Weapons = preload("res://scripts/operator_weapons.gd")
const GAME := preload("res://scenes/outpost.tscn")
const DT := 1. / 60.
var game: Node
var player: AsterPlayer
var audio: AsterWeaponAudio
var ammo: AsterBallistics
var checks := 0
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ", label)

func _count(cue: StringName) -> int:
	return audio.metrics.cues.get(cue, 0)

func _run() -> void:
	if not "--automated" in OS.get_cmdline_user_args():
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-a05-op-%d.cfg" % OS.get_process_id())
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	ammo = game.ballistics
	audio = player.weapon_audio
	audio._rng.seed = 723
	for node: Node in [game, game.assault, player]:
		node.set_physics_process(false)
	player.eye.make_current()
	player.global_position = Vector3(0., 400., 0.)
	player.rotation = Vector3.ZERO
	player.eye.rotation = Vector3.ZERO
	AsterArt.collider(game, Vector3(20., .2, 20.), Vector3(0., 399.9, 0.), AsterArt.SOLID)
	AsterArt.collider(game, Vector3(12., 32., .2), Vector3(0., 410., -8.), AsterArt.SOLID)
	await physics_frame
	await physics_frame
	_impacts()
	_remote_impacts()
	_guns()
	_reloads()
	await _interrupt()
	await _knife()
	_layer_budget()
	_split_bolt()
	_foley()
	_final_contacts()
	_variants()
	print("AUDIO-05 OPERATOR ", checks, " checks, ", failed, " failures, ", audio.metrics.cues)
	current_scene = null
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(20)
	quit(int(failed > 0))

func _fire() -> void:
	player._shot_timer = 0.
	player.fire_rifle()

func _impact(id: StringName, expected: int) -> void:
	_check(game.impact_audio.events.get(id, 0) == expected
		and game.impact_audio.metrics.cues.get(id, 0) == expected, "%s events and starts = %d" % [id, expected])

func _remote_impacts() -> void:
	var p := player.eye.global_position
	var source := Node3D.new()
	game.add_child(source)
	# End of travel in open space. The launcher can disappear in flight.
	var endpoint := p + Vector3.BACK * 42.
	ammo.fire_rocket(p, endpoint, 1., 3., 0., AsterTurretTuning.Payload.STANDARD, source)
	source.free()
	ammo.tick(3.)
	_impact(&"Grad_Hit", 1)
	var found := false
	for voice in game.impact_audio._voices:
		if voice.family == &"Grad_Hit" and voice.global_position.distance_to(endpoint) < .02:
			found = true
	_check(found, "standard rupture at flight end independent of its launcher")
	# The concrete slab at -8 catches the second shot before the designated end.
	ammo.fire_rocket(p, p + Vector3.FORWARD * 13., 1., 3., 0.)
	ammo.tick(2.)
	ammo.tick(2.)
	_impact(&"Grad_Hit", 2)
	found = false
	for voice in game.impact_audio._voices:
		if voice.family == &"Grad_Hit" and absf(voice.global_position.z + 7.9) < .04:
			found = true
	_check(found, "nearby rupture at first collision, no second event at end of travel")

func _impacts() -> void:
	player.weapons.issue(Kind.LAUNCHER)
	_fire()
	var shot := ammo._rounds[0]
	_check(_count(&"shot") == 1 and shot.impact_id == &"RG4_Hit" and ammo._cases.is_empty(), "single RG-4 launch")
	player.weapons.issue(Kind.RIFLE)
	ammo.tick(.15)
	_impact(&"RG4_Hit", 1)
	_check(shot.impact_id == &"" and ammo._rounds.is_empty(), "recycle RG-4 after switching to rifle")
	var origin := player.eye.global_position
	var tune: AsterTurretTuning = game.turret_tunings[AsterTurretTuning.Type.BULBA]
	tune.apply_upgrade(AsterTurretTuning.BulbaPath.SPECIAL_AMMO)
	_check(game.fire_rocket(origin, origin + Vector3.FORWARD * 4., 1.), "cluster launch")
	_check(not game.fire_rocket(origin, origin + Vector3.FORWARD * 4., 1.), "repeated launch refused")
	ammo.tick(2.)
	_impact(&"Grad_Cluster", 1)
	_impact(&"Grad_Hit", 0)
	_check(game.impact_audio.metrics.totals.get(&"wet", 0) == 2, "one local reflection per nearby detonation")
	ammo.fire(origin, Vector3.FORWARD, 2., 1., true, Vector3.ZERO, Vector3.ZERO, 4.)
	ammo.tick(.15)
	_impact(&"RG4_Hit", 1)
	_impact(&"Grad_Hit", 0)
	for id in [&"F3", &"P8"]:
		var before := _count(&"throw")
		player.weapons.select_grenade()
		_check(_count(&"throw") == before and player.weapons.throw_left == 0., "selecting a grenade is silent")
		player.weapons.throw_grenade()
		player.weapons.advance_throw(.17)
		_check(_count(&"throw") == before, "no premature release")
		player.weapons.advance_throw(.43)
		_check(_count(&"throw") == before + 1 and player.tool == 1, "one release and return")
		for item in game.get_children():
			if item is Weapons.Grenade and not item.is_queued_for_deletion():
				item._physics_process(.55)
		_impact(id, 1)
	player.weapons.select_grenade()
	player.weapons.throw_grenade()
	_check(player.weapons.throw_left == 0. and _count(&"throw") == 2, "empty pouches are silent")

func _guns() -> void:
	player.set_fire_fx_visible(false)
	for kind in [Kind.RIFLE, Kind.SNIPER, Kind.LMG, Kind.SHOTGUN]:
		player.weapons.issue(kind)
		audio.stop_all()
		var id: StringName = Catalog.IDS[kind]
		var family: StringName = id
		var spent := player.magazine
		var shots := _count(&"shot")
		var cases := ammo._cases.size()
		var rounds := ammo._rounds.size()
		player._update_aim(.4, kind == Kind.SNIPER)
		_fire()
		_check(_count(&"shot") == shots + 1 and player.magazine == spent - 1
			and ammo._rounds.size() == rounds + (9 if kind == Kind.SHOTGUN else 1), id + " one hidden attack")
		_check(ammo._cases.size() == cases + int(kind != Kind.SNIPER), id + " physical brass")
		var index: int = audio._previous[family]
		var clip: AudioStreamWAV = audio.Personal.PROFILES[family][&"fire"][index]
		var found := 0
		for voice in audio._shots:
			if voice.playing and voice.stream == clip and voice.bus == &"Weapon" and voice.pitch_scale == 1.:
				found += 1
		_check(found == 1, id + " original pitch and stable ID")
		if kind in [Kind.SNIPER, Kind.SHOTGUN]:
			var cue := &"bolt" if kind == Kind.SNIPER else &"pump"
			var before := _count(cue)
			var opened := _count(&"bolt_open")
			player._update_aim(.089, kind == Kind.SNIPER)
			_check(_count(cue) == before, id + " no early cycle")
			player._update_aim(.19, false)
			if kind == Kind.SNIPER:
				_check(_count(&"bolt_open") == opened, "SV-12 waits for the right hand")
			player._update_aim(.30, false)
			if kind == Kind.SNIPER:
				_check(_count(&"bolt_open") == opened+1 and _count(cue) == before, "SV-12 lifts before returning")
				player._update_aim(.23, false)
			_check(_count(cue) == before + int(kind == Kind.SNIPER), id + " only the sniper cycles after firing")
		_fire()
		_check(audio._previous[family] != index, id + " no immediate repeat")
		if kind == Kind.SHOTGUN:
			player.weapons.issue(Kind.RIFLE)
		for frame in 100:
			ammo.tick(DT)
		if kind == Kind.SHOTGUN:
			_check(audio._casings[0].stream in AsterAudio05Bank.ACTIONS[&"DK12"][&"case"], "DK-12 brass after swapping guns")
	player.set_fire_fx_visible(true)

func _reloads() -> void:
	for kind in 5:
		audio.stop_all()
		player.weapons.issue(kind)
		player.magazine = maxi(player.magazine - 2, 0)
		player.reload_rifle()
		player._advance_reload(player.reload_left)
		var expected := [&"reload_out", &"reload_in", &"reload_end"]
		if kind in [Kind.RIFLE, Kind.SNIPER, Kind.SHOTGUN]:
			expected.pop_back() # chamber already loaded
		var family: StringName = Catalog.IDS[kind]
		var actual := []
		for voice in audio._mechanics:
			if voice.playing:
				actual.append(voice.cue)
				_check(voice.family == family, "family on reload")
		_check(actual == expected, "%s full animation crossed once" % Catalog.IDS[kind])

	audio.stop_all()
	player.weapons.issue(Kind.SNIPER)
	player.magazine = 0
	player.reload_rifle()
	var bolts := _count(&"bolt")
	player._advance_reload(player._reload_duration*.75)
	_check(_count(&"bolt") == bolts, "bolt waits for fresh box")
	player._advance_reload(player.reload_left)
	_check(_count(&"bolt") == bolts+1, "empty rifle closes bolt once after seating")

func _interrupt() -> void:
	audio.stop_all()
	player.weapons.issue(Kind.LAUNCHER)
	player.magazine = 0
	player.reserve = 2
	player.reload_rifle()
	player._advance_reload(player._reload_duration * .4)
	var prior := _count(&"reload_in")
	_check(audio._mechanics[0].playing and audio._mechanics[0].cue == &"reload_out", "RG-4 partial reload")
	player.set_tool(2)
	_check(audio._mechanics[0].fade != null, "interruption fades the mechanism")
	for frame in 8:
		await process_frame
	_check(not audio._mechanics[0].playing and player.reload_left == 0. and player.magazine == 0 and player.reserve == 2
		and _count(&"reload_in") == prior, "interrupted reload cannot finish on RM-4")
	player.weapons.issue(Kind.SNIPER)
	_fire()
	prior = _count(&"bolt")
	player.set_tool(2)
	player.set_tool(1)
	player._update_aim(1., false)
	_check(_count(&"bolt") == prior, "no deferred bolt on return")
	player.magazine = 0
	player.reserve = 0
	player.weapon_audio.release_trigger()
	_fire()
	_fire()
	_check(_count(&"empty") == 1, "one dry click while held")

func _knife() -> void:
	audio.stop_all()
	player.set_tool(AsterPlayer.KNIFE_SLOT)
	player.weapons.strike(false)
	_check(_count(&"slash") == 1 and _count(&"cut_hit") == 0, "K-9 miss")
	var target: AsterBug = game.assault.spawn_enemy(player.global_position + Vector3.FORWARD * 1.36)
	target.set_physics_process(false)
	target.hp = 500.
	await physics_frame
	await physics_frame
	player.eye.rotation.x = asin(player.eye.global_position.direction_to(target.hit_point()).y)
	for stab in [false, true]:
		var move := &"stab" if stab else &"slash"
		var hit := &"stab_hit" if stab else &"cut_hit"
		var before := _count(move)
		var hp := target.hp
		player.weapons.strike(stab)
		_check(target.hp < hp and _count(move) == before + 1 and _count(hit) == 1
			and audio._blade.stream in AsterAudio05Bank.ACTIONS[&"K9"][hit], "K-9 " + move + " and confirmed hit")

func _layer_budget() -> void:
	audio.stop_all()
	var before := _count(&"shot")
	var layers: int = audio.metrics.totals.get(&"layers", 0)
	for index in audio.WET_VOICES + 1:
		audio.shot(&"lmg")
	_check(_count(&"shot") == before + audio.WET_VOICES + 1 and audio.metrics.totals.get(&"layers", 0) == layers + audio.WET_VOICES,
		"full wet group never drops a dry attack")
	audio.stop_all()

func _mechanism(cue: StringName) -> AsterWeaponAudio.Voice:
	for voice in audio._mechanics:
		if voice.playing and voice.cue == cue:
			return voice
	return null

func _split_bolt() -> void:
	audio.stop_all()
	player.weapons.issue(Kind.SNIPER)
	player.magazine = 1
	player.reserve = 5
	var open := _count(&"bolt_open")
	var close := _count(&"bolt")
	_fire()
	player._advance_reload(.119)
	player._update_aim(.119, false)
	_check(_count(&"bolt_open") == open and _count(&"bolt") == close, "no early bolt on the last shot")
	player._advance_reload(.16)
	player._update_aim(.16, false)
	var lift := _mechanism(&"bolt_open")
	_check(lift != null and lift.stream == audio.Personal.ACTIONS[&"sniper"][&"open"]
		and _count(&"bolt_open") == open+1 and _count(&"bolt") == close, "last shot sounds only the opening")
	var to_seat := player.reload_left - .20 * player._reload_duration
	player._advance_reload(to_seat)
	player._update_aim(to_seat, false)
	_check(_count(&"bolt") == close, "no closing stroke with the bolt held back")
	player._advance_reload(player.reload_left)
	_check(_count(&"bolt") == close+1 and _count(&"bolt_open") == open+1, "one closing stroke after the magazine")

func _foley() -> void:
	for kind in 5:
		var id: StringName = Catalog.IDS[kind]
		var incoming: float = [.627,.066,.331,.114,.415][kind]
		for retained in [false,true]:
			if retained and kind == Kind.LAUNCHER:
				continue
			var duration := Catalog.reload_duration(kind,player._balance,retained)
			var contact := .636 if kind == Kind.LAUNCHER else .72
			var draw := .50 if kind == Kind.LAUNCHER else .505
			if kind == Kind.LMG:
				contact = 135./270. if retained else 160./331.
				draw = 99./270. if retained else 128./331.
			var onset := contact - incoming / duration
			audio.stop_all()
			var count := _count(&"pouch")
			audio.reload_progress(draw-.01,draw+.01,id,retained,duration)
			audio.reload_progress(draw+.01,draw+.02,id,retained,duration)
			var fabric := _mechanism(&"pouch")
			_check(fabric != null and fabric.stream in AsterMovementBank.GEAR[&"crouch" if retained else &"stand"]
				and _count(&"pouch") == count+1, id + " one fabric cue at the draw")
			audio.cancel_reload()
			_check(fabric != null and fabric.fade != null, id + " interrupted fabric fades")
			audio.stop_all()
			count = _count(&"reload_in")
			audio.reload_progress(onset-.02,onset-.0001,id,retained,duration)
			_check(_count(&"reload_in") == count, id + " insertion not early")
			audio.reload_progress(onset-.0001,onset+.0001,id,retained,duration)
			var insert := _mechanism(&"reload_in")
			_check(insert != null and _count(&"reload_in") == count+1
				and insert.stream == audio.Personal.ACTIONS[id][&"in"], id + " aligned contact")
			audio.reload_progress(onset+.0001,1.,id,retained,duration)
			var finish := _mechanism(&"reload_end")
			if kind == Kind.LMG:
				_check(finish != null and finish.stream == audio.Personal.ACTIONS[id][&"end"]
					and (_mechanism(&"charge") == null) == retained, "partial M75 closes only the cover")
			elif kind == Kind.SNIPER:
				_check((_mechanism(&"bolt") == null) == retained, "only an empty SV-12 closes")
	audio.stop_all()
	audio.reload_progress(.05,.06,&"lmg",false,Catalog.RELOAD[Kind.LMG])
	_check(_mechanism(&"cover_lift") != null, "M75 opens cover")
	audio.reload_progress(.6,.615,&"lmg",false,Catalog.RELOAD[Kind.LMG])
	_check(_mechanism(&"belt") != null, "M75 lays the belt after the box seats")
	audio.stop_all()
	audio.shot(&"lmg",true)
	var reports := AsterWeaponAudio.MountedReport.takes()
	_check(audio._shots.any(func(v): return v.playing and absf(v.pitch_scale - AsterWeaponAudio.MOUNTED_PITCH) <= .0181 and v.stream in reports),
		"KP-12 independent shot family")
	var dry: Array = AsterAudio05Bank.PROFILES[&"M75"][&"near"]
	_check(reports.size() == dry.size() and reports.size() == 8,"KP-12 complete variation bank")
	for i in reports.size():
		_check(reports[i] != dry[i] and reports[i].data != dry[i].data and reports[i].get_length() == dry[i].get_length(),
				"KP-12 processing keeps the source and duration " + str(i))
	_check(_mechanism(&"feed") != null and _mechanism(&"feed").stream in AsterAudio05Bank.PROFILES[&"T1"][&"mech"],
		"KP-12 separate feed contact")
	audio.mounted_reload(0.,.23)
	_check(_mechanism(&"reload_out") == null, "KP-12 independent cassette timing")
	audio.mounted_reload(.23,1.)
	_check(_mechanism(&"reload_out") != null and _mechanism(&"reload_end") != null
		and _mechanism(&"pouch") == null, "mounted weapon has no pouch")
	audio.stop_all()

func _final_contacts() -> void:
	# Pulse around each expected start, independent of the runtime cue table.
	# Let the complete tail play, even if audio is launched a physics tick late.
	for kind in 5:
		var id: StringName = Catalog.IDS[kind]
		var duration: float = player._balance.rifle_reload if kind == Kind.RIFLE else Catalog.RELOAD[kind]
		var contact: float = [.94,.925,.68,274./331.,.928][kind]
		var lead: float = [.421,.248,.202,.242,.454][kind]
		var part: StringName = [&"end",&"close",&"end",&"charge",&"end"][kind]
		var cue: StringName = audio.CUES[part]
		var onset := contact - lead / duration
		audio.stop_all()
		audio.reload_progress(onset-.02,onset-.0001,id,false,duration)
		_check(_mechanism(cue) == null, id + " no premature final contact")
		audio.reload_progress(onset-.0001,onset+.0001,id,false,duration)
		var clip := _mechanism(cue)
		_check(clip != null and clip.stream == audio.Personal.ACTIONS[id][part], id + " aligned final contact")
		_check(clip != null and onset*duration + DT + clip.stream.get_length()/clip.pitch_scale <= duration,
			id + " final contact finishes before the next shot")
	audio.stop_all()

func _variants() -> void:
	audio._takes.clear()
	for id in audio.Personal.PROFILES:
		var family: StringName = id
		var size: int = audio.Personal.PROFILES[family][&"fire"].size()
		var last := -1
		var unique := true
		var aligned := true
		for cycle in 3:
			var heard := []
			for take in size:
				audio.shot(id)
				var index: int = audio._previous[family]
				unique = unique and index != last and index not in heard
				heard.append(index)
				last = index
				var echo := audio._wet[0]
				aligned = aligned and echo.playing and echo.stream == audio.Personal.PROFILES[family][echo.cue][index]
				audio.stop_all()
		_check(unique, id + " uses all takes before repeating, including across sets")
		_check(aligned, id + " reflection matches the dry take")
