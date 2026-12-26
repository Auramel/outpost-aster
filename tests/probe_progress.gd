extends CanvasLayer

# Diagnostic fast-forward only. The 3D viewport stays unchanged. Never draw
# this layer in warm-up frames or in the timed combat window.
var _text := Label.new()
var _bar := ProgressBar.new()
var _next := 0
var _start := 0.
var _finish := 0.
var _begin := 0
var _title := ""

func begin(window: Window, first: float, last: float, title: String) -> void:
	layer = 110
	window.add_child(self)
	var background := ColorRect.new()
	background.color = Color("#10181e")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override(&"separation", 20)
	center.add_child(stack)
	var caption := Label.new()
	caption.text = "ФОРПОСТ АСТЕР     /     ПРОВЕРКА ПРОИЗВОДИТЕЛЬНОСТИ"
	caption.add_theme_font_size_override(&"font_size", 24)
	caption.modulate = Color("#91cfc2")
	stack.add_child(caption)
	_text.add_theme_font_size_override(&"font_size", 33)
	stack.add_child(_text)
	_bar.custom_minimum_size = Vector2(940,14)
	_bar.show_percentage = false
	stack.add_child(_bar)
	var note := Label.new()
	note.text = "Идёт расчёт боя. 3D-изображение вернётся перед замером."
	note.add_theme_font_size_override(&"font_size", 23)
	note.modulate = Color("#c1cbd2")
	stack.add_child(note)
	_start = first
	_finish = last
	_title = title
	_begin = Time.get_ticks_msec()

func refresh(clock: float) -> void:
	var now := Time.get_ticks_msec()
	if now < _next:
		return
	_next = now + 800
	_bar.value = 100. * inverse_lerp(_start, _finish, clock)
	_text.text = "%s    ·    %.1f / %.0f с    ·    %d%%" % [_title, clock, _finish, floori(_bar.value)]
	DisplayServer.window_set_title("Форпост Астер  ·  %s  ·  %d%%  ·  %d с" % [_title, floori(_bar.value), int((now - _begin) * .001)])
	RenderingServer.force_draw(true)
	print("ASTER ADVANCE ", clock, " / ", _finish)
	if OS.has_feature("release") and "--probe-watch" in OS.get_cmdline_user_args():
		var marker := OS.get_executable_path().get_base_dir().get_base_dir().get_base_dir().get_base_dir().path_join("progress.txt")
		var file := FileAccess.open(marker, FileAccess.WRITE)
		if file:
			file.store_line(_text.text)
			file.close()
