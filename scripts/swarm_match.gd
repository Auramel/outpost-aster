extends "res://scripts/swarm_runtime.gd"

# Match admission is controlled by Assault and Horde. The same simulation,
# contacts, damage, events and view as the isolated battle run every frame.
const K := AsterBug.Kind
const Air := preload("res://scripts/horde_air.gd")
signal loss(id: int, point: Vector3, source: Node3D, area: bool)
var departures := 0
var casualties := 0
var _phase := RandomNumberGenerator.new()

func _ready() -> void:
	process_physics_priority = 80
	process_priority = 80
	full_native = true
	native = true
	mixed = true
	ground.live_match = true
	maintained = false
	_phase.randomize()

func start_match(scene: Node) -> void:
	game = scene
	assault = game.assault
	space = game.get_world_3d()
	# Register the 13 profiles before any release, then return the slots
	# to the free list. No calls to spawn_enemy, rewards or live contacts.
	count = ground.TYPES
	var starts := PackedVector3Array()
	var rates := PackedFloat32Array()
	for k in count:
		ground.kinds.append(k)
		ground.capacities.append(1)
		starts.append(Vector3(0,0,100))
		goals.append(Vector3(0,0,90))
		offsets.append(Vector2.ZERO)
		phases.append(0.)
		rates.append(1.)
	if not install_native(starts, rates) or pending != 0:
		_fail("match setup")
		return
	assault.native_match = self
	active = true
	view.hide()

func _insert_member(k: int, point: Vector3, goal: Vector3, offset: Vector2, rate: float) -> int:
	var traits := Vector3(_phase.randf(), _phase.randf_range(0., 37.), rate)
	if not pool.reinforce(PackedVector3Array([point]), PackedVector3Array([goal]),
			PackedVector3Array([traits]), PackedVector2Array([offset]),
			AsterRedCanyon.CAVE_THROAT_DEPTH, PackedInt32Array([k])):
		return 0
	return pool.admissions()[0]

func _commit_batch(size: int) -> void:
	departures += size
	pending += size
	dirty = true
	view.show()

func send_ground(k: int, path: PackedVector3Array, confined: int, offset: Vector2, rate: float, event := false) -> bool:
	if path.size() < 2 or k in ground.air.FLYING:
		return false
	var id := _insert_member(k, path[0], path[1], offset, rate)
	if not id:
		return false
	if not pool.role_entry(id, path.slice(1), confined):
		_fail("entry path")
		return false
	_commit_batch(1)
	if k in ground.GUARDS:
		assault.guard_count += 1
	if event:
		assault.horde.register_native(id, k, 0)
	return true

func admit(k: int, path: PackedVector3Array, confined: int) -> bool:
	if not pool.role_handles(k).is_empty() or path.size() < 2 or not pool.clear_exit(path[0]):
		return false
	return send_ground(k, path, confined, Vector2.ZERO, 1.)

func send_flight(k: int, origin: Vector3, flight: Air.Flight = null) -> bool:
	if game.daylight.storm_active() or k not in ground.air.FLYING:
		return false
	if ground.air.storm:
		weather(false)
	var id := 0
	var passenger := 0
	if flight != null and flight.passenger:
		if k != K.TRANSPORTER or not pool.reserve_pair(origin, _phase.randf_range(0., 37.)):
			return false
		var pair := pool.admissions()
		id = pair[0]
		passenger = pair[1]
	else:
		id = _insert_member(k, origin, origin, Vector2.ZERO, 1.)
		if not id:
			return false
	var ok := pool.launch_air(id) if flight == null else pool.formation(id, flight.points, flight.ticks, Air.RUN_IN, flight.lane, passenger)
	if not ok:
		_fail("flight schedule")
		return false
	_commit_batch(2 if passenger else 1)
	assault.flyer_count += 1
	if flight != null:
		if passenger:
			assault.horde.register_native(passenger, K.GROUND, 0)
		assault.horde.register_native(id, k, 1)
	sync_passengers()
	return true

func _award(id: int, source: Node3D, area: bool, at: Vector3) -> void:
	loss.emit(id, at, source, area)
	super(id, source, area, at)

func role_event(event: Dictionary) -> void:
	if event.type == "air_loss":
		loss.emit(event.id, event.from, null, false)
	super(event)

func _record_loss(id: int) -> void:
	var kind := pool.slot_kind(int(id & 0xffffffff) - 1)
	casualties += 1
	assault.horde.removed_native(id, kind, kind in ground.air.FLYING)
	if kind not in ground.GUARDS and pending - 1 == assault.guard_count:
		assault.delay_after_clear()

func _physics_process(delta: float) -> void:
	if not active or game.lost:
		return
	query_cost = 0
	if pending > 0 or pool.falling_count() > 0:
		clock = Time.get_ticks_usec()
		dirty = true
		_advance(delta)
	step += 1

func _process(_delta: float) -> void:
	if active:
		_render()

func _exit_tree() -> void:
	if is_instance_valid(assault):
		assault.native_match = null
		assault.battle_trial = null
	ground.roles.close()
	super()

func _fail(reason: String) -> void:
	active = false
	push_error("Native swarm failure: " + reason)
	if is_instance_valid(game) and not game.lost:
		game.defeat("Ошибка симуляции роя")
