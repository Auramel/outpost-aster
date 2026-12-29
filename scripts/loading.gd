extends Control

const MAIN_MENU := "res://scenes/main_menu.tscn"
const MINIMUM_TIME := 0.45
const SCENE_SCRIPTS := {
	MAIN_MENU: "res://scripts/menu_orbit.gd",
	"res://scenes/outpost.tscn": "res://scripts/game.gd",
}

@export_file("*.tscn") var target_scene := MAIN_MENU

@onready var _status: Label = $Center/Content/Status
@onready var _progress: ProgressBar = $Center/Content/Progress
@onready var _actions: HBoxContainer = $Center/Content/Actions
@onready var _retry: Button = $Center/Content/Actions/Retry
@onready var _back: Button = $Center/Content/Actions/Back
var _elapsed := 0.0
var _scene_script: Script
var _pending := false

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if target_scene == MAIN_MENU and ("--swarm-battle" in args or "--hybrid-battle" in args or "--hq14-battle" in args):
		set_process(false)
		hide()
		add_child(load("res://scripts/swarm_battle.gd").new())
		return
	if target_scene == MAIN_MENU and ("--swarm-march" in args or "--hq14-march" in args):
		set_process(false)
		hide()
		add_child(load("res://scripts/swarm_march.gd").new())
		return
	AsterEffects.prepare_fire()
	set_process(false)
	if target_scene == MAIN_MENU:
		AsterSettings.load_from_disk()
		if not OS.get_cmdline_user_args().has("--automated"):
			await AsterSettings.apply_display(get_window())
	_back.text = "Выход" if target_scene == MAIN_MENU else "Главное меню"
	_back.pressed.connect(_leave)
	_retry.pressed.connect(_load)
	_load()

func _load() -> void:
	_elapsed = 0.0
	_status.text = "Загрузка"
	_progress.show()
	_actions.hide()
	# Godot 4.7.2 leaks nested preloads when these scripts first load on a worker.
	# Keep the script on the main thread until the background scene owns it.
	if SCENE_SCRIPTS.has(target_scene):
		await get_tree().process_frame
		if not is_inside_tree():
			return
		_scene_script = load(SCENE_SCRIPTS[target_scene])
		if _scene_script == null:
			_show_error()
			return
	if ResourceLoader.load_threaded_request(target_scene) != OK:
		_show_error()
		return
	_pending = true
	set_process(true)

func _process(delta: float) -> void:
	_elapsed += delta
	match ResourceLoader.load_threaded_get_status(target_scene):
		ResourceLoader.THREAD_LOAD_LOADED:
			if _elapsed < MINIMUM_TIME:
				return
			set_process(false)
			_pending = false
			var scene := ResourceLoader.load_threaded_get(target_scene) as PackedScene
			if scene == null or get_tree().change_scene_to_packed(scene) != OK:
				_show_error()
		ResourceLoader.THREAD_LOAD_FAILED:
			ResourceLoader.load_threaded_get(target_scene)
			_show_error()
		ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_show_error()

func _show_error() -> void:
	_pending = false
	set_process(false)
	_status.text = "Не удалось загрузить меню" if target_scene == MAIN_MENU else "Не удалось загрузить форпост"
	_progress.hide()
	_actions.show()
	_retry.grab_focus()

func _exit_tree() -> void:
	if _pending:
		ResourceLoader.load_threaded_get(target_scene)

func _leave() -> void:
	if target_scene == MAIN_MENU:
		get_tree().quit()
	else:
		get_tree().change_scene_to_file(MAIN_MENU)
