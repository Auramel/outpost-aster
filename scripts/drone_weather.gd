extends RefCounted

const FAILURE_RATE := .008
const RESTORE_WORK := 42.
var down := false
var landed := false
var repair_left := 0.
var damage_taken := 0.
var _landing := Vector3.ZERO
var _drift := 0.
var _rng := RandomNumberGenerator.new()
var _marker: Label3D
var compensation := Vector3.ZERO
var strength := 0.

func update(machine: Node3D, game: Node, delta: float, active: bool) -> bool:
	if down:
		machine.global_position = machine.global_position.move_toward(_landing, 5.2 * delta)
		landed = machine.global_position.is_equal_approx(_landing)
		return true
	strength = game.daylight.storm_strength if active else 0.
	if strength <= 0.:
		compensation = Vector3.ZERO
		return false
	var wind := AsterBattleDust.STORM_WIND.normalized()
	_drift += delta
	compensation = wind * strength * (1.1 + .65 * sin(4.5 * _drift))
	if _rng.randf() >= 1. - exp(-FAILURE_RATE * strength * strength * delta):
		return false
	force_landing(machine)
	return true

func speed(course: Vector3, rated: float) -> float:
	# Autopilot spends part of its thrust holding the planned ground track.
	if strength <= 0.:
		return rated
	var along := course.normalized().dot(compensation)
	var across := (compensation - course.normalized() * along).length_squared()
	var thrust := rated * (1. - .22 * strength)
	return clampf(sqrt(maxf(0., thrust * thrust - across)) + along, .38 * rated, rated)

func force_landing(machine: Node3D) -> void:
	if down:
		return
	down = true
	landed = false
	repair_left = RESTORE_WORK
	var from := machine.global_position
	var floor_hit := AsterArt.ray(machine.get_world_3d(), from, from + Vector3.DOWN * 160., AsterArt.SOLID | AsterArt.ACCESS)
	var clearance := .04 if machine is AsterEngineer else .65
	_landing = from
	if not floor_hit.is_empty():
		_landing.y = minf(from.y, floor_hit.position.y + clearance)
	if not _marker:
		_marker = Label3D.new()
		_marker.modulate = Color("#ffc273")
		_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_marker.position.y = 1.15
		_marker.font_size = 34
		_marker.text = "ОТКАЗ · РМ-4"
		_marker.visibility_range_end = 48.
		machine.add_child(_marker)
	_marker.show()
	if machine is AsterEngineer:
		machine.set_mining_suspended(true)
		machine.velocity = Vector3.ZERO
		machine.set_task(null, false, PackedVector3Array())
	elif machine is AsterAmmoDrone:
		machine._release_target()
		machine.flight = AsterAmmoDrone.Flight.RETURNING
	# Cargo stays physically on a grounded courier. A destroyed courier loses
	# its crate via the normal damage path. Only a repaired one can return it.
	if _rng.randf() < .48 and machine.has_method("damage"):
		damage_taken = minf(machine.hp - 1., machine.max_hp * .18)
		if damage_taken > 0.:
			machine.damage(damage_taken, 1.e6)

func service(machine: Node3D, amount: float) -> bool:
	if not down or not landed or amount <= 0.:
		return false
	repair_left = maxf(0., repair_left - amount)
	if repair_left == 0.:
		down = false
		landed = false
		_marker.hide()
		if machine is AsterEngineer:
			machine.set_mining_suspended(false)
		elif machine is AsterAmmoDrone:
			machine._depart(machine._dock(), AsterAmmoDrone.Flight.RETURNING)
		else:
			machine.repair(machine.max_hp)
			machine.phase = machine.Phase.HOME
	return true
