class_name AsterBugProjectile
extends Node3D

const ROCK_SCALE := .56
const GRAVITY := 16.0
const QUILL_SPEED := 48.0
const HMG := preload("res://scripts/manual_hmg.gd")
const CREW_LAYER := AsterArt.CREW
const COVER := AsterArt.SOLID | AsterArt.ACCESS | AsterArt.TARGET

var _game: Node
var _velocity := Vector3.ZERO
var _damage := 0.0
var _penetration := 0.0
var _radius := 0.0
var _left := 0.0
var _source: RID
var _query := PhysicsRayQueryParameters3D.new()
var _swarm_source := 0

static func flight_time(origin: Vector3, target: Vector3) -> float:
	return 0.82 + AsterArt.horizontal(target - origin).length() / 20.0

static func rock_velocity(origin: Vector3, target: Vector3, duration: float) -> Vector3:
	return (target - origin) / duration + Vector3.UP * (GRAVITY * duration * 0.5)

func launch_rock(game: Node, source: AsterBug, origin: Vector3, target: Vector3, source_id := 0) -> void:
	_game = game
	_source = source.get_rid() if source else RID()
	_swarm_source = source_id
	global_position = origin
	var settings: AsterBalance = game.balance
	_damage = settings.catapult_damage
	_penetration = settings.rock_penetration
	_radius = settings.catapult_radius
	var duration := flight_time(origin, target)
	_left = duration + 2.0
	_velocity = rock_velocity(origin, target, duration)
	AsterFaunaModels.attach(AsterBug.Kind.CATAPULT, self, &"Rock", &"bug_rock",
		Vector3.DOWN * 0.21, Vector3.ONE * ROCK_SCALE)

# An egg in free flight retains the complete handle of the original
# carrier. Its source may already be dead or the slot occupied again.
func launch_egg(game: Node, source_id: int, origin: Vector3, mesh: Mesh, power: float) -> void:
	_game = game
	_swarm_source = source_id
	_damage = power
	_radius = game.balance.egg_radius
	_penetration = game.balance.kamikaze_penetration
	_velocity = Vector3.DOWN * 1.4
	_left = 5.
	global_position = origin
	var shell := MeshInstance3D.new()
	shell.mesh = mesh
	add_child(shell)

func launch_quill(game: Node, source: AsterBug, origin: Vector3, target: Vector3, source_id := 0) -> void:
	_game = game
	_source = source.get_rid() if source else RID()
	_swarm_source = source_id
	global_position = origin
	var settings: AsterBalance = game.balance
	_damage = settings.shooter_damage
	_penetration = settings.quill_penetration
	_left = (settings.shooter_range + 2.0) / QUILL_SPEED
	_velocity = (target - origin).normalized() * QUILL_SPEED
	look_at(origin + _velocity, Vector3.RIGHT if absf(_velocity.normalized().y) > 0.95 else Vector3.UP)
	AsterModels.attach(self, &"bug_quill", Vector3.ZERO, Vector3.ONE * 1.30, false)
	# The model supplies the point. Keep its tail muted against sunlit sand.
	AsterArt.box(self, Vector3(0.012, 0.012, 0.46), Vector3.BACK * .32, Color("#a7774d"))

func _physics_process(delta: float) -> void:
	if _game.lost:
		queue_free()
		return
	_left -= delta
	var gravity := Vector3.DOWN * (GRAVITY if _radius > 0.0 else 0.0)
	var ahead := global_position + _velocity * delta + gravity * delta * delta * 0.5
	_velocity += gravity * delta
	var layers := COVER | AsterArt.PLAYER | CREW_LAYER
	if _radius > 0.0:
		layers |= AsterArt.ENEMY
	var query := _query
	query.from = global_position
	query.to = ahead
	query.collision_mask = layers
	query.collide_with_areas = true
	if _source.is_valid():
		query.exclude = [_source]
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(query)
	var skipped := false
	while not hit.is_empty() and hit.collider is Area3D:
		var marker := AsterArt.hit_target(hit.collider)
		if not ((marker is AsterStructure and not marker.blocking) or (marker is AsterTurret and marker.hp <= 0.0)):
			break
		skipped = true
		var excluded := query.exclude
		excluded.append(hit.rid)
		query.exclude = excluded
		hit = space.intersect_ray(query)
	if skipped:
		# A ruined marker ignored on this chord may be rebuilt next tick.
		query.exclude = []
	if _swarm_source and _radius > 0.:
		var trial: Node = _game.assault.battle_trial
		if is_instance_valid(trial):
			var contact: Dictionary = trial.pool.trace(global_position, hit.get("position", ahead), _swarm_source)
			if not contact.is_empty():
				hit = contact
	if hit.is_empty():
		global_position = ahead
		if _radius > 0.0:
			rotate_object_local(Vector3(0.8, 0.2, 0.56).normalized(), delta * 7.4)
		if _left <= 0.0:
			queue_free()
		return
	var point: Vector3 = hit.position
	var normal: Vector3 = hit.normal
	if _radius > 0.0:
		_game.effects.artillery_impact(point, normal)
		_game.dust.artillery(point)
		_game.bug_blast(point, _damage, _radius, true, _penetration)
	else:
		var obstacle: CollisionObject3D = hit.collider
		var personnel := (obstacle.collision_layer & CREW_LAYER) != 0
		var victim: Node = obstacle if obstacle is AsterPlayer or personnel else AsterArt.hit_target(obstacle)
		if personnel or victim is HMG or victim is AsterPlayer or victim is AsterStructure or victim is AsterTurret or victim is AsterTurretSite or victim is AsterEngineer or victim is AsterAmmoDrone:
			victim.damage(_damage, _penetration)
		_game.projectile_impact(point, normal)
	queue_free()
