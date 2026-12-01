class_name AsterAudioReviewProfile
extends RefCounted

const Review = preload("res://scripts/audio_review_catalog.gd")
const DEFAULT_PATH := "user://audio-review/profile.json"
const STATUSES := ["Не проверено", "Принято", "Требует настройки", "Требует замены аудиоресурса"]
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
			if entries.has(id) and note is Dictionary and note.get("status", 0) is float and note.get("comment", "") is String:
				set_note(id, int(note.get("status", 0)), note.get("comment", ""))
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
	status = clampi(status, 0, STATUSES.size() - 1)
	if status == 0 and comment.is_empty():
		notes.erase(id)
	else:
		notes[id] = {"status": status, "comment": comment}

func status(id: StringName) -> int:
	return int(notes.get(id, {}).get("status", 0))

func comment(id: StringName) -> String:
	return notes.get(id, {}).get("comment", "")

func save() -> Error:
	return _write(path, _json({"version": 1, "overrides": overrides, "notes": notes}))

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
			"original": entry.parameters(), "modified": overrides.get(id, {})}
		rows.append(row)
		markdown.append_array(["## %s · %s" % [category, entry.label], "", "- Идентификатор `%s`" % id,
			"- Статус **%s**" % row.status, "- Ресурсы `%s`" % "`, `".join(assets),
			"- Исходные параметры `%s`" % JSON.stringify(row.original),
			"- Изменённые параметры `%s`" % JSON.stringify(row.modified), ""])
		for line: String in str(row.comment).split("\n"):
			if not str(row.comment).is_empty():
				markdown.append("> " + line)
		markdown.append("")
	var err := _write(stem + ".json", _json({"version": 1, "events": rows}))
	if err != OK:
		return err
	return _write(stem + ".md", "\n".join(markdown))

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
