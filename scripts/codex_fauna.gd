extends RefCounted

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
			organs = [_wing(armor, b.wing_hp)]
		Kind.TANK, Kind.SUPER_TANK:
			var huge := kind == Kind.SUPER_TANK
			if huge:
				role = "Тяжёлый прорыв"
				summary = "Идёт к укреплениям по широкому проходу. Замедлите его огнём по ногам, чтобы «Дредноуты» успели дать ещё один залп."
			else:
				role = "Бронированный штурм"
				summary = "Прикрывает мелких жуков массивным корпусом. Стреляйте сбоку по суставам и под панцирь, пока танк разворачивается."
			hp = b.super_tank_hp if huge else b.tank_hp
			speed = b.super_tank_speed if huge else b.tank_speed
			attacks = _melee(b, b.super_tank_damage if huge else b.tank_damage)
			organs = [_leg(armor, b.super_tank_leg_hp if huge else b.tank_leg_hp)]
		Kind.CATAPULT:
			role = "Навесной огонь"
			summary = "Камень задевает всех в зоне удара, включая жуков. Цельтесь в хвост с ковшом во время замаха, чтобы сорвать бросок."
			hp = b.catapult_hp
			speed = b.catapult_speed
			attacks = [
				["Урон в центре удара", _value(b.catapult_damage)],
				["Радиус поражения", _value(b.catapult_radius, "м")],
				["Дальность броска", _value(b.catapult_range, "м")],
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
			]
			organs = [_organ("Мешок", b.sac_hp, armor[Zone.SAC], "Разрыв вызывает взрыв."),
				_organ("Крылья с одной стороны", b.kamikaze_wing_hp, armor[Zone.WING], "Потеря вызывает взрыв.")]
		Kind.TRANSPORTER:
			role = "Высадка десанта"
			summary = "Переносит обычного жука через стену. Если сбить захват ещё над пустыней, пассажир упадёт перед стеной, и удар о землю ненадолго оглушит его."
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
	var stats := [
		["Здоровье", _value(hp, "HP")],
		["Скорость", _value(speed, "м/с")],
		["Обнаружение игрока", _value(sight, "м")],
	]
	stats.append_array(attacks)
	var reward := Vector2(b.kill_reward(kind)) * b.kill_income_scale.x / b.kill_income_scale.y
	stats.append(["Базовая награда", "%s БО · %s КО" % [AsterUI.amount(reward.x), AsterUI.amount(reward.y)]])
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
