extends SceneTree

# Check the actual command console in the two supported reference layouts.
const GAME := preload("res://scenes/outpost.tscn")
const PAGE := AsterTuningPanel.Page.COMMANDER
const KIND := AsterTurretTuning.Type.DREADNOUGHT
const SHELL := AsterSupply.Ammo.DREADNOUGHT

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var size := Vector2i(1920,1080) if "--hd" in OS.get_cmdline_user_args() else Vector2i(3440,1440)
	# Let Cocoa finish opening its initial fullscreen Space before resizing it.
	await create_timer(.65).timeout
	await AsterDisplay.apply(root, AsterDisplay.Mode.WINDOWED if size.x == 1920 else AsterDisplay.Mode.BORDERLESS, size)
	await create_timer(.35).timeout
	var game: Node = GAME.instantiate()
	root.add_child(game)
	await physics_frame
	var station: Node3D = game.terminals[PAGE]
	var spot := station.global_position + station.global_basis.z * 1.85
	spot.y = AsterCommandLift.FLOOR_Y + .08
	game.player.global_position = spot
	game.player.velocity = Vector3.ZERO
	for tick in 6:
		await physics_frame
	game.set_tuning(true, PAGE)
	var panel: AsterCommandPanel = game.hud._command_panel
	var ok: bool = game.commander_open() and panel.visible and root.size == size
	ok = ok and panel.current_tab == AsterCommandPanel.Tab.STATUS and not panel._map.is_visible_in_tree()
	panel.select_status(AsterCommandPanel.Status.TURRETS)
	var scroller: ScrollContainer = panel._status_pages[AsterCommandPanel.Status.TURRETS]
	for frame in 4:
		await process_frame
	scroller.scroll_vertical = 100000
	await process_frame
	var gate_guns: AsterDataTable = panel._turrets[AsterTurretTuning.Type.STINGER]
	ok = ok and gate_guns._rows.size() == 4 and _fits(gate_guns, scroller)
	for i in gate_guns._rows.size():
		ok = ok and gate_guns._rows[i].get_child(0).text.to_int() == i + 1
	var table: AsterDataTable = panel._turrets[KIND]
	ok = ok and table.is_visible_in_tree() and table._rows.size() == 2 and _fits(table, scroller)
	for row in table._rows:
		ok = ok and row.get_child(0).text.is_valid_int()
	var installed: AsterTurretSite = game.get_node("DREADNOUGHT_01")
	installed.begin()
	installed.repair(game.balance.construction_work[KIND])
	panel._refresh_turrets()
	ok = ok and table._rows[0].get_child(3).text.replace(" ", "") == "6/6" and table._rows[1].get_child(3).text == "—"
	panel.select_tab(AsterCommandPanel.Tab.STOCK)
	for frame in 4:
		await process_frame
	var stock: AsterDataTable = panel._stock._inventory
	var cell: Label = stock._rows[SHELL].get_child(6)
	ok = ok and stock.is_visible_in_tree() and _fits(stock, panel._stock_page) and not cell.text.contains("резерв")
	game.set_tuning(false)
	ok = ok and not panel.visible
	print("ASTER T5 UI ",root.size," positions=",table._rows.size()," shipment=",cell.text," ok=",ok)
	var failures := await preload("res://tests/match_teardown.gd").finish(self, game)
	quit(0 if ok and failures == 0 else 1)

func _fits(table: Control, scroller: ScrollContainer) -> bool:
	return scroller.get_global_rect().grow(1.0).encloses(table.get_global_rect())
