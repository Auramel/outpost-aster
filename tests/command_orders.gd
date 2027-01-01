extends SceneTree
# --fixed-fps 60 --script tests/command_orders.gd -- --automated --native-swarm
# --garrison --settings-file PATH
const Game := preload("res://scenes/outpost.tscn")
const Close := preload("res://tests/match_teardown.gd")
const Page := AsterTuningPanel.Page
const Ammo := AsterSupply.Ammo
var game: Node
var staff: Node
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)


func _step(count: int) -> void:
	for i in count:
		await physics_frame


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--settings-file" not in args or "--automated" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	RenderingServer.render_loop_enabled = false
	seed(71)
	game = Game.instantiate()
	game.balance = game.balance.duplicate()
	root.add_child(game)
	current_scene = game
	staff = game.garrison
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF,71)
	game.daylight._storm_wait = 1000.
	game.player.input_enabled = false
	await _step(90)
	_check(staff.command.decisions==0 and game.combat_points==0,"no free purchases")
	var candidates := PackedInt32Array([14,100,0,100,AsterGarrison.COMMAND_AIR,100,
			14,100,0,100,AsterGarrison.COMMAND_GROUND,100])
	_check(staff.brain.command_order(candidates,100,100,0)==1,"ground pressure")
	_check(staff.brain.command_order(candidates,100,0,100)==0,"air pressure")
	_check(staff.brain.command_order(candidates,99,10,10)==-1,"unaffordable")
	_check(staff.brain.command_order(PackedInt32Array([12]),200,0,0)==-1,"reject truncated bids")
	candidates.append_array(PackedInt32Array([13,120,0,80,0,100,12,100,0,70,0,100]))
	_check(staff.brain.command_batch(candidates,320,100,0,3)==PackedInt32Array([1,2,3]),"priority and distinct desks")
	_check(staff.brain.command_batch(candidates,200,100,0,3)==PackedInt32Array([1,3]),"full cost shared across desks")
	_check(staff.brain.command_batch(candidates,320,100,0,2)==PackedInt32Array([1,2]),"two desks only")
	candidates.resize(12)
	game.combat_points = game.balance.command_reserve
	await _step(250)
	_check(staff.command.decisions==0 and game.combat_points==game.balance.command_reserve,"player reserve")
	for i in 12:
		game._award_kill(Vector3(0,0,50),AsterBug.Kind.GROUND,game.player)
	var earned: int = game.combat_points
	_check(earned>500,"real reward income")
	await _step(167)
	_check(staff.command.decisions==1 and game.economy_tuning.remaining(0)>0.,"quiet start funds economy")
	_check(staff.command.spent==65 and earned-game.combat_points==65,"ordinary price")
	await _terminals()
	await _supply()
	await _base()
	await _surplus()
	# The responsible seat must still be occupied when the decision is made.
	staff.hit(staff.roster[14].id,10000.,1000.)
	_check(staff.brain.command_order(candidates,500,40,0)==-1,"unmanned desk")
	for i in [12,13]:
		staff.hit(staff.roster[i].id,10000.,1000.)
	var paid: int = staff.command.spent
	game.combat_points = 30000
	await _step(300)
	_check(paid==staff.command.spent,"no automatic purchases without officers")
	failures += await Close.finish(self,game)
	print("COMMAND checks=",checks," failures=",failures)
	quit(int(failures>0))


func _terminals() -> void:
	var before: int = game.combat_points
	for page in [Page.BASE,Page.COMMANDER,Page.ARMORY]:
		var station: Node3D = game.terminals[page]
		game.player.global_position = Vector3(station.global_position.x,16.19,7.36)
		await _step(3)
		game.set_tuning(true,page)
		_check(game.tuning_open and game.terminal_page==page,"open "+station.name)
		await _step(255)
		_check(game.tuning_open and game.combat_points==before and staff.command.decisions==1,"player priority "+station.name)
		if DisplayServer.get_name() != "headless":
			for post in [12,13,14]:
				_check(staff.roster[post].view._typing==0.,"officer waits at console "+str(post))
		if page==Page.ARMORY:
			var tuning: AsterTurretTuning = game.turret_tunings[0]
			game.hud._tuning.select_armory(0)
			_check(game.purchase_tuning(tuning,0),"manual turret upgrade")
			before = game.combat_points
		game.set_tuning(false)
	_check(game.economy_tuning.upgrade_level(0)==1,"paid work completes during session")
	await _step(180)
	if DisplayServer.get_name() != "headless":
		for post in [12,13,14]:
			_check(staff.roster[post].view._typing==1.,"officer back at console "+str(post))
	_check(game.combat_points==before and staff.command.decisions==1,"no deferred burst")
	await _step(75)
	_check(game.combat_points<before and staff.command.decisions==2,"autonomy resumes")


func _supply() -> void:
	var store: AsterSupply = game.warehouse
	var start: int = staff.command.decisions
	game.combat_points += 10000
	store.take(Ammo.RIFLE,store.stock(Ammo.RIFLE),true)
	await _step(241)
	var amount := store.reserved(Ammo.RIFLE)
	_check(amount>0 and store.shipments().size()==1,"shortage order")
	await _step(241)
	_check(store.reserved(Ammo.RIFLE)==amount and store.shipments().size()==1,"no duplicate shipment")
	_check(staff.command.decisions==start+6,"two officers in each of three cycles")
	await _step(380)
	_check(store.stock(Ammo.RIFLE)==amount,"order actually delivered")


func _base() -> void:
	var gate: AsterStructure = game.gate
	gate.hp = .1*gate.max_hp
	var b: AsterBalance = game.balance
	var first: int = staff.command.decisions
	var start: int = game.combat_points
	var paid: int = staff.command.spent
	await _step(241)
	_check(game.fortification_tuning.visual_rank(2)>0. or game.fortification_tuning.visual_rank(3)>0.,"damaged gates first")
	await _step(1500)
	var total := _ranks()
	print("BUDGET purchases=",staff.command.decisions," turret ranks=",total," spent=",staff.command.spent," balance=",game.combat_points)
	_check(total>4 and staff.command.decisions>first+10,"installed ranks")
	_check(game.combat_points>=b.command_reserve and staff.command.spent<=.6*(10000+1500),"spending ceiling")
	_check(start-game.combat_points==staff.command.spent-paid,"shared balance exact")
	_check(game.engineering.population()>b.engineer_initial_count and game.ammo_fleet.population()>b.drone_initial_count,"both fleets staffed")
	_check(game.player.repair_tuning.upgrade_level(0)==0 and not game.fleet_tuning.upgrade_level(0)
		and not game.warehouse.upgrade_level(AsterSupply.Path.AUTOMATION),"personal kit and recurring programs left to player")


func _surplus() -> void:
	var b: AsterBalance = game.balance
	var first: int = staff.command.decisions
	var paid: int = staff.command.spent
	var share := b.command_income_percent
	b.command_income_percent = 0
	game.combat_points = 30000
	await _step(250)
	_check(staff.command.decisions==first and game.combat_points==30000,"zero authority even on a large balance")
	b.command_income_percent = share
	# All income was previously accounted for. The unspent player balance
	# must be enough for the officers to resume without a new kill.
	staff.command._previous = game.combat_points
	staff.command._allowance = 0
	var reserve := b.command_reserve
	b.command_reserve = game.combat_points
	await _step(250)
	_check(staff.command.decisions==first and game.combat_points==30000,"manual reserve overrides surplus")
	b.command_reserve = reserve
	game.set_tuning(true,Page.ARMORY)
	await _step(250)
	_check(game.tuning_open and staff.command.decisions==first,"surplus waits for the player")
	game.set_tuning(false)
	await _step(180)
	_check(staff.command.decisions==first,"full grace period even on a large balance")
	var initial := _ranks()
	await _step(600)
	_check(staff.command.decisions>=first+15 and _ranks()>=initial+3,"parallel upgrades on accumulated points")
	_check(game.engineering.orders.size()<=1 and game.ammo_fleet.orders.size()<=1,"one production order per fleet")
	await _step(3000)
	print("SURPLUS purchases=",staff.command.decisions-first," turret ranks=",_ranks()-initial,
		" spent=",staff.command.spent-paid," balance=",game.combat_points)
	_check(_ranks()>=initial+15 and game.combat_points<16000,"turrets progress at normal game speed")
	_check(game.combat_points>=b.command_surplus_reserve and staff.command._allowance==0,"large-purchase reserve")
	_check(30000-game.combat_points==staff.command.spent-paid,"batch accounting includes rebates")
	game.combat_points = b.command_surplus_reserve
	await _step(250)
	_check(game.combat_points==b.command_surplus_reserve,"stop at the surplus floor")


func _ranks() -> int:
	var total := 0
	for tuning: AsterTurretTuning in game.turret_tunings:
		for path in tuning.path_count():
			total += tuning.upgrade_level(path)
	return total
