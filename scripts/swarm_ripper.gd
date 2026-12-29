extends AsterBug

# Close-contact adapter. Keep the existing damage/organ API and live Jolt
# contact on buildings. The march and the decisions share one C++ director.
var pool: AsterSwarmMarch
var slot := -1

func _choose_wall(inner_only := false) -> AsterStructure:
	var sections := PackedVector3Array()
	for section: AsterStructure in _game.walls:
		var surcharge := 7. + 3.5 * section.hp / section.max_hp if section.blocking else 0.
		sections.append(Vector3(section.global_position.x, surcharge, float(section.is_outwork)))
	var index := pool.choose_wall(global_position.x, not inner_only and not _past_outwork, sections)
	return _game.walls[index] if index >= 0 else null

func _hit(target_node: Node) -> void:
	_attack_contact = true
	var same := _attack_target == target_node
	var power := pool.strike(same, _attack, _windup_left, _power, _balance.claw_damage_factor if _tail_disabled else 1.)
	if not same:
		_attack_target = null
		_windup_left = 0.
	if power < 0.:
		_attack_target = target_node
		_windup_left = WINDUP_TIME
		_attack = maxf(_balance.bug_attack_period, WINDUP_TIME + STRIKE_TIME)
	elif power > 0.:
		_attack_target = null
		_strike_left = STRIKE_TIME
		_melee_strike = true
		_apply_strike(target_node, power)

func _finish_death() -> void:
	var falling := state == &"drop" or state == &"transport_fall" or state == &"carried"
	super._finish_death()
	if falling:
		_airborne_corpse = true
		_fall_time = 1.2
		_death_left = _fall_time
