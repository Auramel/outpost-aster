extends SceneTree
# Unshortened horde schedule, original supplies and storm timers. Uses
# --fixed-fps 60 only for the headless economy run, never for frame timings.
# --automated --native-swarm --garrison --settings-file PATH --out PATH

const Close := preload("res://tests/match_teardown.gd")
const Flow := AsterSupply.Flow
var failures := 0
var game: Node
var staff: Node
var history: FileAccess
var first_empty := {}


func _initialize() -> void:
	_run.call_deferred()


func _row() -> void:
	var warehouse: AsterSupply = game.warehouse
	var held := PackedInt32Array()
	held.resize(AsterSupply.Ammo.size())
	var vacant := []
	for i in staff.roster.size():
		var m: Dictionary = staff.roster[i]
		if m.is_empty():
			vacant.append(i)
		elif m.kind >= 0:
			held[m.kind] += m.magazine + m.reserve
	for gun in game.player.emplacements:
		held[gun.AMMO] += gun.rounds+gun.reserve+gun._pending
	var stock := []
	for i in held.size():
		var actual := warehouse.stock(i)
		stock.append(actual)
		if actual == 0 and not first_empty.has(i):
			first_empty[i] = staff.clock
		if actual < 0 or actual != warehouse.accounted(i):
			printerr("FAIL stock ",i, " t=",staff.clock)
			failures += 1
	var event = game.assault.horde
	var record := {"t":staff.clock, "wave":event.number, "active":event.active,
		"enemies":game.assault.native_match.pending, "crew":staff.active, "dead":staff.losses, "recruits":staff.arrivals,"empty_person_s":staff.unarmed_seconds,
		"vacant":vacant, "stores":stock, "carried":Array(held), "fired":Array(staff.combat.shots),
		"opening":Array(warehouse.flows[Flow.OPENING]), "ordered":Array(warehouse.flows[Flow.ARRIVED]),
		"returned":Array(warehouse.flows[Flow.RETURNED]), "player":Array(warehouse.flows[Flow.PLAYER]),
		"issued":Array(warehouse.flows[Flow.CREW]), "installations":Array(warehouse.flows[Flow.MOUNTS]),
		"points":game.combat_points, "command_spent":staff.command.spent, "purchases":staff.command.decisions,
		"defense":game.turret_tunings.map(func(gun): return Array(gun._levels)),
		"engineers":game.engineering.population(), "drones":game.ammo_fleet.population(),
		"nodes":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"objects":Performance.get_monitor(Performance.OBJECT_COUNT),"orphans":Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)}
	history.store_line(JSON.stringify(record))
	history.flush()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--settings-file" not in args or "--out" not in args or "--automated" not in args or "--native-swarm" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	var path := args[args.find("--out")+1]
	history = FileAccess.open(path,FileAccess.WRITE)
	if not history:
		quit(2)
		return
	var key := 71
	seed(key)
	AsterSettings.horde_size = 100 if "--small" in args else 1500
	print("GARRISON WAVE SIZE ",AsterSettings.horde_size)
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	staff = game.garrison
	var assault: AsterAssault = game.assault
	assault._rng.seed = key
	assault._flyer_rng.seed = key+1
	assault._special_rng.seed = key+2
	assault.native_match._phase.seed = key
	game.daylight._weather_rng.seed = key+3
	var sequence := 0
	for gun in game.turrets + game.dreadnoughts:
		sequence += 1
		gun.fault.rng.seed = key+100+sequence
	for bot in game.engineering.robots + game.ammo_fleet.drones:
		sequence += 1
		bot.sand._rng.seed = key+200+sequence
	var wave = assault.horde
	wave._rng.seed = key
	wave.schedule(wave._interval(),key)
	# Exercise the real supply economy without free upgrades or a scripted
	# top-up. A second mode forces only the intervals between contacts for QA.
	var rapid := "--adjacent" in args
	if rapid:
		wave.schedule(185.,key)
	if not staff or staff.active!=AsterBalance.GARRISON_MAX:
		quit(2)
		return
	var completed := 0
	var last := false
	var next := 0.
	while not game.lost and completed<3 and staff.clock < 4400. and not failures:
		await physics_frame
		if staff.clock>=next or wave.active!=last:
			_row()
			next=staff.clock+10.
		if last and not wave.active and wave.finished:
			completed += 1
			print("GARRISON WAVE ",completed," at=",staff.clock," shots=",staff.combat.shots," stock=",game.warehouse._stock)
			if rapid:
				wave.schedule(assault.elapsed+195.,key+completed)
		last = wave.active
	_row()
	history.close()
	print("GARRISON SUPPLY waves=",completed," first_empty=",first_empty," lost=",game.lost,
		" reason=",game.loss_reason," losses=",staff.losses," recruits=",staff.arrivals," shots=",staff.combat.shots)
	if not game.lost and completed<3:
		failures += 1
	failures += await Close.finish(self,game)
	print("GARRISON WAVES failures=", failures)
	quit(int(failures>0))
