extends RefCounted

const Weapon = preload("res://scripts/weapon_tuning.gd")
const Kind = Weapon.Kind
const Path = AsterRifleTuning.Path
const Repair = AsterRepairTuning.Path

const TACTICS := {
	Kind.RIFLE: "Бейте короткими очередями по крыльям и суставам. Раскалённый срез виден после длинной очереди. Темп огня сохраняется.",
	Kind.SNIPER: "Холодную вспышку видно при стрельбе от бедра. Через оптику удобно целиться в открытые органы и крылья.",
	Kind.LAUNCHER: "Стреляйте с плеча в центр группы. По нагретым срезам видно, какие трубы недавно стреляли. При перезарядке меняется вся кассета.",
	Kind.LMG: "Перекройте огнём узкий проход. Ствол раскаляется в длинной очереди. Следите за остатком в коробе и перезаряжайтесь между волнами.",
	Kind.SHOTGUN: "Сблизьтесь с целью, чтобы в неё попало больше дробин. У каждой свой след. Гильза вылетает при движении цевья.",
	Kind.KNIFE: "Режьте с размаха или колите остриём. На броне искры ярче. После удара отступайте из зоны атаки.",
	Kind.FRAG: "Бросайте в группу у ворот. Осколки расходятся веером тёплых искр. Быстрый бросок расходует сначала F-3, затем P-8.",
	Kind.PULSE: "Бросайте P-8 ближе к бронированной цели. Радиус меньше, чем у F-3. Зона поражения шире голубого кольца.",
}
const FIELDS := [
	["Темп, выстр./с", 1.0], ["Урон, ед.", 1.0], ["Снижение разброса, %", 100.0],
	["Снижение отдачи, %", 100.0], ["Бронепробитие, ед.", 1.0], ["Магазин, шт.", 1.0],
	["Резерв, шт.", 1.0], ["Дальность, м", 1.0], ["Радиус взрыва, м", 1.0],
]

static func entries(balance: AsterBalance, game: Node) -> Array:
	var result := []
	for kind: int in Kind.values():
		var key: StringName = Weapon.IDS[kind]
		var tuning: AsterTuning = game.player.weapons.tunings[kind] if game else make_tuning(key, balance)
		var fields := FIELDS.slice(0, tuning.path_count())
		if kind == Kind.SHOTGUN:
			fields[Path.DAMAGE] = ["Урон дробины, ед.", 1.0]
		elif kind == Kind.KNIFE:
			fields[Path.RATE] = ["Темп, ударов/с", 1.0]
		elif tuning.path_count() > Weapon.RADIUS and tuning.level_cap(Weapon.RADIUS) > 0:
			fields[Path.DAMAGE] = ["Урон в центре, ед.", 1.0]
		result.append({
			"key": key, "kind": kind, "title": Weapon.NAMES[kind], "role": Weapon.TITLES[kind],
			"summary": TACTICS[kind], "tuning": tuning, "fields": fields, "tab": -1 if kind == Kind.KNIFE else 5,
			"details": _details(kind, balance),
		})
	result.append({
		"key": &"repair", "kind": -1, "title": "RM-4", "role": "Ремкомплект",
		"summary": "Удерживайте бирюзовый луч на цели или оплаченной площадке. Синие лучи показывают, какие соседние объекты чинит модуль.",
		"tuning": game.player.repair_tuning if game else make_tuning(&"repair", balance), "tab": 6,
		"fields": [["Ремонт, HP/с", 1.0], ["Дальность, м", 1.0], ["Площадной ремонт, м", 1.0]],
		"details": [
			["Сборка", "До %s КО за площадку" % AsterUI.count(balance.manual_construction_command_points)],
			["Ремонт", "1 КО за %s зачтённых HP" % AsterUI.amount(balance.repair_hp_per_command_point)],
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
	rows.append(["Темп", "%s %s" % [AsterUI.amount(rate, 3), "уд./с" if kind == Kind.KNIFE else "выстр./с"]])
	var shot_damage := damage * (Weapon.PELLETS if kind == Kind.SHOTGUN else 1)
	rows.append(["Урон/с до брони", "%s ед." % AsterUI.amount(rate * shot_damage)])
	if kind == Kind.KNIFE:
		return rows
	var speed := AsterBallistics.GAUSS_SPEED if kind == Kind.SNIPER else AsterBallistics.RIFLE_SPEED
	rows.append(["Скорость снаряда", "%s м/с" % AsterUI.amount(speed)])
	rows.append(["Магазин / резерв", "%s / %s" % [AsterUI.amount(tuning.stat(Path.MAGAZINE)), AsterUI.amount(tuning.stat(Path.RESERVE))]])
	rows.append(["Перезарядка", "%s с" % AsterUI.amount(balance.rifle_reload if kind == Kind.RIFLE else Weapon.RELOAD[kind])])
	if tuning.level_cap(Path.ACCURACY) > 0:
		rows.append(["Снижение разброса", "%s %%" % AsterUI.amount(tuning.stat(Path.ACCURACY) * 100.0)])
		rows.append(["Снижение отдачи", "%s %%" % AsterUI.amount(tuning.stat(Path.RECOIL) * 100.0)])
	return rows

static func _details(kind: int, balance: AsterBalance) -> Array:
	var price: int = Weapon.PRICES[kind]
	var rows := [["Выдача на складе", "%s БО" % AsterUI.count(price) if price else "Бесплатно"]]
	if kind == Kind.KNIFE:
		return [
			["Выдача", "Со старта, без улучшений"],
			["Достать нож", AsterSettings.binding_name(&"knife")],
			["Режущий удар", AsterSettings.binding_name(&"fire")],
			["Колющий удар", AsterSettings.binding_name(&"aim")],
			["Боеприпасы", "Не требуются"],
		]
	if kind in [Kind.FRAG, Kind.PULSE]:
		rows[0][0] = "Докупка на складе"
		rows.append(["Со старта", "%d шт." % Weapon.STARTING_GRENADES])
		rows.append(["Бросок", AsterSettings.binding_name(&"frag" if kind == Kind.FRAG else &"pulse")])
		rows.append(["Подрыв", "При ударе или через %s с" % AsterUI.amount(Weapon.GRENADE_LIFE)])
	if kind == Kind.SNIPER:
		rows.append(["Поле зрения в оптике", "%s°" % AsterUI.amount(Weapon.SCOPE_FOV)])
	if kind == Kind.RIFLE:
		rows.append(["Коллиматор", "С %d-го ранга точности" % AsterCarbineModel.WINDOW_RANK])
	if kind <= Kind.SHOTGUN:
		var caliber := Weapon.caliber(kind)
		rows.append(["Ёмкость склада", "%s шт. без улучшений" % AsterUI.count(balance.supply_capacity[caliber])])
		rows.append(["Расчёт урона/с", "Все попадания подряд без перезарядки"])
	return rows
