extends RefCounted
## Matching dimensions for the deck, the flight controllers and the tactical plot.

const LOADER_COLUMNS := 5
const LOADER_PITCH := Vector3(1.78, .425, 2.19)
const LOADER_BERTH := Vector3(1.57, .41, 1.16)
const LOADER_PORT := Vector3(0, .54, 3.42)
const ENGINEER_PITCH := 1.49
const HULL_SCALE := [.77, .77, 1.77, 1.12]
const DETAIL_RANGE := [35.0, 35.0, 74.0, 72.0]
const HANDOFF_TIME := .23
const SCOUT_BERTH := Vector3(31.3, 17.25, 3.10)

const PRICE := 1500
# Machines bus. Base level (dB), unit distance and cutoff (m).
const ENGINE_PROFILE := Vector3(-9.0, 29.0, 196.0)
const ONBOARD_TRIM := -14.0
const SOUND_SPEED := 343.0
const PATROL_TIME := 120.0
const REFUEL_TIME := 18.0
const PATROL_RADIUS := 96.0
# Keep the focus inside the orbit, clear of the straight-down camera pole.
const PAN_RADIUS := 28.0
const PATROL_HEIGHT := 58.0
const TRAVEL_SPEED := 44.0
const PATROL_SPEED := 6.0
const CLIMB_SPEED := 10.0
const RECALL_IN_STORM := true
const AIRSPACE := Rect2(-88, -30, 176, 680)
const SENSOR_FOV := 50.0
const MIN_ZOOM := .5
const MAX_ZOOM := 10.0
const ZOOM_STEPS := [MIN_ZOOM, .6, .8, 1., 1.25, 1.6, 2., 2.5, 3.2, 4., 5., 6.3, 8., MAX_ZOOM]
const SIGNAL_LOSS := .65
const SCAN_PERIOD := .10
const CONTACT_MEMORY := 12.0
const MAX_SCAN_RANGE := 148.0

const RACK := Vector3(12.38, 17.45, 3.98)
const PREVIEW_SIZE := Vector2i(256, 144)
const PREVIEW_INTERVAL := .15
const PREVIEW_DISTANCE := 9.0
const CHANNELS := [
	["Двор", Vector3(23, 30, -12), Vector3(1, 7, -4), 54.0],
	["Ворота бункера", Vector3(4, 17, 3.5), Vector3(10.35, 7.7, -7.3), 54.0],
	["Западный фланг", Vector3(-31, 26, 10), Vector3(-22, 0, 45), 58.0],
	["Восточный фланг", Vector3(33, 26, 10), Vector3(20, 0, 43), 58.0],
	["Перед стеной", Vector3(0, 26, 4), Vector3(0, 1, 25), 59.0],
	["Дальнее поле", Vector3(21, 26, 9), Vector3(3, 0, 145), 30.0],
]
