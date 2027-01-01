extends RefCounted
## Repeatable operator input on the live peak fixture. No direct FX calls.
const Weapons = preload("res://scripts/operator_weapons.gd")
const Catalog = preload("res://scripts/weapon_tuning.gd")
const Kind = Catalog.Kind

var events := {
	"rifle": 0, "sniper": 0, "launcher": 0, "lmg": 0, "shotgun": 0,
	"frag": 0, "pulse": 0, "repair": 0, "slash": 0, "stab": 0,
	"mounts_during_lmg": 0,
}
var _game: Node
var _player: AsterPlayer
var _tick := 0
var _magazine := 0
var _previous_pulse := 0.0
var _previous_hit := 0.0
var _target: AsterBug

func start(game: Node) -> void:
	_game = game
	_player = game.player
	_magazine = _player.magazine
	for id in Kind.KNIFE:
		var tuning: AsterTuning = _player.weapons.tunings[id]
		if "enhanced" in tuning:
			_player.weapons.enhance(id)
			continue
		for path in tuning.path_count():
			while tuning.upgrade_level(path) < tuning.level_cap(path):
				if not tuning.apply_upgrade(path):
					push_error("Cannot fit weapon module")
					break
	game.child_exiting_tree.connect(_detonation)
	game.get_tree().physics_frame.connect(_step)

func _detonation(node: Node) -> void:
	if node is Weapons.Grenade and node.is_queued_for_deletion() and not _game.lost:
		events.pulse += int(node.pulse)
		events.frag += int(not node.pulse)

func _observe() -> void:
	if _player.tool == 1 and _magazine > _player.magazine:
		events[Catalog.IDS[_player.weapons.primary]] += _magazine - _player.magazine
	if _player.tool == 2 and _player._repair_effect_left > _previous_pulse:
		events.repair += 1
	if _player.tool == AsterPlayer.KNIFE_SLOT and _player.hit_flash > _previous_hit:
		events["stab" if _player.weapon_view._stabbing else "slash"] += 1
	_previous_pulse = _player._repair_effect_left
	_previous_hit = _player.hit_flash

func _mount_shots() -> int:
	var total := 0
	for gun in _game.turrets + _game.dreadnoughts:
		total += gun.shots_fired
	return total

func _look(at: Vector3) -> void:
	var direction := _player.eye.global_position.direction_to(at)
	_player.rotation.y = atan2(-direction.x, -direction.z)
	_player.eye.rotation.x = asin(direction.y)

func _release() -> void:
	Input.action_release(&"fire")
	Input.action_release(&"aim")

func _issue(id: int) -> void:
	_release()
	_player.weapons.issue(id)

func _step() -> void:
	_observe()
	_tick += 1
	match _tick:
		1, 75, 170, 317, 576, 748, 834:
			Input.action_press(&"fire")
		37, 98, 212, 439, 609, 872:
			Input.action_press(&"aim")
		71: _issue(Kind.SNIPER)
		77: Input.action_release(&"fire")
		147: _issue(Kind.LAUNCHER)
		315:
			_issue(Kind.LMG)
			events.mounts_during_lmg = -_mount_shots()
		574:
			events.mounts_during_lmg += _mount_shots()
			_issue(Kind.SHOTGUN)
		650:
			_release()
			_player.weapons.select_grenade()
			_player.weapons.throw_grenade()
		690:
			_player.weapons.select_grenade()
			_player.weapons.throw_grenade()
		735:
			_player.set_tool(2)
			var turret: AsterTurret = _game.turrets[0]
			turret.damage(150.0, INF)
			_look(turret.attack_position())
		810:
			_release()
			_player.set_tool(AsterPlayer.KNIFE_SLOT)
			_player.global_position = _game.SPAWN
			_player.velocity = Vector3.ZERO
			# Move one existing ground unit into knife range, keeping the quota intact.
			for bug: AsterBug in _game.assault.enemies:
				if bug.kind == AsterBug.Kind.GROUND and bug.hp > 500:
					_target = bug
					break
			_target.set_physics_process(false)
			_target.global_position = _game.SPAWN + Vector3.FORWARD * 1.36
		829: _look(_target.hit_point())
		838, 876: _release()
	_magazine = _player.magazine

func finish() -> Dictionary:
	_game.get_tree().physics_frame.disconnect(_step)
	_game.child_exiting_tree.disconnect(_detonation)
	_observe()
	_release()
	return events
