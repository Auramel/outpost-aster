extends SceneTree
# Native lease, transaction and flight boundaries, independent of render FPS.

const N := AsterBalance.GARRISON_MAX
const STEP := 1./60.
const Roles := preload("res://scripts/garrison_director.gd")
const Routes := Roles.Routes
const Job := Roles.Job
const Supply := AsterSupply.Ammo
class Layout extends Node3D:
	var command_lift: AsterCommandLift

var brain := AsterGarrison.new()
var pos := PackedVector3Array()
var actors := PackedInt32Array()
var checks := 0
var failures := 0
var map: Dictionary
var storm := false
var unavailable := 0
var depot := true
var orders: PackedInt32Array


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _setup(n: int) -> void:
	brain = AsterGarrison.new()
	_check(brain.setup(map,n,{"ammo":.25,"wound":.35,"flight":1.,"landing":1.,"delay":120.}), "G01 valid graph")
	pos = map.points.slice(0,N)
	actors.resize(5*N)
	actors.fill(0)
	for i in N:
		actors[5*i] = brain.identity(i)
		actors[5*i+1] = 10000
		actors[5*i+2] = 10000 if Roles.ARMS.has(Roles.WEAPONS[i]) else -1
		actors[5*i+3] = 1
		_check((actors[5*i] != 0) == (i < n), "G01 post %d of %d" % [i,n])
	storm = false
	unavailable = 0
	depot = true
	_tick()


func _tick(n := 1) -> void:
	for j in n:
		var step := brain.step(STEP,pos,actors,storm,unavailable,depot)
		if step.size() != N:
			_check(false,"rejected valid snapshot")
			return
	orders = brain.orders()


func _row(i: int, field: int) -> int:
	return orders[8*i+field]


func _job(i: int) -> int:
	return _row(i,2)


func _retire(i: int) -> void:
	var id := brain.identity(i)
	_check(brain.retire(id) and not brain.retire(id),"G11 single death")
	actors[5*i] = 0


func _patients() -> void:
	_setup(N)
	unavailable = 30
	for i in [3,4,5]:
		actors[5*i+1] = 3000
	_tick()
	_check(_job(3) == Job.REST and _row(3,3) == 60 and _job(4) == Job.QUEUE and _job(5) == Job.QUEUE,"G08 one bed")
	_check(_row(3,7)==0,"G08 reservation is not treatment")
	pos[3] = map.points[60]
	_tick(68)
	_check(_row(3,7)==1 and _job(9)==Job.ASSIST and _job(18)!=Job.ASSIST,"G08 untreated bed, one medic")
	unavailable = 28
	_tick()
	pos[4] = map.points[61]
	_tick(68)
	_check(_job(9)==Job.ASSIST and _job(18)==Job.ASSIST and _row(9,3)!=_row(18,3),"G08 independent caregivers")
	for i in [9,18]:
		pos[i] = map.points[_row(i,3)]
	_tick(30)
	_check(_row(3,7)==2 and _row(4,7)==2,"G08 assisted after contact")
	_retire(9)
	_tick()
	_check(_row(3,7)+_row(4,7) == 3,"G08 no dead helper")
	actors[16] = 8500
	_tick()
	_check(_job(3)==Job.REST,"G08 continue after threshold")
	unavailable = -1
	_tick()
	_check(_job(3)!=Job.REST and _row(3,7)==0 and _job(18)!=Job.ASSIST,"G08 ward removed")
	_retire(5)
	_tick()
	_check(_row(5,0)==0,"G08 death releases reservation")


func _traverse() -> void:
	_setup(N)
	for i in 3:
		pos[i] += Vector3.RIGHT*.96
		actors[5*i+4] = 1 | Roles.AT_GRIPS
	_tick(30)
	_check(_row(0,4)==1 and _row(1,4)==1 and _row(2,4)==0, "G14 only operators may traverse off the waypoint")
	actors[4] = 1
	actors[9] = 2 | Roles.AT_GRIPS
	_tick()
	_check(_row(0,4)==0 and _job(1)==Job.STAND_BY, "G14 losing contact or a player claim ends traverse")
	actors[4] = 1 | Roles.AT_GRIPS
	actors[9] = 3 | Roles.AT_GRIPS
	_tick()
	_check(_row(0,4)==0 and _job(1)==Job.REPAIR, "G14 no remote boarding or repair")


func _full_shelter() -> void:
	_setup(N)
	storm = true
	_tick()
	var places := {}
	for i in N:
		var g := _row(i,3)
		_check(_job(i)==Job.SHELTER and g>=Routes.COVER and g<Routes.COVER+N and not places.has(g),
			"G09 whole roster has distinct shelter %d" % i)
		places[g] = true
	storm = false
	unavailable = (1 << map.bed_count)-1
	for i in N:
		actors[5*i+1] = 3000
	_tick()
	for i in N:
		_check(_job(i)==Job.QUEUE and _row(i,3)==Routes.WAIT+i, "G08 full ward queue %d" % i)


func _weather() -> void:
	_setup(N)
	storm = true
	actors[1] = 1200
	actors[4] = 3 | 8
	actors[9] = 3
	actors[54] = 8
	_tick()
	_check(_job(0)==Job.REPAIR and _row(0,3)==Routes.FIX and _job(1)==Job.REPAIR and _row(1,3)==Routes.FIX+1, "G06 own gun first even under cover")
	var places := {}
	for i in range(2,N):
		var g := _row(i,3)
		_check(_job(i)==Job.SHELTER and (g==-1 if i==10 else g>=Routes.COVER and g<Routes.COVER+N and not places.has(g)), "G09 exclusive cover %d" % i)
		places[g] = true
	actors[4] = 0
	_tick()
	_check(_job(0)==Job.REST and _job(1)==Job.REPAIR,"G06 removed gun")
	storm = false
	actors[9] = 2
	_tick()
	_check(_job(1)==Job.STAND_BY and _job(10)==Job.POST, "G14 hand over mount")
	actors[9] = 1
	_tick()
	_check(_job(1)==Job.POST, "G14 resume")


func _flight() -> void:
	_setup(N)
	var old := brain.identity(3)
	_retire(3)
	_check(brain.transport(80.,true).x==0,"G11 wait")
	_retire(9)
	_retire(13)
	_check(brain.transport(40.,false).x==0,"G11 storm postpones")
	var f := brain.transport(.5,true)
	_check(f.x==1 and is_equal_approx(f.y,.5),"G11 earliest vacancy")
	_check(brain.disembark(int(f.z))==0,"G11 no premature arrival")
	brain.transport(.1,false)
	_check(brain.transport(2.,true).x==0,"G11 return interrupted flight")
	var second := brain.transport(.4,true)
	_retire(4)
	_check(brain.transport(.7,true).x==2 and brain.disembark(int(f.z))==0,"G11 stale ticket")
	var first := brain.disembark(int(second.z),2)
	_check(first==((1<<3)|(1<<9)) and brain.manifest_pending() and brain.ramp_busy(),"G11 partial manifest")
	_check(brain.disembark(int(second.z),2)==0 and brain.transport(1.1,true).x==2,"G11 occupied ramp")
	for i in [3,9]:
		actors[5*i] = brain.identity(i)
		pos[i] = map.points[Routes.LAND + int(i==9)]
	_tick()
	var group := first | brain.disembark(int(second.z))
	_check(group==((1<<3)|(1<<9)|(1<<13)) and not brain.identity(4),"G11 frozen manifest")
	_check(brain.disembark(int(second.z))==0 and brain.identity(3)!=old and not brain.retire(old),"G11 generation safety")
	_check(not brain.issue(old,1),"G04b reject late grant")
	_check(brain.step(STEP,pos,actors,false,0,true).is_empty(),"G12 reject stale batch")
	_check(not brain.manifest_pending() and brain.ramp_busy() and brain.transport(1.1,true).x==2,"G11 wait for last passenger")
	actors[5*13] = brain.identity(13)
	pos[13] = map.points[Routes.LAND]
	_tick()
	_check(not brain.ramp_busy(),"G11 apron clears")
	brain.transport(1.1,true)
	brain.transport(1.1,true)
	_check(brain.transport(100.,true).x==0,"G11 delay for later casualty")
	var third := brain.transport(21.,true)
	_check(brain.disembark(int(third.z))==(1<<4),"G11 next trip")


func _full_flight() -> void:
	_setup(N)
	var previous := actors.duplicate()
	for i in N:
		_retire(i)
	var flight := brain.transport(121.,true)
	var ticket := int(flight.z)
	_check(flight.x==Roles.Transport.State.UNLOADING and brain.manifest_pending(),"G11 full manifest")
	for first: int in range(0,N,Routes.LANES_PER_GROUP):
		var size := mini(Routes.LANES_PER_GROUP,N-first)
		var expected := ((1 << size)-1) << first
		# Both default and excessive requests must respect the physical doorway.
		var group := brain.disembark(ticket,N) if first==0 else brain.disembark(ticket)
		_check(group==expected and brain.ramp_busy(),"G11 bounded group at %d" % first)
		_check(brain.manifest_pending()==(first+size<N) and brain.disembark(ticket)==0,"G11 single group on ramp")
		for lane in size:
			var i := first+lane
			actors[5*i] = brain.identity(i)
			_check(actors[5*i]!=0 and actors[5*i]!=previous[5*i],"G11 new identity %d" % i)
			pos[i] = Routes.threshold(Roles.Transport.PAD,lane)
		_tick()
		for lane in size:
			var i := first+lane
			_check(_job(i)==Job.WALK_OUT and _row(i,3)==Routes.LAND+lane,"G11 assigned lane %d" % i)
			pos[i] = map.points[Routes.LAND+lane]
		_tick()
		_check(not brain.ramp_busy(),"G11 group clear at %d" % first)
	_check(brain.disembark(ticket)==0 and not brain.manifest_pending(),"G11 all seats filled once")
	_check(brain.transport(1.1,true).x==Roles.Transport.State.OUTBOUND,"G11 depart after final group")


func _stock() -> void:
	for turn in [0,1,2]:
		_setup(N)
		var store := AsterSupply.new(AsterBalance.new())
		store.take(Supply.RIFLE,store.stock(Supply.RIFLE)-10)
		var sniper := store.stock(Supply.SNIPER)
		actors[17] = 0
		actors[27] = 0
		_tick()
		_check(_job(3)==Job.REFILL or _job(5)==Job.REFILL, "G04 issue schedule")
		var first := 3 if _job(3)==Job.REFILL else 5
		var second := 8-first
		_check(_job(second)!=Job.REFILL and not brain.issue(brain.identity(first),_row(first,5)),"G04 one window, no remote claim")
		var player := store.take(Supply.RIFLE,4) if turn==0 else 0
		var crew := 0
		for i in [first,second]:
			pos[i] = map.points[Routes.ISSUE]
			_tick(35)
			var revision := _row(i,5)
			var id := brain.identity(i)
			_check(brain.issue(id,revision),"G04a in-person issue")
			crew += store.take(Supply.RIFLE,5,true)
			_check(not brain.issue(id,revision),"G04a no replay")
			if turn == 1 and i == first:
				player = store.take(Supply.RIFLE,4)
			actors[5*i+2] = 10000
			_tick()
		if turn == 2:
			player = store.take(Supply.RIFLE,4)
		_check(player+crew==10 and player==(4 if turn<2 else 0) and store.stock(Supply.RIFLE)==0 and store.stock(Supply.SNIPER)==sniper,"G04a serial order")
		_check(store.accounted(Supply.RIFLE)==0 and store.flows[AsterSupply.Flow.CREW][Supply.RIFLE]==crew, "G04a ledger")
		print("G04a player=",player," crew=",crew," left=",store.stock(Supply.RIFLE))
		_check(store.order(Supply.RIFLE,10,10000)>0,"G04c shipment")
		store.advance_orders(100.)
		store.advance_orders(100.)
		_check(store.stock(Supply.RIFLE)==10 and store.accounted(Supply.RIFLE)==10, "G04c delivered once")
	_setup(15)
	actors[17] = 0
	actors[22] = 0
	_tick()
	var sent := 3 if _job(3)==Job.REFILL else 4
	var waiting := 7-sent
	pos[sent] = map.points[Routes.ISSUE]
	_tick(35)
	_check(brain.issue(brain.identity(sent),_row(sent,5)), "G04 flank pickup")
	actors[5*sent+2] = 10000
	_tick(10)
	_check(_job(waiting)==Job.POST, "G04 flank covered on return")
	pos[sent] = map.points[sent]
	_tick(2)
	_check(_job(waiting)==Job.REFILL, "G04 second after return")
	var old := brain.identity(waiting)
	var revision := _row(waiting,5)
	_retire(waiting)
	_check(not brain.issue(old,revision), "G04b cancel on death in transit")
	_setup(N)
	actors[17] = 0
	actors[18] = 0
	_tick()
	_check(_job(3)==Job.POST,"G04c empty stock")
	actors[18] = 1
	depot = false
	_tick()
	_check(_job(3)==Job.POST,"G04b closed")
	depot = true
	_tick()
	var before := _row(3,5)
	_check(_job(3)==Job.REFILL,"G04c wake on delivery")
	storm = true
	_tick()
	_check(not brain.issue(brain.identity(3),before) and _job(3)!=Job.REFILL,"G04b interrupted")


func _run() -> void:
	var scene := Layout.new()
	map = Routes.new().setup(scene)
	_setup(15)
	_setup(N)
	_stock()
	_traverse()
	_weather()
	_full_shelter()
	_patients()
	_flight()
	_full_flight()
	scene.free()
	print("GARRISON ORDERS checks=",checks," failures=",failures)
	quit(int(failures>0))
