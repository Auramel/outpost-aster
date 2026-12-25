extends AsterFlyingBug

const Rig := preload("res://scripts/anubis_rig.gd")
const EGGS := 12
var released := 0
var _next_egg := 0
var _wait := 0.
var _clock := 0.
var _signal: MeshInstance3D

# Use the same gravity, swept collision, wall and turret checks as a rock.
class Egg extends AsterBugProjectile:
	func release(game: Node, source: AsterBug, at: Vector3, mesh: Mesh, power: float) -> void:
		_game = game
		_source = source.get_rid()
		_damage = power
		_radius = game.balance.egg_radius
		_penetration = game.balance.kamikaze_penetration
		_left = 5.
		global_position = at
		_velocity = Vector3.DOWN * 1.4
		var shell := MeshInstance3D.new()
		shell.mesh = mesh
		add_child(shell)

func setup(game: Node, enemy_kind: Kind, formation_offset: Vector2) -> void:
	super.setup(game, enemy_kind, formation_offset)
	_setup_anubis()
	_fall_time = 2.4
	_signal = AsterArt.primitive(_look, "orb", Vector3.ONE, Vector3.ZERO, Color("#ffb73b"), true)
	_signal.hide()

func _build_hitbox() -> void:
	_build_flight_body(.62, 2.8, .25)
	_body_hitbox.position.y = 1.

func _build_shell() -> void:
	_look.add_child(_tail)
	rig = Rig.new()
	rig.build(self)

func hit_point() -> Vector3:
	return to_global(Vector3(0, 1., .2))

func _cruise_y() -> float:
	return _balance.thunderwing_altitude

func _organ_hit(organ: Organ) -> void:
	if organ.zone == Zone.WING:
		if organ.hp <= 0.:
			hp = 0.
		else:
			super._organ_hit(organ)

func _move(delta: float) -> void:
	if _formation(delta):
		return
	if state == &"launch" or _next_egg >= EGGS:
		super._move(delta)
		return
	if not is_instance_valid(_base_victim) or _base_victim.hp <= 0.:
		_base_victim = _choose_victim()
		if _base_victim == null:
			return
	var overhead := _aim_position(_base_victim)
	overhead.y = _cruise_y()
	overhead.x += horde_lane * smoothstep(13., AsterAssault.MEETING_Z, global_position.z - overhead.z)
	_cruise(overhead, delta)
	if global_position.distance_squared_to(overhead) > 3.24:
		state = &"cruise"
		_signal.hide()
		return
	if state != &"bombing":
		state = &"bombing"
		_wait = 2.
	_wait -= delta
	_signal.show()
	_signal.global_position = rig.socket("Egg%02d" % _next_egg) + Vector3.DOWN * .28
	_signal.scale = Vector3.ONE * (.18 + .09 * cos(_clock * 14.))
	if _wait > 0.:
		return
	_signal.hide()
	while _next_egg < EGGS:
		var index := _next_egg
		_next_egg += 1
		var origin: Vector3 = rig.drop_egg(index)
		if not origin.is_finite():
			continue
		var egg := Egg.new()
		_game.add_child(egg)
		egg.release(_game, self, origin, rig.egg_mesh(index), _power)
		released += 1
		_wait = _balance.egg_delay
		break
	if _next_egg == EGGS:
		state = &"cruise"

func _update_pose(delta: float) -> void:
	_clock += delta
	rig.pose(_clock)
	_look.rotation.z = .04 * sin(_clock * 2.2)
	_look.rotation.x = .15 * sin(_clock * 4.) if state == &"bombing" else 0.

func _on_death() -> void:
	_signal.hide()
	super._on_death()

func _update_fall(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 23. * delta
		move_and_slide()
	_look.rotation.z = move_toward(_look.rotation.z, 1.4, delta * 2.6)
