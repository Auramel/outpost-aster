extends Node3D
## One physics adapter per match. The native director owns intent, travel
## and leases. Only the main thread applies orders to actual gameplay objects.

const Rest := preload("res://scripts/garrison_rest.gd")
const Routes := preload("res://scripts/garrison_routes.gd")
const View := preload("res://scripts/garrison_view.gd")
const Combat := preload("res://scripts/garrison_combat.gd")
const Transport := preload("res://scripts/garrison_transport.gd")
const Catalog := preload("res://scripts/weapon_tuning.gd")
const Weather := preload("res://scripts/operator_weather.gd")
const Suit := preload("res://scripts/operator_config.gd")
const N := AsterBalance.GARRISON_MAX
const INPUT := 5
const OUTPUT := 8
const AT_GRIPS := 1 << 4
const BED := 60
const AID := 80
const WEAPONS := [&"hmg", &"hmg", &"sniper", &"rifle", &"lmg", &"rifle", &"lmg", &"rifle",
	&"", &"", &"", &"", &"", &"", &"", &"rifle", &"rifle", &"rifle", &"",
	# Paired west and east outwork billets, in addition to the main wall.
	&"rifle", &"rifle", &"rifle", &"rifle", &"rifle", &"rifle", &"rifle", &"rifle"]
const ARMS := {&"rifle": Catalog.Kind.RIFLE, &"sniper": Catalog.Kind.SNIPER, &"lmg": Catalog.Kind.LMG}
enum Job { POST, REPAIR, REFILL, REST, ASSIST, SHELTER, QUEUE, HAUL, STAND_BY, WALK_OUT }

var game: Node
var routes := Routes.new()
var combat := Combat.new()
var transport := Transport.new()
var brain := AsterGarrison.new()
var command := preload("res://scripts/garrison_command.gd").new()
var roster: Array[Dictionary] = []
var points: PackedVector3Array
var looks: PackedVector3Array
var beds: PackedVector3Array
var clock := 0.
var arrivals := 0
var losses := 0
var unarmed_seconds := 0.
var shots := 0
var active := 0
var _positions := PackedVector3Array()
var _input := PackedInt32Array()
var _dead: Array[Dictionary] = []
var _voices: Array[AudioStreamPlayer3D] = []
var _visual := true
var _frame := View.CameraFrame.new()
var _stock_revision := -1
var _available := PackedByteArray()
var _storm := false
var _profile := false
var _running := false
var cpu := PackedInt64Array([0,0,0,0,0,0,0])


func setup(scene: Node, count: int, simulation_only := false) -> void:
	game = scene
	var options := OS.get_cmdline_user_args()
	_visual = not simulation_only and DisplayServer.get_name() != "headless"
	_profile = "--garrison-profile" in options
	var b: AsterBalance = game.balance
	var map: Dictionary = routes.setup(game,Transport.PAD)
	points = map.points
	looks = map.looks
	beds = map.beds
	add_child(transport)
	transport.setup(game)
	Rest.install(self, points, _visual)
	combat.setup(game, self)
	_positions.resize(N)
	_input.resize(N*INPUT)
	_available.resize(AsterSupply.Ammo.size())
	for i in N:
		roster.append({})
	if not brain.setup(map, count, {"ammo": b.garrison_resupply, "wound": b.garrison_wound,
			"delay": b.garrison_replacement_delay, "flight": maxf(.01,b.garrison_flight),
			"landing": b.garrison_landing, "one": "--garrison-one" in options}):
		push_error("Garrison map/configuration rejected")
		return
	for i in count:
		if brain.identity(i):
			_spawn(i, points[i], true)
	_running = true


func _spawn(i: int, place: Vector3, initial: bool) -> void:
	var id := brain.identity(i)
	var body: Routes.Soldier = routes.create_body(self, place)
	body.name = "Crew%d_%d" % [i, id]
	body.alive = true
	body.hit.connect(_body_hit.bind(id))
	var facing := AsterArt.horizontal(looks[i] - points[i]).normalized() if initial else Vector3.BACK
	body.rotation.y = atan2(-facing.x,-facing.z)
	var weapon: StringName = WEAPONS[i]
	var cap := 0
	var reserve := 0
	var kind := -1
	if ARMS.has(weapon):
		var index: int = ARMS[weapon]
		var tuning: AsterTuning = game.player.weapons.tunings[index]
		kind = Catalog.caliber(index)
		cap = roundi(tuning.stat(Catalog.P.MAGAZINE))
		reserve = roundi(tuning.stat(Catalog.P.RESERVE))
	var view: RefCounted
	if _visual:
		view = View.new()
		view.setup(game, body, i, _frame)
	roster[i] = {"id": id, "post": i, "person": 0, "body": body, "view": view,
		"pos": place, "facing": facing, "gun": (0 if i == 0 else 3) if i < 2 else -1,
		"weapon": weapon, "kind": kind, "capacity": cap, "reserve_cap": reserve,
		"magazine": cap if initial else 0, "reserve": reserve if initial else 0,
		"hp": game.balance.player_hp, "job": Job.POST, "at": false, "goal": i, "age": 0.,
		"duty": &"", "version": 0, "rise": 0., "stride": 0., "step": i, "speed": 0.,
		"aim": Vector3.INF, "target": 0, "shot": false, "reload": 0., "repairing": false,
		"braced": false, "covered": false, "sample": 0., "unarmed": 0., "issued": 0}
	active += 1


func _member(id: int) -> Dictionary:
	var i := id & 31
	if i >= N or id == 0 or brain.identity(i) != id:
		return {}
	return roster[i]


func spend_round(id: int) -> bool:
	var m := _member(id)
	if m.is_empty() or m.duty != &"fire" or m.magazine <= 0:
		return false
	m.magazine -= 1
	shots += 1
	return true


func finish_reload(id: int) -> bool:
	var m := _member(id)
	if m.is_empty() or m.duty != &"fire":
		return false
	var rounds := mini(m.capacity - m.magazine, m.reserve)
	if rounds <= 0:
		return false
	m.reserve -= rounds
	m.magazine += rounds
	return true


func _body_hit(amount: float, penetration: float, id: int) -> void:
	hit(id, amount, penetration)


func hit(id: int, amount: float, penetration := 0.) -> void:
	var m := _member(id)
	if m.is_empty() or amount <= 0. or game.paused or game.lost:
		return
	m.hp = maxf(0., m.hp - AsterDamage.after_armor(amount, game.balance.player_armor, penetration))
	if m.hp > 0. or not brain.retire(id):
		return
	var body: Routes.Soldier = m.body
	combat.release(id)
	body.alive = false
	body.remove_from_group(&"wall_occupants")
	body.collision_layer = 0
	body.collision_mask = 0
	roster[m.post] = {}
	_input[m.post*INPUT] = 0
	losses += 1
	active -= 1
	m.age = 0.
	if m.view:
		_dead.append(m)
	else:
		body.queue_free()


func blast(point: Vector3, amount: float, radius: float, penetration: float) -> void:
	for m in roster:
		if m.is_empty():
			continue
		var distance := point.distance_to(m.body.global_position + Vector3.UP*.8)
		if distance < radius:
			hit(m.id, amount * lerpf(1.,.42,distance/radius), penetration)


func _retire_views(delta: float) -> void:
	for i in range(_dead.size()-1,-1,-1):
		var m := _dead[i]
		m.age += delta
		if m.age > 5.:
			m.body.queue_free()
			_dead.remove_at(i)
		else:
			m.view.tick(delta, &"dead", m.pos + m.facing, 0., m.age)


func _beds_in_use() -> int:
	if not is_instance_valid(game.field_hospital) or not game.field_hospital.is_inside_tree() or not game.field_hospital.visible:
		return -1
	var mask := 0
	if game.player.alive:
		var feet: Vector3 = game.player.global_position
		for i in beds.size():
			var d := feet - beds[i]
			if absf(d.x) < 1.08 and absf(d.z) < .57 and absf(d.y) < 1.1:
				mask |= 1 << i
	return mask


func _depot_open() -> bool:
	return is_instance_valid(game.supply) and game.supply.is_inside_tree() and game.supply.visible


func _observe(delta: float, storm: bool) -> void:
	var store: AsterSupply = game.warehouse
	if _stock_revision != store.stock_revision:
		_stock_revision = store.stock_revision
		for k in range(AsterSupply.Ammo.RIFLE,AsterSupply.Ammo.size()):
			_available[k] = int(store.stock(k) > 0)
	for i in N:
		var m := roster[i]
		if m.is_empty():
			continue
		var offset := i*INPUT
		var body: Routes.Soldier = m.body
		_positions[i] = body.global_position
		if storm:
			m.sample -= delta
			if not _storm or m.sample <= 0.:
				m.covered = Weather.roof_at(body, 1.58)
				m.sample = Suit.SHELTER_PROBE * ((i+1.)/N if not _storm else 1.)
			if not m.covered:
				hit(m.id, Suit.STORM_DPS*delta, INF)
				if not body.alive:
					continue
		_input[offset] = m.id
		_input[offset+1] = roundi(m.hp*10000./game.balance.player_hp)
		if m.kind >= 0:
			var total: int = m.reserve + m.magazine
			_input[offset+2] = roundi(total*10000./(m.capacity + m.reserve_cap))
			_input[offset+3] = _available[m.kind]
			if not total:
				m.unarmed += delta
				unarmed_seconds += delta
		else:
			_input[offset+2] = -1
		_input[offset+4] = (combat.gun_status(m.gun) if m.gun >= 0 else 0) | (8 if storm and m.covered else 0)
		if i >= AsterGarrison.OUTWORK and m.goal < 0 \
				and (not game.outer_gate.blocking or body.global_position.z < game.outer_gate.global_position.z) \
				and (not game.gate.blocking or body.global_position.z < game.gate.global_position.z):
			_input[offset+4] |= AsterGarrison.PASSAGE_OPEN
		if m.gun >= 0 and combat.at_grips(m):
			_input[offset+4] |= AT_GRIPS
	_storm = storm


# Claim the current arrival exactly once. No await or signal dispatch between
# validating the actual recipient, debiting stock and crediting the pack.
func issue(id: int, version: int) -> int:
	var m := _member(id)
	if m.is_empty() or m.kind < 0 or not _depot_open() or game.daylight.storm_active():
		return 0
	if not AsterRedCanyonDepot.ISSUE_ZONE.has_point(game.to_local(m.body.global_position)):
		return 0
	var room: int = m.reserve_cap - m.reserve
	if room <= 0 or m.body.global_position.distance_squared_to(points[Routes.ISSUE]) > .3*.3 or not brain.issue(id, version):
		return 0
	var given: int = game.warehouse.take(m.kind, room, true)
	m.reserve += given
	m.issued += given
	return given


func _footstep(m: Dictionary, distance: float) -> void:
	m.stride += distance
	var running: bool = m.speed > 3.
	var length := 1.18 if running else .72
	if m.stride < length:
		return
	m.stride -= length
	if not m.body.is_on_floor() or game.player.eye.global_position.distance_squared_to(m.pos) > 22.*22.:
		return
	var voice: AudioStreamPlayer3D
	for v in _voices:
		if not v.playing:
			voice = v
			break
	if not voice:
		if _voices.size() >= 5:
			return
		voice = AudioStreamPlayer3D.new()
		voice.bus = &"PlayerMovement"
		voice.max_distance = 22.
		voice.unit_size = 3.
		voice.attenuation_filter_db = 0.
		_voices.append(voice)
		add_child(voice)
	var surface := AsterPlayerMovementAudio.support_surface(m.body)
	var pool: Array = AsterMovementBank.PLAYER[surface][&"run" if running else &"walk"]
	m.step = (m.step+1) % pool.size()
	voice.stream = pool[m.step]
	voice.global_position = m.pos
	game.acoustics.bind_voice(voice, m.body, -12.)
	voice.play()


func _apply(m: Dictionary, dt: float, next: Vector3, row: PackedInt32Array, offset: int) -> void:
	var body: Routes.Soldier = m.body
	if m.at and m.job == Job.REST and row[offset+2] != Job.REST:
		m.rise = .85
	m.person = row[offset+1]
	m.job = row[offset+2]
	m.goal = row[offset+3]
	m.at = row[offset+4] != 0
	m.version = row[offset+5]
	m.age = row[offset+6]*.001
	m.duty = &""
	m.braced = m.at and m.job == Job.POST and m.post in Rest.STATIONS
	var speed := 0.
	if not m.at:
		speed = 1.24 if m.job == Job.HAUL else game.balance.player_speed*.84
		if m.job == Job.ASSIST:
			speed = 2.4
	if m.rise > 0.:
		m.rise -= dt
		speed = 0.
	var before := body.global_position
	routes.move(body, next, speed, dt)
	m.pos = body.global_position
	var travel := AsterArt.horizontal(m.pos-before).length()
	m.speed = travel/dt if travel < 1. else 0.
	if travel > .0001 and travel < 1.:
		_footstep(m, travel)
	if not m.at:
		return
	match m.job:
		Job.POST:
			if m.weapon != &"" and (m.post < AsterGarrison.OUTWORK or body.is_on_floor()):
				m.duty = &"fire"
		Job.REPAIR:
			m.duty = &"repair"
		Job.REFILL:
			if m.age >= .5:
				issue(m.id, m.version)
		Job.REST:
			if row[offset+7] and (_beds_in_use() & (1 << (m.goal-BED))) == 0:
				var factor: float = 1. + (game.balance.garrison_medic_bonus if row[offset+7] == 2 else 0.)
				m.hp = minf(game.balance.player_hp, m.hp + game.balance.hospital_heal_rate*factor*dt)


func _pose(m: Dictionary, dt: float) -> void:
	var body: Routes.Soldier = m.body
	var focus: Vector3 = looks[m.goal] if m.goal >= 0 else m.pos + m.facing
	var activity := &"watch"
	var time: float = m.age
	if not m.at:
		focus = m.pos + body.velocity
		activity = &"carry" if m.job == Job.HAUL else &"walk"
	else:
		match m.job:
			Job.POST:
				if m.aim.is_finite() and m.duty == &"fire":
					focus = m.aim
				if m.gun >= 0:
					activity = &"gun" if combat.at_grips(m) else &"watch"
				elif m.reload > 0.:
					activity = &"reload"
					time = m.reload
				elif m.weapon != &"":
					activity = &"fire" if m.aim.is_finite() else &"watch"
				else:
					activity = &"work"
			Job.HAUL: activity = &"work"
			Job.REPAIR:
				activity = &"repair"
				if m.aim.is_finite():
					focus = m.aim
			Job.REFILL: activity = &"supply"
			Job.ASSIST:
				activity = &"heal"
			Job.REST: activity = &"bed"
			Job.SHELTER, Job.QUEUE: activity = &"shelter"
	var dir := AsterArt.horizontal(focus - m.pos) if m.rise <= 0. else Vector3.ZERO
	if activity != &"gun" and dir.length_squared() > .001:
		# Compare after storing the new yaw at the body's own precision.
		# The emplacement also drives the operator's basis directly.
		var angles := body.rotation
		var previous := angles.y
		angles.y = rotate_toward(previous, atan2(-dir.x,-dir.z), 7.*dt)
		if m.gun >= 0 or angles.y != previous:
			body.rotation = angles
	if activity == &"bed":
		focus = beds[m.goal-BED]
	if m.view:
		if m.post in [12,13,14]:
			m.view.desk_paused = game.tuning_open or game.recon.active
		m.view.tick(dt, activity, focus, m.speed, time)


func tick(delta: float) -> void:
	if not _running or game.paused or game.lost:
		return
	var start := Time.get_ticks_usec() if _profile else 0
	clock += delta
	_retire_views(delta)
	if losses > arrivals or transport.phase != Transport.State.DOCKED:
		var arrived := transport.advance(brain, delta)
		if arrived:
			var lane := 0
			for i in N:
				if arrived & (1 << i):
					_spawn(i, Routes.threshold(Transport.PAD,lane), false)
					lane += 1
					arrivals += 1
	_observe(delta, game.daylight.storm_active())
	var prepared := Time.get_ticks_usec() if _profile else 0
	var steps := brain.step(delta, _positions, _input, _storm, _beds_in_use(), _depot_open())
	var orders := brain.orders()
	var planned := Time.get_ticks_usec() if _profile else 0
	if steps.size() != N:
		push_error("Garrison snapshot rejected")
		_running = false
		return
	for i in N:
		if orders[i*OUTPUT] and orders[i*OUTPUT] == _input[i*INPUT]:
			_apply(roster[i], delta, steps[i], orders, i*OUTPUT)
	var moved := Time.get_ticks_usec() if _profile else 0
	combat.tick(delta, roster)
	var fired := Time.get_ticks_usec() if _profile else 0
	if _visual:
		_frame.read(get_viewport())
		_frame.shared = true
	for m in roster:
		if not m.is_empty():
			_pose(m, delta)
	_frame.shared = false
	if _profile:
		var end := Time.get_ticks_usec()
		cpu[0] += 1
		cpu[1] += prepared-start
		cpu[2] += planned-prepared
		cpu[3] += moved-planned
		cpu[4] += fired-moved
		cpu[5] += end-fired
		cpu[6] = maxi(cpu[6],end-start)


func stop() -> void:
	for voice in _voices:
		voice.stop()
	if _running:
		combat.stop()
	_running = false


func _exit_tree() -> void:
	stop()
	roster.clear()
	_dead.clear()
