extends RefCounted

# Weather effects are independent of ballistic protection and the remote camera.
const STORM_PRICE := 1750
const STORM_TIME := 45.0
const STORM_TICK := 1.0
const STORM_DAMAGE := 4.0
const SHELTER_PROBE := .09
const SHELTER_CONFIRM := .16
const SHELTER_RADIUS := .31
const SHELTER_CEILING := 28.0

const RUN_COST := 11.
const JUMP_COST := 18.
const REST_DELAY := 1.15
const WALK_GAIN := 7.
const STILL_GAIN := 13.
const PRONE_GAIN := 19.
const RESUME := 27.
const SAFE_LANDING := 8.
const FALL_DAMAGE := 1.65
const CRAWL_SPEED := .24
const WIPE_TIME := .86

const CHASE_RADIUS := .23
const CHASE_CLEARANCE := .84
const CHASE_ARM := Vector3(.52, .16, 1.28)
const AIM_ARM := Vector3(.44, .13, 1.04)
# Free inspection orbits the torso independently of the weapon direction.
const ORBIT_DISTANCE := 3.25
const ORBIT_FOV := 49.0
const ORBIT_PITCH := -.19
const ORBIT_PITCH_MIN := -1.32
const ORBIT_PITCH_MAX := .60
const ORBIT_FOCUS := .61
const BODY_SCALE := .90
const BODY_LAYER := 1 << 18
const BIPOD_SET := .36
const BIPOD_LIFT := .32
const BIPOD_YAW := 32.0
const BIPOD_DOWN := 20.0
const BIPOD_UP := 24.0
const BIPOD_HALF_WIDTH := .18
const BIPOD_MAX_LENGTH := 1.02

# Red Canyon gallery and flight deck, facing the approaches (+Z).
const HMG_SOCKETS := [
	Vector3(-18.4, 12.324, 5.91), Vector3(-12.7, 12.324, 5.91),
	Vector3(28.75, 16.193, 7.535), Vector3(33.4, 16.193, 7.535),
]
const HMG_CAPACITY := 1000
const HMG_RESERVE := 10000
const HMG_RELOAD := 3.0
const HMG_RANGE := 250.0
const HMG_DAMAGE := 28.0
const HMG_PENETRATION := 12.0
const HMG_RATE := 13.0
const HMG_SPREAD := .0035
const HMG_YAW := 52.0
const HMG_DOWN := 35.0
const HMG_UP := 30.0
const HMG_MAGNIFICATION := 3.0
const HMG_OPTIC := "×%d" % HMG_MAGNIFICATION
