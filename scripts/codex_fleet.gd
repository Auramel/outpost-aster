extends RefCounted

const Products := preload("res://scripts/products.gd")

const Config := preload("res://scripts/fleet_config.gd")
const Models := preload("res://scripts/fleet_models.gd")

static func entries(b: AsterBalance, game: Node = null) -> Array:
	return [
		{
			"key": &"ksm", "tab": Models.Kind.KSM, "title": Products.ROWS.ksm.role, "role": "Ремонт и восстановление",
			"summary": "Восстанавливает стены и разрушенные турели, чинит повреждённые узлы. В свободное время доставляет и устанавливает МП-10 по приказу с карты.",
			"tuning": game.engineering.robot_tuning if game else AsterEngineeringTuning.new(b),
			"fields": [["Скорость, м/с", 1.0], ["Ремонт, ед./с", 1.0], ["Прочность", 1.0], ["Броня", 1.0]],
			"details": [["Парк на старте", str(b.engineer_initial_count)], ["Предел парка", str(b.engineer_limit)],
				["Сборка без скидки", AsterUI.count(b.engineer_price)]]
		},
		{
			"key": &"loader", "tab": Models.Kind.LOADER, "title": Products.ROWS.loader.role, "role": "Подвоз боеприпасов к орудиям",
			"summary": "Забирает кассету с верхней палубы склада. В первую очередь пополняет самые пустые орудия.",
			"tuning": game.drone_tuning if game else AsterDroneTuning.new(b),
			"fields": [["Патроны %s" % Products.code(&"thresher"), 1.0], ["Скорость, м/с", 1.0], ["Ускорение зарядки, %", 100.0],
				["Прочность", 1.0], ["Броня", 1.0]],
			"details": [["Парк на старте", str(b.drone_initial_count)], ["Предел парка", str(b.drone_limit)],
				["Сборка без скидки", AsterUI.count(b.drone_price)]]
		},
		{
			"key": &"scout", "tab": Models.Kind.SCOUT, "title": Products.ROWS.scout.role, "role": "Воздушное наблюдение",
			"summary": "Назначьте точку на тактической карте. В потоке выберите жука, чтобы увидеть его состояние и прогноз движения.",
			"fields": [],
			"details": [["Покупка", AsterUI.count(Config.PRICE)], ["Патруль", "Радиус %d м · %d м/с" % [Config.PATROL_RADIUS, Config.PATROL_SPEED]],
				["Запас полёта", AsterUI.timer(Config.PATROL_TIME)], ["Дозаправка", AsterUI.timer(Config.REFUEL_TIME)],
				["Увеличение", "×%s–×%d" % [AsterUI.amount(Config.MIN_ZOOM), Config.MAX_ZOOM]]]
		},
		{
			"key": &"orbital_courier", "tab": Models.Kind.ORBITAL, "title": Products.ROWS.orbital_courier.role, "role": "Снабжение склада с орбиты",
			"summary": "Обслуживает очередь склада. Боеприпасы поступают в запас после выгрузки. При буре рейс приостанавливается.",
			"tuning": game.warehouse.transport if game else AsterOrbitalTuning.new(b),
			"fields": [["Груз, мест", 1.0], ["Полёт, с", 1.0], ["Разгрузка, с", 1.0]],
			"details": [["Возврат на корабль", AsterUI.timer(b.orbital_return_time)]]
		},
	]
