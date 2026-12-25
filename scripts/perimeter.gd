extends RefCounted

const PRICE := 75
const LOAD_TIME := .65
const INSTALL_TIME := 1.6
const COLUMNS := 28
const ROWS := 2
const SETBACK := 5.0
const SPACING := 4.5
const HOVER := Vector3(0, .40, -.29)
const TRIGGER_SQ := 1.65 * 1.65

static func survey(fleet: AsterEngineering) -> Array[Transform3D]:
	var sites: Array[Transform3D] = []
	var outline := AsterCanyonFortress.OUTWORK_OUTLINE
	var west := AsterRedCanyon.authored(Vector3.RIGHT * outline.front().x).x
	var east := AsterRedCanyon.authored(Vector3.RIGHT * outline.back().x).x
	for column in COLUMNS:
		for row in ROWS:
			var x := lerpf(west, east, (column + .25 + .5 * row) / COLUMNS)
			# Bridge the gate recess and avoid sending the outer row back inside a bend.
			var front := maxf(AsterTerrain.OUTWORK_APPROACH_Z, AsterCanyonFortress.perimeter_depth(x))
			for side in [-2., 2.]:
				front = maxf(front, AsterCanyonFortress.perimeter_depth(x + side))
			for offset in [0., .8, -.8, 1.6, -1.6]:
				var z: float = front + SETBACK + row * SPACING + offset
				var p := Vector3(x, AsterTerrain.surface_height(x, z), z)
				var hit := AsterArt.ray(fleet.get_world_3d(), p + Vector3.UP * 4., p + Vector3.DOWN, AsterArt.SOLID)
				if hit.is_empty() or absf(hit.position.y - p.y) > .25 or hit.normal.y < .91:
					continue
				if hit.collider.get_meta(AsterArt.FOOTSTEP_SURFACE, &"") != &"sand":
					continue
				if not fleet.flight_column(hit.position + HOVER).is_finite():
					continue
				var basis := Basis(Quaternion(Vector3.UP, hit.normal)) * Basis(Vector3.UP, column * 1.83)
				sites.append(Transform3D(basis, hit.position))
				break
	return sites
