extends SceneTree
# --headless --fixed-fps 60 --script tests/hud_layout.gd -- --automated --settings-file PATH

const Kind = preload("res://scripts/weapon_tuning.gd").Kind
var hud: AsterHUD
var player: AsterPlayer
var vitals: Rect2
var ammo: Rect2
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args:
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-hud-%d.cfg" % OS.get_process_id())
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file") + 1]
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	var game: Node = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	hud = game.hud
	player = game.player
	# Keep the action clocks fixed while the containers finish resizing.
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player.set_physics_process(false)
	for resolution: Vector2i in [Vector2i(1920,1080), Vector2i(3440,1440), Vector2i(1920,1080)]:
		root.content_scale_size = resolution
		root.size = resolution
		await _exercise()
		await _corners(game)
	# The normal stretch mode uses a 1080-unit canvas at 21:9.
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.content_scale_size = Vector2i(1920,1080)
	root.size = Vector2i(3440,1440)
	for frame in 5:
		await process_frame
	var expanded := hud.get_global_rect()
	_check(absf(expanded.size.x - 2580.) <= 1. and absf(expanded.size.y - 1080.) <= 1., "expanded display")
	_check_edges(expanded, 18.)
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("ASTER HUD checks=", checks, " failures=", failures)
	quit(int(failures > 0))

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", root.content_scale_size, " ", label)

func _check_edges(screen: Rect2, gap: float) -> void:
	var left := hud._vitals_panel.get_global_rect()
	var right := hud._ammo_panel.get_global_rect()
	var score := hud._points.get_global_rect()
	var feed := hud._kill_feed.get_global_rect()
	_check(score.position.is_equal_approx(screen.position + Vector2.ONE * gap), "top left margin")
	_check(is_equal_approx(feed.end.x, screen.end.x - gap) and is_equal_approx(feed.position.y, screen.position.y + gap), "top right margin")
	_check(is_equal_approx(left.position.x, score.position.x) and is_equal_approx(left.end.y, screen.end.y - gap), "bottom left margin")
	_check(right.end.is_equal_approx(screen.end - Vector2.ONE * gap), "bottom right margin")

func _layout(state: String, baseline := false) -> void:
	hud._update()
	for frame in 4:
		await process_frame
	var screen := Rect2(Vector2.ZERO, Vector2(root.content_scale_size))
	var left := hud._vitals_panel.get_global_rect()
	var right := hud._ammo_panel.get_global_rect()
	_check(hud.get_global_rect().is_equal_approx(screen), state + " actual viewport")
	_check(hud._vitals_panel.is_visible_in_tree() and left.has_area() and screen.encloses(left), state + " vitals bounds")
	_check(hud._ammo_panel.is_visible_in_tree() and right.has_area() and screen.encloses(right), state + " ammo bounds")
	_check(not left.intersects(right) and left.end.x < right.position.x and minf(left.position.y,right.position.y) > screen.size.y * .5, state + " lower corners")
	if baseline:
		_check_edges(screen, 24. if screen.size.y == 1440. else 18.)
		vitals = left
		ammo = right
		print("HUD ", root.content_scale_size, " vitals=", vitals, " ammo=", ammo)
	else:
		_check(left.is_equal_approx(vitals) and right.is_equal_approx(ammo), state + " stable panels")
	if player.tool == 1:
		var mag := hud._rifle.get_global_rect()
		var spare := hud._reserve.get_global_rect()
		_check(hud._rifle.is_visible_in_tree() and hud._reserve.is_visible_in_tree() and mag.has_area() and spare.has_area()
			and right.encloses(mag) and right.encloses(spare) and not mag.intersects(spare), state + " separate counters")
		_check(hud._rifle.text.is_valid_int() and hud._rifle.text.to_int() == player.magazine
			and hud._reserve.text.is_valid_int() and hud._reserve.text.to_int() == player.reserve, state + " magazine and reserve")
		_check(mag.end.y <= hud._ammo_bar.global_position.y and hud._weapon.get_global_rect().end.y < mag.get_center().y, state + " clear of ammo gauge")
		_check(hud._rifle.get_theme_font_size(&"font_size") > hud._reserve.get_theme_font_size(&"font_size"), state + " magazine first")

func _progress(expected: float, state: String) -> void:
	var bar := hud._reload_bar
	_check(bar.is_visible_in_tree() and bar.get_global_rect().has_area() and bar.min_value == 0.
		and bar.max_value == 1. and absf(bar.value - expected) < .001, state + " progress")

func _exercise() -> void:
	player.weather.reset()
	if player.weapons.primary != Kind.RIFLE:
		player.weapons.issue(Kind.RIFLE)
	player.magazine = 3
	player.reserve = 117
	await _layout("rifle", true)
	_check(hud._health.get_global_rect().end.y <= hud._health_bar.global_position.y, "health clear of bar after resize")
	_check(not hud._weather.is_visible_in_tree() and not hud._reload_bar.is_visible_in_tree(), "clear and ready")
	_check(hud._rifle.get_theme_color(&"font_color") == AsterHUD.AMBER, "three rounds warning")
	_check(hud._ammo_bar.is_visible_in_tree() and is_equal_approx(hud._ammo_bar.ratio, 3. / player.magazine_capacity()), "magazine fraction")
	player.weather.tick(player, 0., true)
	await _layout("storm")
	_check(hud._weather.is_visible_in_tree() and "БУРЯ" in hud._weather.text, "storm shown")
	_check(hud._weather.get_global_rect().end.y <= vitals.position.y, "storm leaves health clear")
	player.fault.severity = 2
	player.reload_rifle()
	player.fault.advance(player.fault.duration * .75)
	await _layout("jam")
	_progress(.75, "jam")
	player.fault.advance(player.fault.duration)
	player.magazine = 0
	await _layout("empty")
	_check(hud._rifle.get_theme_color(&"font_color") == AsterHUD.DANGER and hud._ammo_bar.ratio == 0., "empty magazine")
	player.reload_rifle()
	player.reload_left *= .75
	await _layout("reload")
	_progress(.25, "reload")
	player.set_tool(AsterPlayer.KNIFE_SLOT)
	await _layout("knife")
	_check(player.tool == AsterPlayer.KNIFE_SLOT and not hud._rifle.is_visible_in_tree() and not hud._reserve.is_visible_in_tree()
		and not hud._ammo_bar.is_visible_in_tree() and not hud._reload_bar.is_visible_in_tree(), "knife clears ammunition and progress")
	player.weapons.issue(Kind.LAUNCHER)
	await _layout("launcher")
	_check(player.weapons.primary == Kind.LAUNCHER and player.magazine == 1 and hud._ammo_bar.ratio == 1.
		and hud._rifle.get_theme_color(&"font_color") == AsterHUD.INK, "full single-shot launcher")

func _corners(game: Node) -> void:
	var running := hud.is_processing()
	var balance: int = game.combat_points
	var diagnostics := hud._fps.visible
	hud.set_process(false)
	hud._update_feed(AsterHUD.NOTICE_TIME)
	game.combat_points = 0
	hud._fps.show()
	await _top_layout(0,0)
	game.combat_points = 12345678
	hud.report_kill(15,0,AsterBug.Kind.GROUND,player)
	await _top_layout(1,game.combat_points)
	var first := hud._kill_rows[0]
	_check(first.personal and first.text == "Игрок → Потрошитель", "player attribution")
	var turret: AsterTurret = game.turrets[0]
	for i in 4:
		hud.report_kill(15,0,AsterBug.Kind.GROUND,turret)
	await _top_layout(5,game.combat_points)
	_check(hud._kill_rows[4] == first, "first entry moves down")
	var latest := hud._kill_rows[0]
	_check(not latest.personal and latest.text == "Т-1 / 1 Молотилка → Потрошитель", "turret attribution")
	# The sixth event replaces the oldest player row. A recycled row must lose its accent.
	hud._update_feed(AsterHUD.NOTICE_FADE)
	hud.report_kill(15,0,AsterBug.Kind.STORMCALLER,turret)
	await _top_layout(5,game.combat_points)
	_check(hud._kill_rows[0] == first and not first.personal and first.text.ends_with("→ Буревестник"), "row reused with fresh content")
	var full := first.modulate.a
	hud._update_feed(AsterHUD.NOTICE_TIME - AsterHUD.NOTICE_FADE * .5)
	await _top_layout(1,game.combat_points)
	_check(first.left > 0. and first.modulate.a > 0. and first.modulate.a < full, "newest entry fades after the others expire")
	hud._update_feed(AsterHUD.NOTICE_FADE)
	await _top_layout(0,game.combat_points)
	game.combat_points = balance
	hud._fps.visible = diagnostics
	hud._update()
	hud.set_process(running)

func _top_layout(count: int, points: int) -> void:
	hud._update()
	hud._update_feed(0.)
	for frame in 4:
		await process_frame
	var screen := hud.get_global_rect()
	var left := hud._points.get_global_rect()
	var stats := hud._fps.get_global_rect()
	var center := screen.get_center().x
	var caption: Label = hud._points._unit
	_check(caption.text == "Очки" and caption.is_visible_in_tree() and left.encloses(caption.get_global_rect())
		and caption.get_global_rect().end.x < hud._score.get_global_rect().position.x, "single caption before the balance")
	_check(hud._score.text == AsterUI.count(points) and hud._score.is_visible_in_tree()
		and left.encloses(hud._score.get_global_rect()), "Balance fits %d" % points)
	_check(screen.encloses(left) and absf(left.position.x - vitals.position.x) <= 1.
		and left.end.x < center and left.end.y <= stats.position.y, "Balance aligned and clear of F4")
	_check(hud._fps.is_visible_in_tree() and stats.has_area() and screen.encloses(stats)
		and stats.end.x < center and stats.end.y < vitals.position.y, "F4 fits below the balance")
	_check(hud._kill_rows.size() == AsterHUD.KILL_FEED_LIMIT and hud._kill_feed.is_visible_in_tree() == (count > 0), "feed visibility and pool")
	var bottom := screen.position.y
	var seen := 0
	for row in hud._kill_rows:
		if not row.is_visible_in_tree():
			continue
		var bounds := row.get_global_rect()
		_check(bounds.has_area() and screen.encloses(bounds) and bounds.position.x > center
			and absf(bounds.end.x - ammo.end.x) <= 1. and bounds.end.y < ammo.position.y, "right edge and clear centre")
		_check(bounds.position.y >= bottom and row.get_index() == seen, "newest first without overlap")
		bottom = bounds.end.y
		seen += 1
	_check(seen == count, "visible kills %d" % count)
