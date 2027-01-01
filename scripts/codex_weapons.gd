extends RefCounted

const Weapon = preload("res://scripts/weapon_tuning.gd")
const Products := Weapon.Products
const Ammo := preload("res://scripts/personal_ammo.gd")
const Kind = Weapon.Kind
const Path = AsterRifleTuning.Path
const Repair = AsterRepairTuning.Path

const TACTICS := {
	Kind.RIFLE: "Совместите красную точку с целью. Бейте короткими очередями по крыльям и суставам.",
	Kind.SNIPER: "Один выстрел за нажатие. После полного цикла нажмите снова. Для упора лягте на ровную площадку и удерживайте ПКМ.",
	Kind.LAUNCHER: "Цельтесь по верху мушки с поправкой на снижение ракеты. Если есть резерв, боец вставит ракету в ту же трубу спереди.",
	Kind.LMG: "В оптике 2× цельтесь по шеврону. У края или лёжа нажмите ПКМ для установки сошек. Можно отпустить ПКМ и сменить ленту. Шаг снимает пулемёт с упора.",
	Kind.SHOTGUN: "Вблизи в цель попадает больше дробин. Для серии удерживайте огонь. Бейте по мягким участкам — броня гасит урон каждой дробины отдельно. При перезарядке меняется коробчатый магазин.",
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
		"summary": "Удерживайте бирюзовый луч на повреждённой цели. Синие лучи показывают, какие соседние объекты чинит модуль.",
		"tuning": game.player.repair_tuning if game else make_tuning(&"repair", balance), "tab": AsterTuningPanel.REPAIR_TAB,
		"fields": [["Ремонт, HP/с", 1.0], ["Дальность, м", 1.0], ["Площадной ремонт, м", 1.0]],
		"details": [
			["За ремонт %s зачтённых HP" % AsterUI.amount(balance.repair_hp_per_point), "+1"],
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
	if kind == Kind.LMG:
		rows.append(["Смена непустого короба", "%s с" % AsterUI.amount(Weapon.reload_duration(kind, balance, true))])
		rows.append(["Смена пустого короба", "%s с" % AsterUI.amount(Weapon.reload_duration(kind, balance))])
	else:
		rows.append(["Перезарядка", "%s с" % AsterUI.amount(Weapon.reload_duration(kind, balance))])
	var ammo := str(Ammo.NAMES[kind])
	rows.append(["Боеприпасы", ammo if tuning.enhanced else "Штатные"])
	if tuning.stat(Path.ACCURACY) > 0.0 or tuning.stat(Path.RECOIL) > 0.0:
		rows.append(["Разброс / отдача", "−%s %% / −%s %%" % [
			AsterUI.amount(tuning.stat(Path.ACCURACY) * 100.0), AsterUI.amount(tuning.stat(Path.RECOIL) * 100.0)]])
	return rows

static func _details(kind: int, balance: AsterBalance) -> Array:
	var price: int = Weapon.PRICES[kind]
	var rows := [["Выдача на складе", AsterUI.count(price)]]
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
		rows.append(["Увеличение", "%s×" % AsterUI.amount(Weapon.SNIPER_POWER)])
	if kind == Kind.RIFLE:
		rows.append(["Коллиматор", "Штатный"])
	if kind <= Kind.SHOTGUN:
		rows.append(["Улучшение на матч", "%s · %s" % [Ammo.NAMES[kind], AsterUI.count(Ammo.PRICE)]])
		rows.append(["Эффект", Ammo.effect(kind)])
		var caliber := Weapon.caliber(kind)
		rows.append(["Ёмкость склада", "%s шт. без улучшений" % AsterUI.count(balance.supply_capacity[caliber])])
		rows.append(["Расчёт урона/с", "Попадание в центр после каждой перезарядки" if kind == Kind.LAUNCHER else "Все попадания подряд без перезарядки"])
	return rows
