extends RefCounted

# The isolated march and contact scenes start downstream of the cave exits.
# Interpolate the playable banks surveyed in swarm_valley, not the camera.
const SECTIONS := [32., 60., 100., 150., 200., 300., 400., 500., 600.]
const BANKS := [Vector2(-28.,34.), Vector2(-45.,53.), Vector2(-57.,65.),
	Vector2(-68.,76.), Vector2(-81.,89.), Vector2(-94.,102.), Vector2(-96.,104.),
	Vector2(-92.,100.), Vector2(-83.,90.)]
const FILES := 25

static func section(z: float) -> Vector2:
	for i in range(1, SECTIONS.size()):
		if z <= SECTIONS[i]:
			return BANKS[i-1].lerp(BANKS[i], clampf(inverse_lerp(SECTIONS[i-1], SECTIONS[i], z), 0., 1.))
	return BANKS[-1]

static func lane(index: int, z: float, jitter: float, flying := false) -> float:
	var span := section(z)
	# Coprime stride covers both flanks even in a partial row. Stagger
	# neighbouring rows without changing the number or depth of ranks.
	var row := index / FILES
	var middle := .34 if row % 2 == 0 else .66
	var fraction := (float(index * 7 % FILES) + middle + .29 * jitter) / FILES
	if not flying and absf(z - 82.4) < 7.5:
		# The wind-cut rock interrupts the Wadi here. Divide the free
		# length on either side in proportion to the space left.
		var gap := 2. * sqrt(7.5 * 7.5 - (z - 82.4) * (z - 82.4))
		var x := lerpf(span.x, span.y - gap, fraction)
		return x + (gap if x > 14.5 - gap * .5 else 0.)
	return lerpf(span.x, span.y, fraction)

static func approach(x: float, z: float, to: float) -> float:
	var source := section(z)
	var target := section(to)
	# At the final ground waypoint the eastern bank is just outside the
	# supported flank. Fit the full rank into the actual entry interval.
	if to == AsterTerrain.FLANK_PASS_Z:
		target.x = maxf(target.x, -AsterTerrain.FLANK_PASS_X)
		target.y = minf(target.y, AsterTerrain.FLANK_PASS_X)
	return lerpf(target.x, target.y, inverse_lerp(source.x, source.y, x))
