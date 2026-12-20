extends RefCounted
## Plate coordinates in the authored yaw frame (receiver frame for КП-12).
## The same pads are used by live guns, the codex and thumbnail renders.
const Marks := preload("res://scripts/factory_marks.gd")

static func mount(parent: Node3D, key: String, slot := 0) -> void:
	match key:
		"thresher":
			# Rear lip of the sight, above the extended ammunition box.
			Marks.plate(parent, key, slot, Vector3(0, .389, .3792), Vector3.BACK, Vector3.UP, .18)
		"stinger":
			# Chamfered side armour above and aft of the trunnion.
			Marks.plate(parent, key, slot, Vector3(.6691, .119, .188),
				Vector3(1., .185, 0).normalized(), Vector3(-.185, 1., 0).normalized(), .155)
		"dragonfly":
			# Rear of the fixed sight housing, above both magazine variants.
			Marks.plate(parent, key, slot, Vector3(0, .413, .2980), Vector3.BACK, Vector3.UP, .238)
		"bulba":
			# Sloping central armour between the two rocket pods.
			Marks.plate(parent, key, slot, Vector3(0, -.218, .3661),
				Vector3(0, 1.92572, 1.).normalized(), Vector3(0, 1., -1.92572).normalized(), .146)
		"dreadnought":
			Marks.plate(parent, key, slot, Vector3(0, 1.314, 1.4264), Vector3.BACK, Vector3.UP, .268)
		"hmg":
			# Fixed access panel on the right, clear of the left-hand feed.
			Marks.plate(parent, key, slot, Vector3(.1258, 1.061, .344), Vector3.RIGHT, Vector3.UP, .12)
