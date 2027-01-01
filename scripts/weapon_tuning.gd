extends AsterTuning

# Shared armory catalog. Rifle stats still come from AsterRifleTuning and balance.tres.
enum Kind { RIFLE, SNIPER, LAUNCHER, LMG, SHOTGUN, KNIFE, FRAG, PULSE }
const P = AsterRifleTuning.Path
const RADIUS := P.RANGE + 1
const Products := preload("res://scripts/products.gd")
const IDS := Products.WEAPONS
static var NAMES := IDS.map(Products.title)
static var CODES := IDS.map(Products.code)
static var TITLES := IDS.map(Products.category)
static var COMPACT := IDS.map(Products.compact)
const PRICES := [0, 350, 450, 300, 180, 0, 45, 70]
const STARTING_GRENADES := 1  # per type, once at match start
const GRENADE_LIMIT := 3
const THROW_SPEED := 24.0
const THROW_LIFT := 2.5
const GRENADE_LIFE := 4.0
const THROW_GRAVITY := 18.0
const THROW_TIME := .55
const RELEASE_TIME := .18
const SNIPER_POWER := 8.
# The operator plays all 59 frames of L96A1 "shots" over one firing cycle.
# Its Action track also times the crew bolt and both sets of mechanical cues.
const SNIPER_RATE := .65
const SNIPER_FRAME := 1. / (59. * SNIPER_RATE)
const SNIPER_LIFT := 18. * SNIPER_FRAME
const SNIPER_FEED := 30. * SNIPER_FRAME
const SNIPER_RELEASE := 44. * SNIPER_FRAME
const LMG_POWER := 2.
const LAUNCHER_POWER := 1.6
const PELLETS := 9
# STCS PKM at 30 Hz. Only the empty take includes the charging stroke.
const LMG_RETAINED := 270. / 30.
const RELOAD := [0., 2.45, 2.90, 331. / 30., 2.20]
const SPREAD := [Vector2(.0085, .0031), Vector2(.022, .0007), Vector2(.009, .002), Vector2(.018, .006), Vector2(.084, .054)]
const KICK := [1., 1.85, 1.55, .91, 1.45]
# Radians before weapon-specific scaling. Higher rates return to centre faster.
const ADS_KICK := .021
const ADS_LIMIT := .068
const ADS_VIEW_RETURN := 7.5
const ADS_WEAPON_RETURN := 12.0
const PITCH := [1., .66, .52, .87, .71]
# Former armory midpoints except for the SV-12 cycle and DK-12 shell and cadence.
const LAUNCHER_CAPACITY := 1
const FIXED_STATS := {
	Kind.SNIPER: {
		P.DAMAGE: 125., P.RATE: SNIPER_RATE, P.PENETRATION: 68., P.RANGE: 242.5,
		P.MAGAZINE: 10, P.RESERVE: 50, P.ACCURACY: .35, P.RECOIL: .325},
	Kind.LAUNCHER: {
		P.DAMAGE: 145., P.RATE: 1.275, P.PENETRATION: 27., P.RANGE: 122.5,
		P.MAGAZINE: LAUNCHER_CAPACITY, P.RESERVE: 20, RADIUS: 5.25},
	Kind.LMG: {
		P.DAMAGE: 19., P.RATE: 18., P.PENETRATION: 9.5, P.RANGE: 137.5,
		P.MAGAZINE: 500, P.RESERVE: 2500, P.ACCURACY: .34, P.RECOIL: .35},
	Kind.SHOTGUN: {
		P.DAMAGE: 24., P.RATE: 4., P.PENETRATION: 7., P.RANGE: 44.,
		P.MAGAZINE: 12, P.RESERVE: 70, P.ACCURACY: .23, P.RECOIL: .325},
	Kind.KNIFE: {P.DAMAGE: 72., P.RATE: 2., P.PENETRATION: 8., P.RANGE: 2.15},
	Kind.FRAG: {P.DAMAGE: 165., P.PENETRATION: 10., RADIUS: 6.75},
	Kind.PULSE: {P.DAMAGE: 145., P.PENETRATION: 72.5, RADIUS: 5.},
}

var kind: int
var enhanced := false

func _init(balance: AsterBalance, weapon: int) -> void:
	kind = weapon
	configure(balance, RADIUS + 1)

# Camera and AI use the same weapon settings. Aim is a blend from
# hip fire to fully aligned sights, independent of world-space targeting.
static func spread_cone(weapon: int, tuning: AsterTuning, aim: float) -> float:
	var limits: Vector2 = SPREAD[weapon]
	return lerpf(limits.x, limits.y, aim) * (1. - tuning.stat(P.ACCURACY))

static func reload_duration(weapon: int, balance: AsterBalance, retained := false) -> float:
	if weapon == Kind.LMG and retained:
		return LMG_RETAINED
	return balance.rifle_reload if weapon == Kind.RIFLE else RELOAD[weapon]

static func reload_remaining(seconds: float, delta: float) -> float:
	# Round-off at a whole-tick boundary must not add another physics step.
	var left := seconds - delta
	return 0. if left <= .00001 else left

static func sight_return(kick: float, delta: float) -> float:
	return maxf(0., (kick + .001) * exp(-ADS_VIEW_RETURN * delta) - .001)

static func sight_rise(previous: float, scale: float, aim: float) -> float:
	var kick := lerpf(.022, ADS_KICK, aim)
	var limit := lerpf(.046, ADS_LIMIT, aim)
	return minf(previous + kick * scale, limit * scale)

static func caliber(weapon: int) -> int:
	# Same order as the five personal calibers in AsterSupply.Ammo.
	return AsterSupply.Ammo.RIFLE + weapon

func level_cap(_path: int) -> int:
	return 0

static func model_rank(weapon: int, path: int) -> int:
	if weapon < Kind.SNIPER or weapon > Kind.SHOTGUN or path in [P.RATE, P.DAMAGE]:
		return 0
	if weapon == Kind.LAUNCHER and path == P.MAGAZINE:
		return 0
	return AsterRifleTuning.MODEL_RANK if FIXED_STATS[weapon].has(path) else 0

func visual_rank(path: int) -> float:
	return model_rank(kind, path)

func stat(path: int, _preview_level := -1) -> float:
	var fixed: float = FIXED_STATS[kind].get(path, 0.)
	if enhanced and kind <= Kind.SHOTGUN:
		return preload("res://scripts/personal_ammo.gd").adjust(kind, path, fixed)
	return fixed
