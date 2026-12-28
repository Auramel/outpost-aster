extends AsterBug

const Rig := preload("res://scripts/anubis_rig.gd")
var home := Vector3.ZERO
var host: AsterBug
var _post_set := false
var _clock := 0.
var _wait := 0.
var _spent := false
var _missing := 0
var _blocked := false
var _lamp: MeshInstance3D
var _dust: Array[Sprite3D] = []
var _veil_left := .9
var _host_generation := 0

func setup(game: Node, enemy_kind: Kind, formation_offset: Vector2) -> void:
	super.setup(game, enemy_kind, formation_offset)
	_setup_anubis()
	home = global_position
	if kind == Kind.STARBREAKER or kind == Kind.SCAVENGER:
		_lamp = AsterArt.primitive(_look, "orb", Vector3.ONE, Vector3.ZERO,
			Color("#acff87") if kind == Kind.SCAVENGER else Color("#ff8b38"), true)
		_lamp.hide()
	if kind == Kind.LEVIATHAN:
		_look.rotation.x = .27
		_look.position.y = -.61

func _build_shell() -> void:
	_look.add_child(_tail)
	rig = Rig.new()
	rig.build(self)

func _build_hitbox() -> void:
	var collider := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = .12 if kind == Kind.SCAVENGER else .64
	shape.height = .24 if kind == Kind.SCAVENGER else 1.54
	collider.shape = shape
	collider.position.y = shape.height * .5 + .01
	add_child(collider)

func hit_point() -> Vector3:
	match kind:
		Kind.REAPER: return global_position + Vector3.UP * 1.8
		Kind.STARBREAKER: return global_position + Vector3.UP
		Kind.LEVIATHAN: return rig.socket("Maw")
		Kind.STORMCALLER: return global_position + Vector3.UP * .8
		Kind.SCAVENGER: return global_position + Vector3.UP * .08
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
		Kind.STARBREAKER:
			if key.begins_with("charge") or key == "weapon":
				_blocked = true
				_jam(false)
		Kind.LEVIATHAN:
			if key == "mouth":
				tunnel_open = false
				_blocked = true
		Kind.STORMCALLER:
			if key.begins_with("Fan"):
				_missing += 1
				veil_radius *= .74
				if _missing >= 3:
					_blocked = true
					_disperse()
		Kind.SCAVENGER:
			if key == "repair":
				_blocked = true
				_detach()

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
		Kind.LEVIATHAN:
			if _tunnel(delta):
				return
		Kind.STORMCALLER:
			_screen(delta)
		Kind.SCAVENGER:
			if not _blocked and _follow(delta):
				return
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

func _tunnel(delta: float) -> bool:
	if _spent:
		return false
	if _blocked or tunnel_sent >= _balance.tunnel_capacity or (tunnel_open and _wait <= 0.):
		_spent = true
		tunnel_open = false
		if state == &"tunnel":
			state = &"front"
		return false
	if global_position.z > AsterAssault.MEETING_Z + 16.:
		return false
	if state != &"tunnel":
		state = &"tunnel"
		_wait = 2.
		_game.dust.artillery(global_position)
	_stop(delta)
	_turn(Vector3.FORWARD, delta)
	if _wait <= 0. and not tunnel_open:
		tunnel_open = true
		_wait = _balance.tunnel_duration
	return true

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

func _follow(delta: float) -> bool:
	if state == &"incoming" and _entry_index < _confined_entry_points:
		return false
	if not is_instance_valid(host) or host.generation != _host_generation or host.hp <= 0.:
		if state == &"attached" or state == &"shelter":
			_detach()
		if _wait > 0.:
			return false
		_wait = 1.1 + fmod(_phase, .47)
		var nearest := 28. * 28.
		for candidate: AsterBug in _game.assault.enemies:
			if not candidate.is_heavy() or not candidate.is_ground_target() or candidate.kind == Kind.STARBREAKER:
				continue
			var distance := global_position.distance_squared_to(candidate.global_position)
			if distance < nearest:
				host = candidate
				_host_generation = host.generation
				nearest = distance
		if not is_instance_valid(host) or host.hp <= 0.:
			return false
	if state != &"attached":
		var rear := host.global_position + host.global_basis.z * 1.5
		if global_position.distance_squared_to(rear) > 1.35:
			_walk(rear, delta)
			return true
		if state != &"shelter":
			state = &"shelter"
			_wait = .82
		if _wait > 0.:
			_stop(delta)
			return true
		state = &"attached"
		collision_mask = 0
		velocity = Vector3.ZERO
		_wait = .8
	var hull := host._shell
	var box := hull.get_aabb()
	var seat := box.get_center() + box.size * Vector3(.14 * sin(_clock * 2.2), .47, .12 * cos(_clock * 1.6))
	global_position = global_position.move_toward(hull.to_global(seat), delta * 11.)
	rotation.y = host.rotation.y + .5 * sin(_clock)
	_lamp.visible = host.hp < host.max_hp
	if _lamp.visible:
		_lamp.global_position = rig.socket("Palp")
		_lamp.scale = Vector3.ONE * (.09 + .036 * sin(_clock * 8.))
		if _wait <= 0. and global_position.distance_to(hull.to_global(seat)) < .24:
			host.hp = minf(host.max_hp, host.hp + delta * _balance.symbiont_healing)
	return true

func _detach() -> void:
	host = null
	_lamp.hide()
	if state == &"attached" or state == &"shelter":
		state = &"front"
		collision_mask = AsterArt.SOLID | AsterArt.TANK
		_wait = 1.

func _update_pose(delta: float) -> void:
	rig.pose(_clock)
	if kind != Kind.LEVIATHAN:
		_look.rotation.x = .16 * _windup_left / WINDUP_TIME - .19 * _strike_left / STRIKE_TIME
	_look.rotation.z = .045 * sin(_clock * 65.) * _flash / .16

func _on_death() -> void:
	tunnel_open = false
	jamming = false
	if _lamp != null:
		_lamp.hide()
	_disperse()

func _update_fall(delta: float) -> void:
	_look.rotation.z += delta * 3.
	_look.position.y -= delta * .74
