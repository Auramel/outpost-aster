extends AsterBug

const Rig := preload("res://scripts/anubis_rig.gd")
var home := Vector3.ZERO
var _post_set := false
var _clock := 0.
var _slash_right := true
var _windup_active := false
var _lost_left := false
var _lost_right := false
var _wait := 0.
var _blocked := false
var _lamp: MeshInstance3D

func setup(game: Node, enemy_kind: Kind, formation_offset: Vector2) -> void:
	super.setup(game, enemy_kind, formation_offset)
	_setup_anubis()
	home = global_position if is_inside_tree() else position
	if kind == Kind.STARBREAKER:
		_lamp = rig.pulse("Core")

func _build_shell() -> void:
	_look.add_child(_tail)
	rig = Rig.new()
	rig.build(self)

func _build_hitbox() -> void:
	var collider := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = .64
	shape.height = 1.54
	collider.shape = shape
	collider.position.y = shape.height * .5 + .01
	add_child(collider)

func hit_point() -> Vector3:
	match kind:
		Kind.REAPER: return global_position + Vector3.UP * 1.8
		Kind.STARBREAKER: return global_position + Vector3.UP
	return super.hit_point()

func _melee_reach() -> float:
	return 2.45 if kind == Kind.REAPER else super._melee_reach()

func _organ_hit(organ: Organ) -> void:
	if organ.hp > 0. or organ.zone == Zone.LEG:
		return
	var key: String = rig.organ_key(organ)
	match kind:
		Kind.REAPER:
			if key.begins_with("arm"):
				_power *= .62
				if key == "armL":
					_lost_left = true
				else:
					_lost_right = true
		Kind.STARBREAKER:
			if key.begins_with("charge") or key == "weapon":
				_blocked = true
				_jam(false)

func _move(delta: float) -> void:
	_clock += delta
	_wait -= delta
	if state in [&"carried", &"transport_fall", &"transport_stun"]:
		super._move(delta)
		return
	_guard(delta)

func _guard(delta: float) -> void:
	if state == &"incoming":
		_follow_entry(delta)
		return
	if not _post_set:
		home = global_position
		_post_set = true
		state = &"watch"
	var player: AsterPlayer = _game.player
	var engaged := player.alive and home.distance_to(player.global_position) < _balance.hive_notice
	if kind == Kind.STARBREAKER and not _blocked:
		if not engaged:
			_jam(false)
			_wait = 0.
			state = &"watch"
		elif _wait <= 0.:
			if state == &"charging":
				state = &"interference"
				_jam(true)
				_wait = _balance.jammer_duration
			elif jamming:
				_jam(false)
				state = &"watch"
				_wait = _balance.jammer_pause
			else:
				state = &"charging"
				_wait = _balance.jammer_charge
				_game.notify("Звездобой заряжает орудие · поразите накопитель")
		if state == &"charging" or jamming:
			_lamp.show()
	if engaged and home.distance_to(global_position) < 34. and _engage_player(delta):
		return
	if AsterArt.horizontal(global_position - home).length_squared() > .4:
		_walk(home, delta)
	else:
		_stop(delta)
		_turn(player.global_position - global_position if engaged else Vector3.FORWARD, delta)

func _jam(enabled: bool) -> void:
	jamming = enabled
	if not enabled:
		_lamp.hide()
		if _blocked:
			state = &"watch"

# Seek the existing GLB, keeping game events authoritative even on cancellation.
func _update_pose(delta: float) -> void:
	match kind:
		Kind.REAPER:
			var winding := _attack_target != null
			if winding and not _windup_active:
				_slash_right = not _slash_right
			_windup_active = winding
			if _lost_left or _lost_right:
				_slash_right = _lost_left
			if (winding or _strike_left > 0.) and not (_lost_left and _lost_right):
				var contact := 2.5 if _slash_right else 1.5
				var progress := -_windup_left / WINDUP_TIME if winding else 1. - _strike_left / STRIKE_TIME
				rig.pose(contact + .5 * progress)
			else:
				rig.pose(fmod(_clock, .84))
		Kind.STARBREAKER:
			const DISCHARGE := 62. / 24.
			if state == &"charging":
				rig.pose(DISCHARGE * (1. - _wait / _balance.jammer_charge))
			elif jamming:
				rig.pose(minf(3.9, DISCHARGE + _balance.jammer_duration - _wait))
			else:
				rig.pose(0.)
	_look.rotation.x = .16 * _windup_left / WINDUP_TIME - .19 * _strike_left / STRIKE_TIME
	_look.rotation.z = .045 * sin(_clock * 65.) * _flash / .16

func _on_death() -> void:
	jamming = false
	if _lamp != null:
		_lamp.hide()

func _update_fall(delta: float) -> void:
	_look.rotation.z += delta * 3.
	_look.position.y -= delta * .74
