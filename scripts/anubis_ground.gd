extends AsterBug

const Rig := preload("res://scripts/anubis_rig.gd")
var home := Vector3.ZERO
var _post_set := false
var _clock := 0.
var _slash_right := true
var _windup_active := false
var _lost_left := false
var _lost_right := false
var _fan_time := 0.
var _wait := 0.
var _missing := 0
var _blocked := false
var _lamp: MeshInstance3D
var _dust: Array[Sprite3D] = []
var _veil_left := .9

func setup(game: Node, enemy_kind: Kind, formation_offset: Vector2) -> void:
	super.setup(game, enemy_kind, formation_offset)
	_setup_anubis()
	home = global_position if is_inside_tree() else position
	if kind == Kind.STARBREAKER:
		_lamp = AsterArt.primitive(_look, "orb", Vector3.ONE, Vector3.ZERO,
			Color("#ff8b38"), true)
		_lamp.hide()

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
	if kind == Kind.STORMCALLER:
		_set_sand_capsule(collider)

func hit_point() -> Vector3:
	match kind:
		Kind.REAPER: return global_position + Vector3.UP * 1.8
		Kind.STARBREAKER: return global_position + Vector3.UP
		Kind.STORMCALLER: return global_position + Vector3.UP * .8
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
		Kind.STORMCALLER:
			if key.begins_with("Fan"):
				_missing += 1
				veil_radius *= .74
				if _missing >= 3:
					_blocked = true
					_disperse()

func _move(delta: float) -> void:
	_clock += delta
	_wait -= delta
	if state in [&"carried", &"transport_fall", &"transport_stun"]:
		super._move(delta)
		return
	match kind:
		Kind.REAPER, Kind.STARBREAKER:
			_guard(delta)
			return
		Kind.STORMCALLER:
			_screen(delta)
	super._move(delta)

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
			_lamp.global_position = rig.socket("Core") + Vector3.UP * .35
			_lamp.scale = Vector3.ONE * (1.25 + .16 * sin(_clock * 14.) if jamming else .12 + .8 * (1. - _wait / _balance.jammer_charge))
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

func _screen(delta: float) -> void:
	if _blocked or global_position.z > 170. or global_position.z < AsterTerrain.FLANK_PASS_Z:
		if not _dust.is_empty():
			_disperse()
		return
	var radius: float = _balance.veil_radius * pow(.74, _missing)
	_veil_left -= delta
	if _veil_left <= 0.:
		veil_radius = move_toward(veil_radius, radius, delta * radius * .44)
	var visible_radius := maxf(veil_radius, 1.6)
	if _dust.is_empty():
		for i in 12:
			var puff := Sprite3D.new()
			puff.texture = AsterBattleDust.puff_texture()
			puff.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			puff.modulate = Color(.87, .62, .39, .50)
			puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(puff)
			_dust.append(puff)
	for i in _dust.size():
		var a := i * TAU / _dust.size() + _clock * .82
		var distance := visible_radius * (.27 if i % 2 == 0 else .78)
		var puff := _dust[i]
		puff.position = Vector3(cos(a) * distance, 1.4 + .44 * sin(a * 3.), sin(a) * distance)
		puff.pixel_size = visible_radius * 1.6 / puff.texture.get_width()

func _disperse() -> void:
	veil_radius = 0.
	for puff in _dust:
		puff.queue_free()
	_dust.clear()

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
		Kind.STORMCALLER:
			if not _dust.is_empty():
				_fan_time += delta
				# Loop the open fans at matching keys, preserving fractional time.
				if _fan_time >= 66. / 24.:
					_fan_time = (43. + fmod(_fan_time * 24. - 66., 23.)) / 24.
			elif _fan_time > 0.:
				_fan_time = maxf(_fan_time, 81. / 24.) + delta
				if _fan_time >= 3.95:
					_fan_time = 0.
			rig.pose(_fan_time)
	_look.rotation.x = .16 * _windup_left / WINDUP_TIME - .19 * _strike_left / STRIKE_TIME
	_look.rotation.z = .045 * sin(_clock * 65.) * _flash / .16

func _on_death() -> void:
	jamming = false
	if _lamp != null:
		_lamp.hide()
	_disperse()

func _update_fall(delta: float) -> void:
	_look.rotation.z += delta * 3.
	_look.position.y -= delta * .74
