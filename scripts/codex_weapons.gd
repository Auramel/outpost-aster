extends RefCounted

const Weapon = preload("res://scripts/weapon_tuning.gd")
const Products := Weapon.Products
const Ammo := preload("res://scripts/personal_ammo.gd")
const Kind = Weapon.Kind
const Path = AsterRifleTuning.Path
const Repair = AsterRepairTuning.Path

const TACTICS := {
	Kind.RIFLE: "Бейте короткими очередями по крыльям и суставам. Лягте, остановитесь и удерживайте ПКМ. Обе ножки должны встать на опору. На дистанции берите выше цели.",
	Kind.SNIPER: "Через оптику удобно целиться в открытые органы и крылья. Для упора лягте на ровную площадку, остановитесь и удерживайте ПКМ.",
	Kind.LAUNCHER: "Учитывайте отдачу и снижение ракеты. Если есть резерв, после пуска боец сам заряжает следующую ракету в ту же трубу спереди.",
	Kind.LMG: "Лягте, остановитесь и удерживайте ПКМ. Сошки убирают отдачу. Разброс и снижение пуль сохраняются. Отпустите ПКМ, чтобы сложить опоры.",
	Kind.SHOTGUN: "Сблизьтесь с целью, чтобы в неё попало больше дробин. Ствол подбрасывает один раз за выстрел. Автоматика выбрасывает одну гильзу. При перезарядке меняется коробчатый магазин.",
	Kind.KNIFE: "Режьте с размаха или колите остриём. На броне искры ярче. После удара отступайте из зоны атаки.",
	Kind.FRAG: "Бросайте в группу у ворот. Осколки расходятся веером тёплых искр. Повторное нажатие клавиши гранат меняет тип.",
	Kind.PULSE: "Бросайте %s ближе к бронированной цели. Радиус меньше, чем у %s. Зона поражения шире голубого кольца.",
}
static func entries(balance: AsterBalance, game: Node) -> Array:
	var result := []
	for kind: int in Kind.values():
		var key: StringName = Weapon.IDS[kind]
		var tuning: AsterTuning = game.player.weapons.tunings[kind] if game else make_tuning(key, balance)
		result.append({
			"key": key, "kind": kind, "title": Weapon.NAMES[kind], "role": Weapon.TITLES[kind],
			"summary": TACTICS[kind] % [Products.code(&"pulse"), Products.code(&"frag")] if kind == Kind.PULSE else TACTICS[kind], "tuning": tuning, "fields": [], "tab": -1,
			"details": _details(kind, balance),
		})
	result.append({
		"key": &"repair", "kind": -1, "title": Products.title(&"repair"), "role": Products.category(&"repair"),
		"summary": "Удерживайте бирюзовый луч на цели или оплаченной площадке. Синие лучи показывают, какие соседние объекты чинит модуль.",
		"tuning": game.player.repair_tuning if game else make_tuning(&"repair", balance), "tab": AsterTuningPanel.REPAIR_TAB,
		"fields": [["Ремонт, HP/с", 1.0], ["Дальность, м", 1.0], ["Площадной ремонт, м", 1.0]],
		"details": [
			["Сборка", "До %s БО за площадку" % AsterUI.count(balance.manual_construction_points)],
			["Ремонт", "1 БО за %s зачтённых HP" % AsterUI.amount(balance.repair_hp_per_point)],
			["Площадной ремонт", "До %d соседних целей по %s%% мощности" % [balance.area_repair_secondary_limit, AsterUI.amount(balance.area_repair_fraction * 100.0)]],
		],
	})
	for entry: Dictionary in result:
		entry.stats = stats(entry, entry.tuning, balance)
	return result

# Detached tuning for rank comparisons. No player equipment or upgrade timers are touched.
static func make_tuning(key: StringName, balance: AsterBalance) -> AsterTuning:
	if key == &"repair":
		var repair := AsterRepairTuning.new()
		repair.configure(balance, Repair.size())
		return repair
	if key == &"rifle":
		var rifle := AsterRifleTuning.new()
		rifle.setup(balance)
		return rifle
	return Weapon.new(balance, Weapon.IDS.find(key))

static func stats(entry: Dictionary, tuning: AsterTuning, balance: AsterBalance) -> Array:
	if entry.key == &"repair":
		var rate := tuning.stat(Repair.RATE)
		var radius := tuning.stat(Repair.AREA)
		return [
			["Ремонт", "%s HP/с" % AsterUI.amount(rate, 4)],
			["Восстановление руин", "%s HP/с" % AsterUI.amount(rate * balance.restoration_factor)],
			["Сборка", "%s ед./с" % AsterUI.amount(rate, 4)],
			["Дальность", "%s м" % AsterUI.amount(tuning.stat(Repair.RANGE), 3)],
			["Радиус модуля", "%s м" % AsterUI.amount(radius) if radius > 0 else "Не установлен"],
			["На соседнюю цель", "%s HP/с" % AsterUI.amount(rate * balance.area_repair_fraction) if radius > 0 else "—"],
		]
	var kind: int = entry.kind
	var blast := kind in [Kind.LAUNCHER, Kind.FRAG, Kind.PULSE]
	var damage := tuning.stat(Path.DAMAGE)
	var rows := []
	if kind == Kind.SHOTGUN:
		rows.append(["Дробин × урон", "%d × %s" % [Weapon.PELLETS, AsterUI.amount(damage)]])
		rows.append(["Весь заряд", "%s ед." % AsterUI.amount(Weapon.PELLETS * damage)])
	else:
		rows.append(["Урон в центре" if blast else "Урон", "%s ед." % AsterUI.amount(damage)])
	rows.append(["Бронепробитие", "%s ед." % AsterUI.amount(tuning.stat(Path.PENETRATION))])
	if blast:
		rows.append(["Радиус взрыва", "%s м" % AsterUI.amount(tuning.stat(Weapon.RADIUS), 3)])
	if kind in [Kind.FRAG, Kind.PULSE]:
		rows.append(["Скорость вдоль прицела", "%s м/с" % AsterUI.amount(Weapon.THROW_SPEED)])
		rows.append(["Добавка вверх", "%s м/с" % AsterUI.amount(Weapon.THROW_LIFT)])
		rows.append(["До броска", "%s с" % AsterUI.amount(Weapon.RELEASE_TIME)])
		rows.append(["Время броска", "%s с" % AsterUI.amount(Weapon.THROW_TIME)])
		rows.append(["Лимит", "%d шт." % Weapon.GRENADE_LIMIT])
		return rows
	var rate := tuning.stat(Path.RATE)
	rows.append(["Дальность", "%s м" % AsterUI.amount(tuning.stat(Path.RANGE), 3)])
	rows.append(["Темп механизма" if kind == Kind.LAUNCHER else "Темп", "%s %s" % [AsterUI.amount(rate, 3), "уд./с" if kind == Kind.KNIFE else "выстр./с"]])
	var shot_damage := damage * (Weapon.PELLETS if kind == Kind.SHOTGUN else 1)
	if kind == Kind.LAUNCHER:
		var cycle := maxf(1. / rate, Weapon.RELOAD[kind])
		rows.append(["Урон/с с перезарядкой", "%s ед." % AsterUI.amount(damage / cycle)])
	else:
		rows.append(["Урон/с до брони", "%s ед." % AsterUI.amount(rate * shot_damage)])
	if kind == Kind.KNIFE:
		return rows
	var speed: float = AsterBallistics.OPERATOR_SPEEDS[Weapon.IDS[kind]]
	rows.append(["Скорость снаряда", "%s м/с" % AsterUI.amount(speed)])
	rows.append(["Заряжено / резерв" if kind == Kind.LAUNCHER else "Магазин / резерв", "%s / %s" % [AsterUI.amount(tuning.stat(Path.MAGAZINE)), AsterUI.amount(tuning.stat(Path.RESERVE))]])
	rows.append(["Перезарядка", "%s с" % AsterUI.amount(balance.rifle_reload if kind == Kind.RIFLE else Weapon.RELOAD[kind])])
	var ammo := str(Ammo.NAMES[kind])
	rows.append(["Боеприпасы", ammo if tuning.enhanced else "Штатные"])
	if tuning.stat(Path.ACCURACY) > 0.0 or tuning.stat(Path.RECOIL) > 0.0:
		rows.append(["Разброс / отдача", "−%s %% / −%s %%" % [
			AsterUI.amount(tuning.stat(Path.ACCURACY) * 100.0), AsterUI.amount(tuning.stat(Path.RECOIL) * 100.0)]])
	return rows

static func _details(kind: int, balance: AsterBalance) -> Array:
	var price: int = Weapon.PRICES[kind]
	var rows := [["Выдача на складе", "%s БО" % AsterUI.count(price) if price else "Бесплатно"]]
	if kind == Kind.KNIFE:
		return [
			["Выдача", "Со старта, без улучшений"],
			["Достать мачете", AsterSettings.binding_name(&"knife")],
			["Режущий удар", AsterSettings.binding_name(&"fire")],
			["Колющий удар", AsterSettings.binding_name(&"aim")],
			["Боеприпасы", "Не требуются"],
		]
	if kind in [Kind.FRAG, Kind.PULSE]:
		rows[0][0] = "Докупка на складе"
		rows.append(["Со старта", "%d шт." % Weapon.STARTING_GRENADES])
		rows.append(["Достать или сменить тип", AsterSettings.binding_name(&"grenade")])
		rows.append(["Бросок", AsterSettings.binding_name(&"fire")])
		rows.append(["Подрыв", "При ударе или через %s с" % AsterUI.amount(Weapon.GRENADE_LIFE)])
	if kind == Kind.SNIPER:
		rows.append(["Поле зрения в оптике", "%s°" % AsterUI.amount(Weapon.SCOPE_FOV)])
	if kind == Kind.RIFLE:
		rows.append(["Коллиматор", "Штатный"])
	if kind <= Kind.SHOTGUN:
		rows.append(["Улучшение на матч", "%s · %s БО" % [Ammo.NAMES[kind], AsterUI.count(Ammo.PRICE)]])
		rows.append(["Эффект", Ammo.effect(kind)])
		var caliber := Weapon.caliber(kind)
		rows.append(["Ёмкость склада", "%s шт. без улучшений" % AsterUI.count(balance.supply_capacity[caliber])])
		rows.append(["Расчёт урона/с", "Попадание в центр после каждой перезарядки" if kind == Kind.LAUNCHER else "Все попадания подряд без перезарядки"])
	return rows
