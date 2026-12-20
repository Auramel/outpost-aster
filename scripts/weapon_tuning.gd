extends AsterTuning

# Shared armory catalog. Rifle stats still come from AsterRifleTuning and balance.tres.
enum Kind { RIFLE, SNIPER, LAUNCHER, LMG, SHOTGUN, KNIFE, FRAG, PULSE }
const P = AsterRifleTuning.Path
const RADIUS := P.RANGE + 1
const IDS := [&"rifle", &"sniper", &"launcher", &"lmg", &"shotgun", &"knife", &"frag", &"pulse"]
const NAMES := ["Астер-02", "S-12 AP", "RG-4", "М-75", "ДК-12", "К-9", "F-3", "P-8"]
const TITLES := ["Автомат", "Снайперская винтовка", "Гранатомёт", "Ручной пулемёт", "Помповый дробовик", "Боевой нож", "Осколочная граната", "Импульсная граната"]
const PRICES := [0, 350, 450, 300, 180, 0, 45, 70]
const STARTING_GRENADES := 1  # per type, once at match start
const GRENADE_LIMIT := 3
const THROW_SPEED := 24.0
const THROW_LIFT := 2.5
const GRENADE_LIFE := 4.0
const THROW_GRAVITY := 18.0
const THROW_TIME := .55
const RELEASE_TIME := .18
const SCOPE_FOV := 22.0
const PELLETS := 9
const RELOAD := [0., 2.15, 3.2, 3.5, 1.95]
const SPREAD := [Vector2.ZERO, Vector2(.022, .0007), Vector2(.009, .002), Vector2(.018, .006), Vector2(.084, .054)]
const KICK := [1., 1.85, 1.55, .91, 1.45]
const PITCH := [1., .66, .52, .87, .71]
# Fixed combat stats are excluded from the equipment grid. Rates are the
# arithmetic midpoints of the former stock and fully upgraded rates.
const DAMAGE := {
	Kind.SNIPER: 115., Kind.LAUNCHER: 135., Kind.LMG: 19., Kind.SHOTGUN: 16.,
}
const RATE := {Kind.SNIPER: 1.425, Kind.LAUNCHER: 1.275, Kind.LMG: 18., Kind.SHOTGUN: 2.1}
# Hand grenades use the midpoint of each former stock-to-maximum interval.
const FIXED_STATS := {
	Kind.KNIFE: {P.DAMAGE: 72., P.RATE: 2., P.PENETRATION: 8., P.RANGE: 2.15},
	Kind.FRAG: {P.DAMAGE: 165., P.PENETRATION: 10., RADIUS: 6.75},
	Kind.PULSE: {P.DAMAGE: 145., P.PENETRATION: 72.5, RADIUS: 5.},
}
# Pairs hold the base value and the gain at maximum rank.
const STATS := {
	Kind.SNIPER: {
		P.PENETRATION: Vector2(48, 40), P.RANGE: Vector2(185, 115),
		P.MAGAZINE: Vector2(6, 6), P.RESERVE: Vector2(36, 36),
		P.ACCURACY: Vector2(0, .7), P.RECOIL: Vector2(0, .65)},
	Kind.LAUNCHER: {
		RADIUS: Vector2(4, 2.5), P.PENETRATION: Vector2(15, 24),
		P.RANGE: Vector2(95, 55), P.RESERVE: Vector2(8, 12)},
	Kind.LMG: {
		P.MAGAZINE: Vector2(100, 100),
		P.RESERVE: Vector2(300, 400), P.ACCURACY: Vector2(0, .68), P.RECOIL: Vector2(0, .7),
		P.PENETRATION: Vector2(6, 7), P.RANGE: Vector2(105, 65)},
	Kind.SHOTGUN: {
		P.ACCURACY: Vector2(0, .46),
		P.PENETRATION: Vector2(4, 6), P.MAGAZINE: Vector2(8, 8), P.RESERVE: Vector2(48, 48),
		P.RANGE: Vector2(32, 24), P.RECOIL: Vector2(0, .65)},
}
const TUBES := 4

var kind: int

func _init(balance: AsterBalance, weapon: int) -> void:
	kind = weapon
	configure(balance, RADIUS + 1)

static func caliber(weapon: int) -> int:
	# Same order as the five personal calibers in AsterSupply.Ammo.
	return AsterSupply.Ammo.RIFLE + weapon

func level_cap(path: int) -> int:
	return MAX_LEVEL if STATS.has(kind) and STATS[kind].has(path) else 0

func stat(path: int, preview_level := -1) -> float:
	if FIXED_STATS.has(kind):
		return FIXED_STATS[kind].get(path, 0.)
	if path == P.DAMAGE:
		return DAMAGE[kind]
	if path == P.RATE:
		return RATE.get(kind, 0.)
	if path == P.MAGAZINE and kind == Kind.LAUNCHER:
		return TUBES
	var values: Vector2 = STATS[kind].get(path, Vector2.ZERO)
	var rank := upgrade_level(path) if preview_level < 0 else preview_level
	var amount := values.x + _balance.tuning_gain(rank) * values.y
	return roundf(amount) if path == P.MAGAZINE or path == P.RESERVE else amount
