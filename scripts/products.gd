extends RefCounted

# Keep ROWS in JSON syntax. The offline artwork builder reads this exact table.
const ROWS = {
	"rifle": {"code": "А-02", "name": "Кречет", "index": "6П34.02", "category": "Штурмовая винтовка", "role": "Основное оружие"},
	"sniper": {"code": "СВ-12", "name": "Копьё", "index": "6В7.12", "category": "Крупнокалиберная снайперская винтовка", "role": "Основное оружие"},
	"launcher": {"code": "РГ-4", "name": "Квартет", "index": "6Г30.04", "category": "Однозарядный гранатомёт", "role": "Основное оружие"},
	"lmg": {"code": "М-75", "name": "Косарь", "index": "6П6М.75", "category": "Ручной пулемёт", "role": "Основное оружие"},
	"shotgun": {"code": "ДК-12", "name": "Отбойник", "index": "КС-23.12", "category": "Самозарядный дробовик", "role": "Основное оружие"},
	"knife": {"code": "К-9", "name": "Секач", "index": "6Х9.09", "category": "Боевое мачете", "role": "Ближний бой"},
	"frag": {"code": "Ф-3", "name": "Ёж", "index": "7Г22.03", "category": "Осколочная граната", "role": "Метательное оружие"},
	"pulse": {"code": "ИГ-8", "name": "Разряд", "index": "57-Г-732.08", "category": "Импульсная граната", "role": "Метательное оружие"},
	"thresher": {"code": "Т-1", "name": "Молотилка", "index": "6П50.01", "category": "Пулемётная турель", "role": "Ближняя оборона"},
	"stinger": {"code": "Т-2", "name": "Жало", "index": "2А45М.02", "category": "Противотанковая турель", "role": "Противотанковая"},
	"dragonfly": {"code": "Т-3", "name": "Стрекоза", "index": "2А6.03", "category": "Автоматизированная зенитная артиллерийская установка", "role": "ПВО"},
	"bulba": {"code": "Т-4", "name": "Бульба", "index": "9К51.04", "category": "Реактивная система залпового огня", "role": "Ракетная установка"},
	"dreadnought": {"code": "Т-5", "name": "Дредноут", "index": "А-218.05", "category": "Тяжёлая двухствольная артиллерийская установка", "role": "Тяжёлая артиллерия"},
	"operator": {"code": "КЗ-05", "name": "Бархан", "index": "6Б52.05", "category": "Комплект защиты оператора", "role": "Оператор"},
	"hmg": {"code": "КП-12", "name": "Заслон", "index": "6П58.12", "category": "Стационарный крупнокалиберный пулемёт", "role": "Пулемёт"},
	"mine": {"code": "МП-10", "name": "Капкан", "index": "ТМ-62М.10", "category": "Полевая мина", "role": "Мина"},
	"ksm": {"code": "ИР-01", "name": "Кузнец", "index": "608.01", "category": "Инженерно-ремонтный дрон", "role": "КСМ"},
	"loader": {"code": "ТЗ-02", "name": "Шмель", "index": "9Т452.02", "category": "Транспортно-заряжающий дрон", "role": "Курьер"},
	"scout": {"code": "БР-03", "name": "Сыч", "index": "1К133.03", "category": "Разведывательный БПЛА", "role": "Разведчик"},
	"orbital_courier": {"code": "ОТ-04", "name": "Бурлак", "index": "7К-ТГ.04", "category": "Орбитальный грузовой дрон", "role": "Доставщик"},
	"repair": {"code": "РМ-4", "name": "Лекарь", "index": "", "category": "Ремкомплект", "role": "Ремонт и восстановление"}
}

const WEAPONS := [&"rifle", &"sniper", &"launcher", &"lmg", &"shotgun", &"knife", &"frag", &"pulse"]
const TURRETS := ["thresher", "stinger", "dragonfly", "bulba", "dreadnought"]

static func title(key: StringName) -> String:
	var row: Dictionary = ROWS[key]
	return "%s «%s»" % [row.code, row.name]

static func compact(key: StringName) -> String:
	var row: Dictionary = ROWS[key]
	return "%s %s" % [row.code, row.name.to_upper()]

static func code(key: StringName) -> String:
	return ROWS[key].code

static func category(key: StringName) -> String:
	return ROWS[key].category

static func service(key: StringName) -> String:
	return "%s · %s" % [ROWS[key].role, title(key)]

static func battery(kind: int, position: int) -> String:
	var row: Dictionary = ROWS[TURRETS[kind]]
	return "%s / %d %s" % [row.code, position, row.name]
