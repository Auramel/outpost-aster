extends SceneTree
# Bake the supplied local glTF channels, without importing the inspection scenes.
const BASE := ["Creature", "Fore-1", "Mid-1", "Hind-1", "Fore1", "Mid1", "Hind1", "Jaw-1", "Jaw1"]
const EXTRA := {
	"ground": ["Lower Tail", "Forked Sting", "Fork-1", "Fork1"],
	"tank": [],
	"super_tank": ["Hammer-1", "Hammer1"],
	"catapult": ["Tail", "Scoop"],
	"ram": ["Prow"],
	"shooter": ["Lower Tail", "Forked Sting", "Quills"],
}

func _initialize() -> void:
	var dir: String = get_script().resource_path.get_base_dir()
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("Support.json")))
	var data := FileAccess.get_file_as_bytes(dir.path_join("Support.bin"))
	var library := AnimationLibrary.new()
	for entry in manifest.records:
		var clip := Animation.new()
		var joints: Array = BASE + EXTRA[entry.model]
		clip.length = entry.tracks[0].duration
		for i in joints.size() + 1:
			var translation := i == 0
			var joint: String = joints[maxi(0, i - 1)]
			var index := clip.add_track(Animation.TYPE_POSITION_3D if translation else Animation.TYPE_ROTATION_3D)
			clip.track_set_path(index, NodePath(joint))
			for track in entry.tracks:
				if track.node != joint or (track.path == "translation") != translation:
					continue
				for key in int(track.keys):
					var off := int(track.offset) + key * int(track.floatsPerKey) * 4
					var t := data.decode_float(off)
					var v := Vector3(data.decode_float(off+4), data.decode_float(off+8), data.decode_float(off+12))
					if translation:
						clip.position_track_insert_key(index, t, v)
					else:
						clip.rotation_track_insert_key(index, t, Quaternion(v.x, v.y, v.z, data.decode_float(off+16)).normalized())
			assert(clip.track_get_key_count(index) > 0)
		library.add_animation(entry.model + "_" + entry.action, clip)
	assert(library.get_animation_list().size() == 18)
	quit(ResourceSaver.save(library, "res://assets/art/models/fauna/support.res", ResourceSaver.FLAG_COMPRESS))
