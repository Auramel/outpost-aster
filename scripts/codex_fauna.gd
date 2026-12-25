extends RefCounted

const Roles := preload("res://scripts/legacy_roles.gd")
const Kind = AsterBug.Kind
const Zone = AsterDamage.Zone

static func entries(balance: AsterBalance) -> Array:
	var result := []
	for kind in Kind.values():
		result.append(_entry(balance, kind))
	return result

static func _entry(b: AsterBalance, kind: AsterBug.Kind) -> Dictionary:
	var role: String
	var summary: String
	var hp: float
	var speed: float
	var sight := b.ground_sight_range
	var attacks := []
	var organs := []
	var armor := b.bug_armor(kind)
	match kind:
		Kind.GROUND:
			role = "Наземный штурм"
			summary = "Ищет проход в стене и прорывается к гермозатвору. Бейте по ногам на подходе, а у ворот отстрелите хвост, чтобы ослабить удар."
			hp = b.ground_hp
			speed = b.ground_speed
			attacks = _melee(b, b.ground_damage)
			attacks.append(["Дальность удара", _value(AsterBug.ATTACK_REACH, "м")])
			organs = [_leg(armor, b.leg_hp), _tail(armor, b)]
		Kind.FLYER:
			role = "Воздушный налёт"
			summary = "Пикирует на оператора, дронов и турели. Сосредоточьте огонь на одном крыле, пока летун разворачивается для нового захода."
			hp = b.flyer_hp
			speed = b.flyer_speed
			sight = b.air_sight_range
			attacks = [
				["Удар в пикировании", _value(b.flyer_damage)],
				["Бронепробитие", _value(b.melee_penetration)],
				["Начало пикирования", _value(AsterFlyingBug.DIVE_RANGE, "м")],
				["Дальность удара", _value(AsterFlyingBug.DIVE_REACH, "м")],
				["Выход из атаки", _value(AsterFlyingBug.RECOVERY_TIME, "с")],
			]
			attacks.append_array([["Дальность иглы", _value(minf(Roles.NEEDLE_RANGE, b.shooter_range), "м")], ["Подготовка иглы", _value(Roles.NEEDLE_AIM, "с")]])
			summary = "Перед сближением выпускает иглу. Хвост несёт уязвимый игломёт."
			organs = [_wing(armor, b.wing_hp), _tail(armor, b)]
		Kind.TANK, Kind.SUPER_TANK:
			var huge := kind == Kind.SUPER_TANK
			if huge:
				role = "Тяжёлый прорыв"
				summary = "Пока целы передние лапы, бросает камни. Ниже %d%% здоровья впадает в ярость." % roundi(100. * Roles.RAGE_HP)
			else:
				role = "Бастион · прикрытие"
				summary = "Прикрывает союзных жуков корпусом, вставая на линии огня."
			hp = b.super_tank_hp if huge else b.tank_hp
			speed = b.super_tank_speed if huge else b.tank_speed
			attacks = _melee(b, b.super_tank_damage if huge else b.tank_damage)
			organs = [_leg(armor, b.super_tank_leg_hp if huge else b.tank_leg_hp)]
			if huge:
				attacks.append(["Дальность броска", "%s–%s м" % [AsterUI.amount(Roles.THROW_MIN), AsterUI.amount(Roles.THROW_MAX)]])
				attacks.append(["Ярость · скорость / урон", "×%s / ×%s" % [AsterUI.amount(Roles.RAGE_SPEED), AsterUI.amount(Roles.RAGE_POWER)]])
				organs = [_organ("Передняя лапа", b.super_tank_leg_hp, armor[Zone.LEG], "Потеря блокирует броски."), _leg(armor, b.super_tank_leg_hp)]
		Kind.CATAPULT:
			role = "Навесной огонь"
			summary = "Камень задевает всех в зоне удара, включая жуков. Дуэлирует с Т-4 на расстоянии до 78 м."
			hp = b.catapult_hp
			speed = b.catapult_speed
			attacks = [
				["Урон в центре удара", _value(b.catapult_damage)],
				["Радиус поражения", _value(b.catapult_radius, "м")],
				["Дальность броска", _value(b.catapult_range, "м")],
				["Дуэль с Т-4", _value(Roles.DUEL_RANGE, "м")],
				["Пауза после броска", _value(b.catapult_period, "с")],
				["Ближний бой", _value(b.ground_damage)],
			]
			organs = [_organ("Хвост с ковшом", b.catapult_tail_hp, armor[Zone.TAIL], "Без хвоста теряет камень и идёт в ближний бой."),
				_leg(armor, b.leg_hp)]
		Kind.KAMIKAZE:
			role = "Воздушный подрыв"
			summary = "Взрывается при контакте и при гибели. Стреляйте по раздутому брюшку, пока жук далеко от стены и ваших дронов."
			hp = b.kamikaze_hp
			speed = b.kamikaze_speed
			sight = b.air_sight_range
			attacks = [
				["Урон в центре взрыва", _value(b.kamikaze_damage)],
				["Бронепробитие", _value(b.kamikaze_penetration)],
				["Радиус взрыва", _value(b.kamikaze_radius, "м")],
				["Самоподрыв", "Без награды"],
				["Высота низкого захода", _value(Roles.LOW_FLIGHT, "м")],
			]
			organs = [_organ("Мешок", b.sac_hp, armor[Zone.SAC], "Разрыв вызывает взрыв."),
				_organ("Крылья с одной стороны", b.kamikaze_wing_hp, armor[Zone.WING], "Потеря вызывает взрыв.")]
		Kind.TRANSPORTER:
			role = "Высадка десанта"
			summary = "Несёт Потрошителя через стену. В орде пассажир занимает одно наземное место. Если сбить захват ещё над пустыней, пассажир упадёт перед стеной, и удар о землю ненадолго оглушит его."
			hp = b.transporter_hp
			speed = b.transporter_speed
			sight = b.air_sight_range
			attacks = [
				["Поиск пассажира", _value(b.transporter_pickup_range, "м")],
				["Десант", "1 обычный жук"],
				["Удар без пассажира", _value(b.flyer_damage)],
				["Бронепробитие", _value(b.melee_penetration)],
			]
			organs = [_organ("Захват ×4", b.grip_hp, armor[Zone.GRIP], "Хватит сломать один, чтобы сорвать высадку."),
				_organ("Крылья с одной стороны", b.transporter_wing_hp, armor[Zone.WING], "Носитель погибает, пассажир падает.")]
		Kind.RAM:
			role = "Прорыв ворот"
			summary = "Атакует даже открытые ворота. Когда таран отступает для разбега, зайдите сбоку и стреляйте по ногам, чтобы замедлить рывок."
			hp = b.ram_hp
			speed = b.ram_speed
			attacks = [
				["Урон при таране", _value(b.ram_damage)],
				["Пробитие при таране", _value(b.ram_penetration)],
				["Скорость в рывке", _value(b.ram_charge_speed, "м/с")],
				["Подготовка рывка", _value(AsterSpecialBug.RAM_WINDUP, "с")],
				["Отход для разгона", _value(AsterSpecialBug.RAM_BACKUP, "м")],
			]
			organs = [_organ("Нога ×6", b.ram_leg_hp, armor[Zone.LEG], "Ранение замедляет ход и разбег.")]
		Kind.SHOOTER:
			role = "Огонь очередями"
			summary = "Стреляет с упреждением по движущейся цели. Переждите очередь в укрытии и бейте по иглам на спине, пока жук готовит следующий залп."
			hp = b.shooter_hp
			speed = b.ground_speed
			sight = b.shooter_sight
			attacks = [
				["Урон за очередь", "%d × %s" % [b.shooter_burst, _value(b.shooter_damage)]],
				["Дальность стрельбы", _value(b.shooter_range, "м")],
				["Интервал между иглами", _value(b.shooter_burst_gap, "с")],
				["Пауза после очереди", _value(b.shooter_period, "с")],
				["Ближний бой", _value(b.ground_damage)],
			]
			organs = [_organ("Узел игл", b.quill_organ_hp, armor[Zone.QUILL], "Без игл переходит в ближний бой."),
				_leg(armor, b.leg_hp), _tail(armor, b)]
		_:
			var index: int = kind - Kind.REAPER
			var values: Vector3 = b.anubis_stats[index]
			hp = values.x
			speed = values.y
			sight = b.hive_notice
			var organ_hp := hp * b.anubis_organ_fraction
			var leg_hp := hp * b.anubis_leg_fraction
			match kind:
				Kind.REAPER:
					role = "Страж улья"
					summary = "Охраняет участок у улья. Повреждение серповидных лап ослабляет ближнюю атаку."
					attacks = [["Урон вблизи", _value(values.z)], ["Дальность удара", _value(2.45, "м")]]
					organs = [_organ("Серповидная лапа", organ_hp, armor[Zone.GRIP], "Повреждение ослабляет атаку.")]
				Kind.BURROWER:
					role = "Подземный обход"
					summary = "Проходит под грунтом на фланге. Повреждённые копательные органы прерывают подкоп."
					attacks = [["Дальность подкопа", _value(b.burrow_length, "м")], ["Урон вблизи", _value(values.z)]]
					organs = [_organ("Копательный орган", organ_hp, armor[Zone.GRIP], "Повреждение блокирует подкоп.")]
				Kind.STARBREAKER:
					role = "Помехи"
					summary = "Занимает позицию у улья и периодически создаёт помехи. Повреждение накопителя прерывает работу."
					attacks = [["Зарядка", _value(b.jammer_charge, "с")], ["Помехи", _value(b.jammer_duration, "с")], ["Пауза", _value(b.jammer_pause, "с")]]
					organs = [_organ("Накопитель", organ_hp, armor[Zone.QUILL], "Повреждение отключает помехи.")]
				Kind.THUNDERWING:
					role = "Высотный бомбардировщик"
					summary = "Несёт яйца и сбрасывает их над выбранной целью."
					sight = b.air_sight_range
					attacks = [["Высота", _value(b.thunderwing_altitude, "м")], ["Яиц", "12"], ["Урон яйца", _value(values.z)], ["Радиус", _value(b.egg_radius, "м")], ["Интервал", _value(b.egg_delay, "с")]]
					organs = [_organ("Яйцо", hp * .045, armor[Zone.SAC], "Отдельный подвес."), _organ("Крыло", organ_hp, armor[Zone.WING], "Потеря крыла смертельна.")]
				Kind.LEVIATHAN:
					role = "Тоннель"
					summary = "Выводит подкрепление из обычной волны. Повреждение пасти закрывает тоннель."
					attacks = [["Время прохода", _value(b.tunnel_duration, "с")], ["Вместимость", _value(b.tunnel_capacity, "жуков")], ["Урон вблизи", _value(values.z)]]
					organs = [_organ("Пасть", organ_hp, armor[Zone.HEAD], "Повреждение закрывает проход.")]
				Kind.STORMCALLER:
					role = "Песчаная завеса"
					summary = "Создаёт местную завесу. Потеря вентиляторов уменьшает её радиус."
					attacks = [["Радиус завесы", _value(b.veil_radius, "м")], ["Урон вблизи", _value(values.z)]]
					organs = [_organ("Вентилятор ×3", hp * .095, armor[Zone.WING], "Потеря трёх вентиляторов рассеивает завесу.")]
				Kind.SCAVENGER:
					role = "Симбионт"
					summary = "Перемещается по панцирю крупного хозяина и восстанавливает его здоровье."
					attacks = [["Восстановление", _value(b.symbiont_healing, "HP/с")]]
					organs = [_organ("Ремонтный орган", organ_hp, armor[Zone.GRIP], "Повреждение отсоединяет симбионта.")]
	var stats := [
		["Здоровье", _value(hp, "HP")],
		["Скорость", _value(speed, "м/с")],
		["Обнаружение игрока", _value(sight, "м")],
	]
	stats.append_array(attacks)
	var parts := b.kill_reward(kind)
	var reward := float(parts.x + parts.y) * b.kill_income_scale.x / b.kill_income_scale.y
	stats.append(["Базовая награда", "%s БО" % AsterUI.amount(reward)])
	var details := [
		["Корпус", _value(armor[Zone.BODY], "ед. брони")],
		["Голова / спина", _pair(armor[Zone.HEAD], armor[Zone.BACK])],
		["Бок / брюхо", _pair(armor[Zone.SIDE], armor[Zone.BELLY])],
		["Сустав", _value(armor[Zone.JOINT], "ед. брони")],
	]
	details.append_array(organs)
	return {
		"key": StringName(AsterFaunaModels.FAMILIES[kind]),
		"title": AsterHUD.BUG_NAMES[kind],
		"role": role, "summary": summary, "stats": stats, "details": details,
	}

static func _value(amount: float, unit := "ед.") -> String:
	return "%s %s" % [AsterUI.amount(amount), unit]

static func _pair(first: float, second: float) -> String:
	return "%s / %s ед. брони" % [AsterUI.amount(first), AsterUI.amount(second)]

static func _melee(b: AsterBalance, damage: float) -> Array:
	var period := maxf(b.bug_attack_period, AsterBug.WINDUP_TIME + AsterBug.STRIKE_TIME)
	return [
		["Урон вблизи", _value(damage)],
		["Бронепробитие", _value(b.melee_penetration)],
		["Замах", _value(AsterBug.WINDUP_TIME, "с")],
		["Период атаки", _value(period, "с")],
	]

static func _organ(label: String, hp: float, armor: float, effect: String) -> Array:
	return [label, "%s HP · броня %s · %s" % [AsterUI.amount(hp), AsterUI.amount(armor), effect]]

static func _leg(armor: PackedFloat32Array, hp: float) -> Array:
	return _organ("Нога ×6", hp, armor[Zone.LEG], "Ранение замедляет жука.")

static func _tail(armor: PackedFloat32Array, b: AsterBalance) -> Array:
	var strength := AsterUI.amount(b.claw_damage_factor * 100.0)
	return _organ("Хвост", b.tail_hp, armor[Zone.TAIL], "Без хвоста остаётся %s%% силы удара." % strength)

static func _wing(armor: PackedFloat32Array, hp: float) -> Array:
	return _organ("Крыло ×2", hp, armor[Zone.WING], "Потеря одного крыла смертельна.")
