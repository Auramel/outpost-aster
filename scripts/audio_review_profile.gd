class_name AsterAudioReviewProfile
extends RefCounted

const Review = preload("res://scripts/audio_review_catalog.gd")
const DEFAULT_PATH := "user://audio-review/profile.json"
const STATUSES := ["Не проверено", "Всё устраивает", "Требуется настройка", "Требуется замена звука"]
const LAYERS := ["near", "mid", "far"]
const DISTANCES := ["Вблизи", "Средняя дистанция", "Вдали"]
const PARAMETERS := {
	"gain_db": ["Громкость, дБ", -60.0, 12.0, 0.1],
	"pitch": ["Высота тона, ×", 0.5, 2.0, 0.01],
	"spread": ["Случайный разброс тона, ±%", 0.0, 35.0, 0.5, 100.0],
	"near_distance": ["Ближняя граница, м", 0.0, 499.9, 0.1],
	"radius": ["Максимальная дистанция, м", 1.0, 500.0, 0.1],
	"attenuation": ["Затухание, ×", 0.0, 4.0, 0.05],
	"near_db": ["Ближний слой, дБ", -60.0, 12.0, 0.1],
	"mid_db": ["Средний слой, дБ", -60.0, 12.0, 0.1],
	"far_db": ["Дальний слой, дБ", -60.0, 12.0, 0.1],
	"priority": ["Приоритет", 0.0, 20.0, 0.1],
	"limit": ["Лимит одновременно", 1.0, 26.0, 1.0],
	"interval": ["Пауза между повторами, с", 0.0, 120.0, 0.01],
}

var entries: Dictionary
var path: String
var overrides := {}
var notes := {}
var last_event := &""

func _init(registry: Dictionary, file := DEFAULT_PATH) -> void:
	entries = registry
	path = file

func load_profile() -> Error:
	if not FileAccess.file_exists(path):
		return OK
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return ERR_FILE_CORRUPT
	if json.data.get("version") != 1:
		return ERR_FILE_UNRECOGNIZED
	var last: Variant = json.data.get("last_event", "")
	last_event = StringName(last) if last is String and entries.has(StringName(last)) else &""
	var saved: Variant = json.data.get("overrides")
	overrides.clear()
	if saved is Dictionary:
		for raw: String in saved:
			var id := StringName(raw)
			if entries.has(id) and saved[raw] is Dictionary:
				set_parameters(id, saved[raw])
	var annotations: Variant = json.data.get("notes")
	notes.clear()
	if annotations is Dictionary:
		for raw: String in annotations:
			var id := StringName(raw)
			var note: Variant = annotations[raw]
			if not entries.has(id) or not note is Dictionary:
				continue
			var state: Variant = note.get("status", 0)
			var text: Variant = note.get("comment", "")
			if (state is float or state is int) and text is String:
				set_note(id, int(state), text)
			var details: Variant = note.get("details", {})
			if details is Dictionary:
				for key: String in details:
					if not details[key] is String or key.count("/") != 1:
						continue
					var variant := key.get_slice("/", 0)
					var band := key.get_slice("/", 1)
					if variant.is_valid_int() and band.is_valid_int():
						set_detail(id, variant.to_int(), band.to_int(), details[key])
	return OK

func values(id: StringName) -> Dictionary:
	var entry: Review.Entry = entries[id]
	var result := entry.parameters()
	result.merge(overrides.get(id, {}), true)
	return result

func sanitize(id: StringName, proposed: Dictionary) -> Dictionary:
	var entry: Review.Entry = entries[id]
	var defaults := entry.parameters()
	var result := defaults.duplicate()
	for key: String in defaults:
		var value: Variant = proposed.get(key, defaults[key])
		if not (value is float or value is int) or not is_finite(float(value)):
			continue
		var field: Array = PARAMETERS[key]
		var factor: float = field[4] if field.size() > 4 else 1.0
		result[key] = clampf(float(value), field[1] / factor, field[2] / factor)
		if key == "limit":
			result[key] = int(roundf(result[key]))
	if result.has("radius"):
		result.near_distance = minf(result.near_distance, result.radius - 0.1)
	return result

func set_parameters(id: StringName, proposed: Dictionary) -> void:
	var entry: Review.Entry = entries[id]
	var defaults := entry.parameters()
	var changed := sanitize(id, proposed)
	for key: String in defaults:
		if is_equal_approx(float(defaults[key]), float(changed[key])):
			changed.erase(key)
	if changed.is_empty():
		overrides.erase(id)
	else:
		overrides[id] = changed

func set_note(id: StringName, status: int, comment: String) -> void:
	if not entries.has(id):
		return
	var note: Dictionary = notes.get(id, {})
	note.status = clampi(status, 0, STATUSES.size() - 1)
	note.comment = comment
	_store_note(id, note)

func set_detail(id: StringName, variant: int, band: int, text: String) -> void:
	var entry: Review.Entry = entries.get(id)
	if entry == null or variant < 0 or variant > entry.cue.clips.size() or band < -1 or band >= LAYERS.size():
		return
	if (band >= 0 and not entry.has_layers()) or (variant == 0 and band == -1):
		return
	var note: Dictionary = notes.get(id, {})
	var details: Dictionary = note.get("details", {})
	var key := "%d/%d" % [variant, band]
	if text.is_empty():
		details.erase(key)
	else:
		details[key] = text
	note.details = details
	_store_note(id, note)

func detail(id: StringName, variant: int, band: int) -> String:
	return notes.get(id, {}).get("details", {}).get("%d/%d" % [variant, band], "")

func detail_count(id: StringName) -> int:
	return notes.get(id, {}).get("details", {}).size()

func _store_note(id: StringName, note: Dictionary) -> void:
	if int(note.get("status", 0)) == 0 and str(note.get("comment", "")).is_empty() and note.get("details", {}).is_empty():
		notes.erase(id)
	else:
		notes[id] = note

func status(id: StringName) -> int:
	return int(notes.get(id, {}).get("status", 0))

func comment(id: StringName) -> String:
	return notes.get(id, {}).get("comment", "")

func save() -> Error:
	return _write(path, _json({"version": 1, "overrides": overrides, "notes": notes, "last_event": str(last_event)}))

func export_parameters(file: String) -> Error:
	return _write(file, _json({"version": 1, "overrides": overrides}))

func export_report(stem: String) -> Error:
	var rows: Array[Dictionary] = []
	var markdown := PackedStringArray(["# Аудиальная приёмка Outpost Aster", "", "%d событий." % entries.size(), ""])
	var ids := entries.keys()
	ids.sort()
	for id: StringName in ids:
		var entry: Review.Entry = entries[id]
		var category: String = Review.CATEGORIES[entry.category]
		var assets := PackedStringArray()
		for file: String in entry.files():
			assets.append(Review.Catalog.path(file))
		var row := {"category": category, "title": entry.label, "id": str(id), "resources": assets,
			"status": STATUSES[status(id)], "status_id": status(id), "comment": comment(id),
			"original": entry.parameters(), "modified": overrides.get(id, {}), "remarks": _report_details(entry)}
		rows.append(row)
		markdown.append_array(["## %s · %s" % [category, entry.label], "", "- Идентификатор `%s`" % id,
			"- Статус **%s**" % row.status, "- Ресурсы `%s`" % "`, `".join(assets),
			"- Исходные параметры `%s`" % JSON.stringify(row.original),
			"- Изменённые параметры `%s`" % JSON.stringify(row.modified), ""])
		for line: String in str(row.comment).split("\n"):
			if not str(row.comment).is_empty():
				markdown.append("> " + line)
		for item: Dictionary in row.remarks:
			var variant := "вариант %d" % item.variant if item.variant != null else "все варианты"
			var layer: String = item.layer_title if item.layer != null else "все слои"
			markdown.append("")
			markdown.append("**Замечание · %s · %s**" % [variant, layer])
			if not item.resources.is_empty():
				markdown.append("Файлы `%s`" % "`, `".join(item.resources))
			for line: String in str(item.comment).split("\n"):
				markdown.append("> " + line)
		markdown.append("")
	var err := _write(stem + ".json", _json({"version": 1, "events": rows}))
	if err != OK:
		return err
	return _write(stem + ".md", "\n".join(markdown))

func _report_details(entry: Review.Entry) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var details: Dictionary = notes.get(entry.id, {}).get("details", {})
	var keys := details.keys()
	keys.sort()
	var banks := [entry.cue.clips, entry.cue.middle, entry.cue.far]
	for key: String in keys:
		var variant := key.get_slice("/", 0).to_int()
		var band := key.get_slice("/", 1).to_int()
		var files := PackedStringArray()
		for index in banks.size():
			if band >= 0 and band != index:
				continue
			var clips: Array = banks[index]
			for clip_index in clips.size():
				if variant == 0 or clip_index == variant - 1:
					files.append(Review.Catalog.path(clips[clip_index]))
		result.append({"variant": variant if variant > 0 else null, "layer": LAYERS[band] if band >= 0 else null,
			"layer_title": DISTANCES[band] if band >= 0 else null, "comment": details[key], "resources": files})
	return result

static func _json(data: Dictionary) -> String:
	return JSON.stringify(data, "\t") + "\n"

static func _write(path_to_file: String, data: String) -> Error:
	var absolute := ProjectSettings.globalize_path(path_to_file)
	var err := DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	if err != OK:
		return err
	var temporary := absolute + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(data)
	file.flush()
	err = file.get_error()
	file.close()
	if err == OK:
		err = DirAccess.rename_absolute(temporary, absolute)
	if err != OK and FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	return err
