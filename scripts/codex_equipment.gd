extends RefCounted

const Products := preload("res://scripts/products.gd")

const Operator = preload("res://scripts/operator_config.gd")
const Fleet = preload("res://scripts/codex_fleet.gd")
const FleetModels = preload("res://scripts/fleet_models.gd")
const Body = preload("res://scripts/operator_body.gd")
const HMG = preload("res://assets/art/models/canyon23/operator/hmg.glb")
const Perimeter := preload("res://scripts/perimeter.gd")
const Mine = preload("res://scripts/mine_model.gd")

static func entries(b: AsterBalance, game: Node) -> Array:
	var result := [
		{"key": &"operator", "tab": -1, "title": Products.ROWS.operator.role, "role": "Снаряжение",
		 "summary": "«Бархан» в пустынной расцветке. Тепловизор встроен в визор, фонарь на лбу. В бурю укройтесь под крышей, чтобы не терять здоровье.",
		 "stats": [["Здоровье", "%s HP" % AsterUI.amount(b.player_hp)], ["Броня", AsterUI.amount(b.player_armor)],
			["Урон бури в минуту", "%s HP" % AsterUI.amount(Operator.STORM_DPS * 60.)]],
		 "details": [["Тепловизор", AsterSettings.binding_name(&"thermal")],
			["Фонарь на шлеме", AsterSettings.binding_name(&"flashlight")],
			["Протереть визор", "%s / %s" % [AsterSettings.binding_name(&"wipe"), AsterSettings.binding_name(&"wipe_alt")]],
			["Жест «шака»", AsterSettings.binding_name(&"gesture")]]},
		{"key": &"hmg", "tab": -1, "title": Products.ROWS.hmg.role, "role": "Стационарная установка",
		 "summary": "Крайние установки обслуживает гарнизон. Можно сменить стрелка. Курьер доставляет патроны %s. Клавиша %s меняет ленту. Выведенный из строя пулемёт чинят оператор, КСМ и игрок." % [Products.code(&"thresher"), AsterSettings.binding_name(&"reload")],
		 "stats": [["Урон", AsterUI.amount(Operator.HMG_DAMAGE)], ["Пробитие", AsterUI.amount(Operator.HMG_PENETRATION)],
			["Темп, выстр./с", AsterUI.amount(Operator.HMG_RATE)], ["Дальность", "%d м" % Operator.HMG_RANGE]],
		 "details": [["Лента / резерв", "%d / %s" % [Operator.HMG_CAPACITY, AsterUI.count(Operator.HMG_RESERVE)]], ["Перезарядка", "%s с" % AsterUI.amount(Operator.HMG_RELOAD)],
			["Коллиматор", Operator.HMG_OPTIC], ["Установок", str(Operator.HMG_SOCKETS.size())],
			["Тепловизор", "%s · общий со шлемом" % AsterSettings.binding_name(&"thermal")],
			["Попадание", "Крест в центре коллиматора"],
			["На посту гарнизона", "%s HP · броня %s" % [AsterUI.amount(AsterTurret.base_health(b, AsterTurretTuning.Type.THRESHER)), AsterUI.amount(b.turret_armor)]]]},
		{"key": &"mine", "tab": -1, "title": Products.ROWS.mine.role, "role": "Полевая оборона",
		 "summary": "На карте во вкладке «Оборона» выберите «Заминировать периметр». КСМ устанавливают мины по одной. Оплачиваются только недостающие заряды. Срабатывают на наземных жуков.",
		 "stats": [["Урон в центре", AsterUI.amount(b.mine_damage)], ["Пробитие", AsterUI.amount(b.mine_penetration)],
			["Радиус поражения", "%s м" % AsterUI.amount(b.mine_radius)]],
		 "details": [["Цена за мину", AsterUI.count(Perimeter.PRICE)], ["Линий", str(Perimeter.ROWS)],
			["Максимум мин", str(Perimeter.COLUMNS * Perimeter.ROWS)], ["Монтаж", "%s с" % AsterUI.amount(Perimeter.INSTALL_TIME)]]}]
	result.append_array(Fleet.entries(b, game))
	for entry: Dictionary in result:
		entry.equipment = true
	return result

static func specimen(key: StringName, ranks: Array) -> Node3D:
	var root := Node3D.new()
	match key:
		&"operator": Body.preview(root)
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
