extends RefCounted

# Same order as the five primary weapons in weapon_tuning.gd.
const P = AsterRifleTuning.Path
const RADIUS := P.RANGE + 1
const PRICE := 2000
const NAMES := [
	"Бронебойные патроны", "Патроны с тяжёлой пулей", "Разрывные гранаты",
	"Дальнобойные патроны", "Усиленная картечь",
]
const EFFECTS := [
	{P.DAMAGE: 4.0, P.PENETRATION: 5.0},
	{P.DAMAGE: 20.0, P.PENETRATION: 12.0},
	{P.DAMAGE: 20.0, RADIUS: 0.75},
	{P.DAMAGE: 3.0, P.RANGE: 20.0},
	{P.DAMAGE: 3.0, P.PENETRATION: 2.0},
]

static func adjust(kind: int, path: int, fixed: float) -> float:
	return fixed + EFFECTS[kind].get(path, 0.0)

static func effect(kind: int) -> String:
	var benefits := PackedStringArray()
	for path: int in EFFECTS[kind]:
		var gain := AsterUI.amount(EFFECTS[kind][path])
		match path:
			P.DAMAGE: benefits.append("+%s к урону" % gain + (" каждой дробины" if kind == 4 else ""))
			P.PENETRATION: benefits.append("+%s к пробитию" % gain)
			P.RANGE: benefits.append("+%s м к дальности" % gain)
			RADIUS: benefits.append("+%s м к радиусу взрыва" % gain)
	return "   ·   ".join(benefits)
