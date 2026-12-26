extends RefCounted

const Products := preload("res://scripts/products.gd")

const Operator = preload("res://scripts/operator_config.gd")
const Fleet = preload("res://scripts/codex_fleet.gd")
const FleetModels = preload("res://scripts/fleet_models.gd")
const Body = preload("res://scripts/operator_body.gd")
const HMG = preload("res://assets/art/models/canyon23/operator/hmg.glb")
const Perimeter := preload("res://scripts/perimeter.gd")
const Mine = preload("res://scripts/mine_model.gd")

static func outfit(b: AsterBalance) -> AsterPlayerTuning:
	var t := AsterPlayerTuning.new()
	t.configure(b, AsterPlayerTuning.Path.size())
	return t

static func entries(b: AsterBalance, game: Node) -> Array:
	var result := [
		{"key": &"operator", "tab": 6, "title": Products.ROWS.operator.role, "role": "Снаряжение",
		 "summary": "Пять рангов брони. Аптечка и тепловизор ставятся отдельно. В бурю нужны крыша или гермокомплект. Визор — %s / %s, жест — %s." % [AsterSettings.binding_name(&"wipe"), AsterSettings.binding_name(&"wipe_alt"), AsterSettings.binding_name(&"gesture")],
		 "tuning": game.player.operator_tuning if game else outfit(b),
		 "fields": [["Здоровье, HP", 1.], ["Броня", 1.], ["Тепловизор", 1.], ["Герметизация", 1.]],
		 "details": [["Урон бури в секунду", AsterUI.amount(Operator.STORM_DAMAGE / Operator.STORM_TICK)],
			["Герметизация", "%s БО · %s с" % [AsterUI.count(Operator.STORM_PRICE), AsterUI.amount(Operator.STORM_TIME)]]]},
		{"key": &"hmg", "tab": -1, "title": Products.ROWS.hmg.role, "role": "Стационарная установка",
		 "summary": "Займите свободную установку на галерее или палубе дронов. Пулемёт заряжен. Курьер пополняет резерв патронами %s. Клавиша %s меняет ленту." % [Products.code(&"thresher"), AsterSettings.binding_name(&"reload")],
		 "stats": [["Урон", AsterUI.amount(Operator.HMG_DAMAGE)], ["Пробитие", AsterUI.amount(Operator.HMG_PENETRATION)],
			["Темп, выстр./с", AsterUI.amount(Operator.HMG_RATE)], ["Дальность", "%d м" % Operator.HMG_RANGE]],
		 "details": [["Лента / резерв", "%d / %s" % [Operator.HMG_CAPACITY, AsterUI.count(Operator.HMG_RESERVE)]], ["Перезарядка", "%s с" % AsterUI.amount(Operator.HMG_RELOAD)],
			["Коллиматор", Operator.HMG_OPTIC], ["Установок", str(Operator.HMG_SOCKETS.size())],
			["Тепловизор", "%s · общий со шлемом" % AsterSettings.binding_name(&"thermal")],
			["Попадание", "Крест в центре коллиматора"]]},
		{"key": &"mine", "tab": -1, "title": Products.ROWS.mine.role, "role": "Полевая оборона",
		 "summary": "На карте во вкладке «Оборона» выберите «Заминировать периметр». КСМ устанавливают мины по одной. Оплачиваются только недостающие заряды. Срабатывают на наземных жуков.",
		 "stats": [["Урон в центре", AsterUI.amount(b.mine_damage)], ["Пробитие", AsterUI.amount(b.mine_penetration)],
			["Радиус поражения", "%s м" % AsterUI.amount(b.mine_radius)]],
		 "details": [["Цена за мину", "%s БО" % AsterUI.count(Perimeter.PRICE)], ["Линий", str(Perimeter.ROWS)],
			["Максимум мин", str(Perimeter.COLUMNS * Perimeter.ROWS)], ["Монтаж", "%s с" % AsterUI.amount(Perimeter.INSTALL_TIME)]]}]
	result.append_array(Fleet.entries(b, game))
	for entry: Dictionary in result:
		entry.equipment = true
	return result

static func specimen(key: StringName, ranks: Array) -> Node3D:
	var root := Node3D.new()
	match key:
		&"operator": Body.preview(root, ranks[AsterPlayerTuning.Path.ARMOR], ranks[AsterPlayerTuning.Path.STORM] > 0,
			ranks[AsterPlayerTuning.Path.HEALTH], ranks[AsterPlayerTuning.Path.THERMAL] > 0)
		&"hmg":
			var gun := HMG.instantiate() as Node3D
			root.add_child(gun)
			preload("res://scripts/battery_marks.gd").mount(gun, "hmg")
		&"mine":
			var charge := MeshInstance3D.new()
			charge.mesh = Mine.build()
			root.add_child(charge)
		_: FleetModels.build(root, FleetModels.KEYS.find(String(key)), ranks)
	return root
