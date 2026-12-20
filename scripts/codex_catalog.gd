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
	"Прикрывает стену от Стрелков и обычных жуков. Если на земле нет целей, переключается на летунов.",
	"Дротик бьёт по самой толстой броне на земле. С пробитием растёт урон. Выстрел даёт голубую вспышку. Нужны прямой обзор и защита от мелких жуков.",
	"Сначала сбивает Камикадзе, затем носителей с десантом. Четыре ствола быстро расходуют патроны. Указан их суммарный темп. Нагрев его не снижает.",
	"Бьёт по Катапультам и группам по дуге. Ракеты выходят из двух блоков поочерёдно. По приказу с карты каждая готовая установка расходует 12 ракет.",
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
	for kind: int in Type.values():
		var tuning: AsterTurretTuning = game.turret_tunings[kind] if game else AsterTurretTuning.new(balance, kind)
		turrets.append({
			"key": StringName(FAMILIES[kind]), "tab": kind, "title": AsterTurretTuning.TITLES[kind],
			"role": Products.ROWS[FAMILIES[kind]].role, "summary": TACTICS[kind], "tuning": tuning,
			"fields": _turret_fields(kind), "details": [
				["Установка", "%s БО" % AsterUI.count(balance.construction_prices[kind])],
				["Сборка", "%s ед. работы" % AsterUI.amount(balance.construction_work[kind])],
				["Спецбоеприпас", AsterTuningPanel.AMMO_TITLES[kind]],
				["Эффект", _payload_effect(kind)]
			]
		})
	groups = [Fauna.entries(balance), Weapons.entries(balance, game), turrets, Equipment.entries(balance, game)]
	for group in [Group.WEAPONS, Group.TURRETS, Group.EQUIPMENT]:
		for entry: Dictionary in groups[group]:
			entry.product = Products.ROWS[entry.key]

# Rebuild an independent configuration using the same purchase limits and stat
# functions as the game. It has no bindings to gameplay meshes, wallet or queue.
func build(entry: Dictionary, maximum: bool) -> AsterTuning:
	var source: AsterTuning = entry.tuning
	var copy: AsterTuning
	if source is AsterPlayerTuning:
		copy = Equipment.outfit(balance)
	elif source is AsterDroneTuning:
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
			rows.append(["Ракет в залпе", AsterUI.amount(t.stat(Salvo.SALVO_SIZE))])
			rows.append(["Радиус взрыва", "%s м" % AsterUI.amount(t.rocket_radius(), 3)])
		_:
			rows.append(["Скорострельность", "%s выстр./с" % AsterUI.amount(t.firing_rate())])
			if t.level_cap(Path.STABILITY):
				rows.append(["Стабилизация", "%s %%" % AsterUI.amount(t.stat(Path.STABILITY) * 100.0)])
	if kind != Type.DREADNOUGHT:
		rows.append(["Прочность", "%s HP" % AsterUI.amount(AsterTurret.base_health(balance, kind) * _fortification.turret_hp_factor())])
		rows.append(["Броня", AsterUI.amount(_fortification.turret_armor())])
	rows.append(["Спецбоеприпас", "Установлен" if t.upgrade_level(Path.SPECIAL_AMMO) else "Нет"])
	return rows

func _payload_effect(kind: int) -> String:
	match kind:
		Type.THRESHER:
			return "+%s к пробитию. Горение наносит %s ед. каждые %s с в течение %s с." % [
				AsterUI.amount(balance.incendiary_penetration_bonus), AsterUI.amount(balance.incendiary_tick_damage),
				AsterUI.amount(balance.incendiary_tick_period), AsterUI.amount(balance.incendiary_duration)]
		Type.STINGER:
			return "+%s к пробитию на любом ранге." % AsterUI.amount(balance.piercing_penetration_bonus)
		Type.DRAGONFLY:
			return "+%s к пробитию. Осколки поражают другие воздушные цели в радиусе %s м." % [
				AsterUI.amount(balance.fragmentation_penetration_bonus), AsterUI.amount(balance.fragmentation_radius)]
		Type.BULBA:
			return "Радиус взрыва ×%s." % AsterUI.amount(balance.cluster_radius_factor)
	return "Урон ×%s, радиус взрыва ×%s." % [AsterUI.amount(balance.high_explosive_damage_factor), AsterUI.amount(balance.high_explosive_radius_factor)]

static func _turret_fields(kind: int) -> Array:
	var fields := [["Темп, выстр./с", 1.0], ["Обнаружение, м", 1.0], ["Боезапас, шт.", 1.0],
			["Стабилизация, %", 100.0], ["Спецбоеприпас", 1.0]]
	match kind:
		Type.STINGER:
			fields[0] = ["Пробитие / урон", 1.0]
		Type.BULBA:
			fields[0] = ["Пауза залпа, с", 1.0]
			fields[3] = ["Радиус взрыва, м", 1.0]
			fields.append(["Ракет в залпе", 1.0])
		Type.DREADNOUGHT:
			fields[0] = ["Перезарядка, с", 1.0]
			fields[2] = ["Радиус взрыва, м", 1.0]
			fields[3] = ["Боезапас, шт.", 1.0]
	return fields

static func figure(t: AsterTuning, path: int, level: int, factor: float) -> String:
	if t is AsterPlayerTuning and path in [AsterPlayerTuning.Path.THERMAL, AsterPlayerTuning.Path.STORM]:
		return "Да" if level > 0 else "Нет"
	if t is AsterTurretTuning:
		if path == Path.SPECIAL_AMMO:
			return "Да" if level > 0 else "Нет"
		if t.type == Type.BULBA and path == Salvo.BLAST_RADIUS:
			return AsterUI.amount(t.rocket_radius(level), 3)
		if t.type == Type.STINGER and path == AsterTurretTuning.StingerPath.PENETRATION:
			var penetration: float = t.stat(path, level) + (t.penetration() - t.stat(path))
			return "%s/%s" % [AsterUI.amount(penetration), AsterUI.amount(t.damage(level))]
	return AsterUI.amount(t.stat(path, level) * factor, 3)
