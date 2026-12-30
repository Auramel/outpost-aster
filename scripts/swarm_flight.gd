extends RefCounted

# Capture HQ-14 tuning once from the same balance and off-tree R2 template
# as the rest of the pool. No per-fighter script or physics node.
const Roles := preload("res://scripts/legacy_roles.gd")
const Thunderwing := preload("res://scripts/thunderwing.gd")
const K = AsterBug.Kind

static func describe(game: Node, model: AsterBug) -> Dictionary:
	if not model is AsterFlyingBug:
		return {}
	var b: AsterBalance = game.balance
	var altitude := b.flyer_cruise_height
	if model.kind == K.KAMIKAZE:
		altitude = minf(altitude, Roles.LOW_FLIGHT)
	var flight := {
		"altitude":b.thunderwing_altitude if model.kind == K.THUNDERWING else altitude - model._body_hitbox.position.y,
		"launch_rate":AsterFlyingBug.LAUNCH_SPEED_FACTOR, "flight_height":AsterFlyingBug.FLIGHT_HEIGHT,
		"descent":AsterFlyingBug.DESCENT_SPEED, "dive_range":AsterFlyingBug.DIVE_RANGE,
		"dive_reach":AsterFlyingBug.DIVE_REACH, "dive_time":AsterFlyingBug.DIVE_TIME,
		"recovery":AsterFlyingBug.RECOVERY_TIME, "air_spacing":AsterAssault.AIR_SPACING,
		"meeting_z":AsterAssault.MEETING_Z, "dive_limit":AsterAssault.PLAYER_DIVE_LIMIT,
		"core_face":AsterStructure.CORE_HALF.z, "wall_center":AsterStructure.WALL_CENTER,
		"melee_penetration":b.melee_penetration,
	}
	match model.kind:
		K.FLYER:
			flight.merge({"needle_range":minf(Roles.NEEDLE_RANGE, b.shooter_range),
				"needle_aim":Roles.NEEDLE_AIM, "quill_speed":AsterBugProjectile.QUILL_SPEED})
		K.TRANSPORTER:
			var sites := PackedVector3Array()
			for site: Vector3 in AsterSpecialFlyer.LANDING_SITES:
				sites.append(AsterRedCanyon.authored(site))
			flight.merge({"pickup":b.transporter_pickup_range, "sites":sites,
				"passage":AsterRedCanyon.authored(AsterSpecialFlyer.DELIVERY_PASSAGE),
				"drop_height":AsterSpecialFlyer.DELIVERY_CLEAR_HEIGHT})
		K.THUNDERWING:
			flight.merge({"egg_count":Thunderwing.EGGS, "egg_delay":b.egg_delay,
				"egg_penetration":b.kamikaze_penetration})
	return flight
