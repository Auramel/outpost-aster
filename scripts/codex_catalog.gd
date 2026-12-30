extends RefCounted

const Products := preload("res://scripts/products.gd")

const Fauna := preload("res://scripts/codex_fauna.gd")
const Weapons := preload("res://scripts/codex_weapons.gd")
const Type := AsterTurretTuning.Type
const Path := AsterTurretTuning.Path
const Support := AsterTurretTuning.SupportPath
const Salvo := AsterTurretTuning.BulbaPath
const FAMILIES := AsterTurretMeshes.FLEET
const TACTICS := [
	"Девять установок прикрывают нижнюю стену, ещё четыре стоят ярусом выше. В первую очередь бьют по Игломётам. Если на земле нет целей, переключаются на летунов.",
	"Дротик бьёт по самой толстой броне на земле. С пробитием растёт урон. Выстрел даёт голубую вспышку. Нужны прямой обзор и защита от мелких жуков.",
	"Сначала сбивает Камикадзе, затем носителей с десантом. Четыре ствола быстро расходуют патроны. Указан их суммарный темп. Нагрев его не снижает.",
	"Поднимает кассеты и бьёт по дуге. В приоритете Катапульты и группы жуков. С ПВО даёт залп 6 + 6. По приказу с карты тратит 12 ракет, с ПВО — 6 наземных.",
	"Бьёт по Сверхтанкам, группам и тяжёлым целям. Стволы стреляют по очереди и откатываются вместе. У каждого орудия своя перезарядка."
]
const Equipment = preload("res://scripts/codex_equipment.gd")
enum Group { BUGS, WEAPONS, TURRETS, EQUIPMENT }

var groups: Array
var balance: AsterBalance
var _fortification: AsterFortificationTuning

func _init(game: Node) -> void:
	balance = game.balance if game else load("res://scenes/balance.tres") as AsterBalance
	_fortification = game.fortification_tuning if game else AsterFortificationTuning.new(balance)
	var turrets := []
	var counts := PackedInt32Array()
	counts.resize(Type.size())
	for mount: Dictionary in AsterOutpost.DEFENSE_POSITIONS.data:
		counts[int(mount.tier) - 1] += 1
	for kind: int in Type.values():
		var tuning: AsterTurretTuning = game.turret_tunings[kind] if game else AsterTurretTuning.new(balance, kind)
		turrets.append({
			"key": StringName(FAMILIES[kind]), "tab": kind, "title": AsterTurretTuning.TITLES[kind],
			"role": Products.ROWS[FAMILIES[kind]].role, "summary": TACTICS[kind], "tuning": tuning,
			"fields": _turret_fields(kind), "details": [
				["В строю с начала боя", "%d шт." % counts[kind]],
				["Стартовый боезапас", "Полный магазин у каждой установки"],
				["Спецбоеприпас", AsterTuningPanel.AMMO_TITLES[kind]],
				["Эффект", AsterTuningPanel.payload_effect(kind, balance)]
			]
		})
	var bulba: Dictionary = turrets[Type.BULBA]
	bulba.details = [
		bulba.details[0],
		["БК на старте", "Полный у каждой установки"],
		["Приоритет ПВО", "Громокрыл, Смертник, Хватун с десантом, Шершень, пустой Хватун"]
	]
	groups = [Fauna.entries(balance), Weapons.entries(balance, game), turrets, Equipment.entries(balance, game)]
	for group in [Group.WEAPONS, Group.TURRETS, Group.EQUIPMENT]:
		for entry: Dictionary in groups[group]:
			entry.product = Products.ROWS[entry.key]

# Rebuild an independent configuration using the same purchase limits and stat
# functions as the game. It has no bindings to gameplay meshes, wallet or queue.
func build(entry: Dictionary, maximum: bool) -> AsterTuning:
	var source: AsterTuning = entry.tuning
	var copy: AsterTuning
	if source is AsterDroneTuning:
		copy = AsterDroneTuning.new(balance)
	elif source is AsterEngineeringTuning:
		copy = AsterEngineeringTuning.new(balance)
	elif source is AsterOrbitalTuning:
		copy = AsterOrbitalTuning.new(balance)
	elif source is AsterTurretTuning:
		copy = AsterTurretTuning.new(balance, source.type)
	else:
		copy = Weapons.make_tuning(entry.key, balance)
	for path in source.path_count():
		var ranks := source.level_cap(path) if maximum else source.upgrade_level(path)
		for rank in ranks:
			copy.apply_upgrade(path)
	return copy

static func levels(tuning: AsterTuning) -> Array:
	var result := []
	if tuning:
		for path in tuning.path_count():
			result.append(tuning.upgrade_level(path))
	return result

func stats(entry: Dictionary, tuning: AsterTuning) -> Array:
	if tuning and entry.has("equipment"):
		var rows := []
		for i in tuning.path_count():
			rows.append([entry.fields[i][0], figure(tuning, i, tuning.upgrade_level(i), entry.fields[i][1])])
		return rows
	if tuning is AsterTurretTuning:
		return _turret_stats(tuning)
	if tuning:
		return Weapons.stats(entry, tuning, balance)
	return entry.get("stats", [["Назначение", entry.role]])

func _turret_stats(t: AsterTurretTuning) -> Array:
	var kind := t.type
	var area := kind in [Type.BULBA, Type.DREADNOUGHT]
	var rows := [
		["Урон в центре" if area else "Урон за выстрел", AsterUI.amount(t.damage())],
		["Бронепробитие", AsterUI.amount(t.penetration())],
		["Дальность обнаружения", "%s м" % AsterUI.amount(t.stat(Path.RANGE))],
		["Боезапас", "%s шт." % AsterUI.amount(t.stat(Support.CAPACITY if kind == Type.DREADNOUGHT else Path.CAPACITY))]
	]
	match kind:
		Type.DREADNOUGHT:
			rows.append(["Перезарядка", "%s с" % AsterUI.amount(t.stat(Support.RELOAD))])
			rows.append(["Радиус взрыва", "%s м" % AsterUI.amount(t.stat(Support.BLAST_RADIUS))])
		Type.BULBA:
			rows.append(["Пауза после залпа", "%s с" % AsterUI.amount(t.stat(Salvo.SALVO_PAUSE), 4)])
			rows.append(["Ракет в залпе", "6 + 6" if t.dual_launch() else AsterUI.amount(t.stat(Salvo.SALVO_SIZE))])
			rows.append(["Интервал пуска в блоке", "%s с" % AsterUI.amount(t.launch_interval()) if t.dual_launch() else "—"])
			var air_damage := AsterUI.amount(balance.bulba_air_damage) if t.dual_launch() else "—"
			var air_radius := AsterUI.amount(t.stat(Salvo.BLAST_RADIUS)) if t.dual_launch() else "—"
			rows[0] = ["Урон · земля / ПВО", "%s / %s" % [AsterUI.amount(t.damage()), air_damage]]
			rows.append(["Радиус · земля / ПВО", "%s / %s м" % [AsterUI.amount(t.rocket_radius(), 3), air_radius]])
		_:
			rows.append(["Скорострельность", "%s выстр./с" % AsterUI.amount(t.firing_rate())])
			if t.level_cap(Path.STABILITY):
				rows.append(["Стабилизация", "%s %%" % AsterUI.amount(t.stat(Path.STABILITY) * 100.0)])
	if kind != Type.DREADNOUGHT:
		rows.append(["Прочность", "%s HP" % AsterUI.amount(AsterTurret.base_health(balance, kind) * _fortification.turret_hp_factor())])
		rows.append(["Броня", AsterUI.amount(_fortification.turret_armor())])
	rows.append(["Кассетный боеприпас" if kind == Type.BULBA else "Спецбоеприпас", "Установлен" if t.upgrade_level(Path.SPECIAL_AMMO) else "Нет"])
	return rows

static func _turret_fields(kind: int) -> Array:
	var fields := [["Темп, выстр./с", 1.0], ["Обнаружение, м", 1.0], ["Боезапас, шт.", 1.0],
			["Стабилизация, %", 100.0], ["Спецбоеприпас", 1.0]]
	match kind:
		Type.STINGER:
			fields[0] = ["Пробитие / урон", 1.0]
		Type.BULBA:
			fields[0] = ["Пауза залпа, с", 1.0]
			fields[3] = ["Радиус взрыва, м", 1.0]
			fields[Path.SPECIAL_AMMO] = ["Кассетные ракеты", 1.0]
			fields.append(["Ракет в залпе", 1.0])
			fields.append(["ПВО", 1.0])
		Type.DREADNOUGHT:
			fields[0] = ["Перезарядка, с", 1.0]
			fields[2] = ["Радиус взрыва, м", 1.0]
			fields[3] = ["Боезапас, шт.", 1.0]
	return fields

static func figure(t: AsterTuning, path: int, level: int, factor: float) -> String:
	if t is AsterTurretTuning:
		if t.type == Type.BULBA and path == Salvo.SALVO_SIZE and t.dual_launch():
			return AsterUI.amount(t.launch_interval(level))
		if t.is_ammo(path):
			return "Да" if level > 0 else "Нет"
		if t.type == Type.BULBA and path == Salvo.BLAST_RADIUS:
			return AsterUI.amount(t.rocket_radius(level), 3)
		if t.type == Type.STINGER and path == AsterTurretTuning.StingerPath.PENETRATION:
			var penetration: float = t.stat(path, level) + (t.penetration() - t.stat(path))
			return "%s/%s" % [AsterUI.amount(penetration), AsterUI.amount(t.damage(level))]
	return AsterUI.amount(t.stat(path, level) * factor, 3)
