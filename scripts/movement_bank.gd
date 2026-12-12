class_name AsterMovementBank
extends RefCounted

const PLAYER := {
	&"sand": {
		&"walk": [
			preload("res://assets/audio/movement/Player/sand/walk_01.wav"),
			preload("res://assets/audio/movement/Player/sand/walk_02.wav"),
			preload("res://assets/audio/movement/Player/sand/walk_03.wav"),
			preload("res://assets/audio/movement/Player/sand/walk_04.wav"),
			preload("res://assets/audio/movement/Player/sand/walk_05.wav"),
			preload("res://assets/audio/movement/Player/sand/walk_06.wav"),
		],
		&"run": [
			preload("res://assets/audio/movement/Player/sand/run_01.wav"),
			preload("res://assets/audio/movement/Player/sand/run_02.wav"),
			preload("res://assets/audio/movement/Player/sand/run_03.wav"),
			preload("res://assets/audio/movement/Player/sand/run_04.wav"),
			preload("res://assets/audio/movement/Player/sand/run_05.wav"),
			preload("res://assets/audio/movement/Player/sand/run_06.wav"),
		],
		&"sneak": [
			preload("res://assets/audio/movement/Player/sand/sneak_01.wav"),
			preload("res://assets/audio/movement/Player/sand/sneak_02.wav"),
			preload("res://assets/audio/movement/Player/sand/sneak_03.wav"),
			preload("res://assets/audio/movement/Player/sand/sneak_04.wav"),
		],
		&"jump": [
			preload("res://assets/audio/movement/Player/sand/jump_01.wav"),
			preload("res://assets/audio/movement/Player/sand/jump_02.wav"),
		],
		&"land": [
			preload("res://assets/audio/movement/Player/sand/land_01.wav"),
			preload("res://assets/audio/movement/Player/sand/land_02.wav"),
			preload("res://assets/audio/movement/Player/sand/land_03.wav"),
		],
	},
	&"metal": {
		&"walk": [
			preload("res://assets/audio/movement/Player/metal/walk_01.wav"),
			preload("res://assets/audio/movement/Player/metal/walk_02.wav"),
			preload("res://assets/audio/movement/Player/metal/walk_03.wav"),
			preload("res://assets/audio/movement/Player/metal/walk_04.wav"),
			preload("res://assets/audio/movement/Player/metal/walk_05.wav"),
			preload("res://assets/audio/movement/Player/metal/walk_06.wav"),
		],
		&"run": [
			preload("res://assets/audio/movement/Player/metal/run_01.wav"),
			preload("res://assets/audio/movement/Player/metal/run_02.wav"),
			preload("res://assets/audio/movement/Player/metal/run_03.wav"),
			preload("res://assets/audio/movement/Player/metal/run_04.wav"),
			preload("res://assets/audio/movement/Player/metal/run_05.wav"),
			preload("res://assets/audio/movement/Player/metal/run_06.wav"),
		],
		&"sneak": [
			preload("res://assets/audio/movement/Player/metal/sneak_01.wav"),
			preload("res://assets/audio/movement/Player/metal/sneak_02.wav"),
			preload("res://assets/audio/movement/Player/metal/sneak_03.wav"),
			preload("res://assets/audio/movement/Player/metal/sneak_04.wav"),
		],
		&"jump": [
			preload("res://assets/audio/movement/Player/metal/jump_01.wav"),
			preload("res://assets/audio/movement/Player/metal/jump_02.wav"),
		],
		&"land": [
			preload("res://assets/audio/movement/Player/metal/land_01.wav"),
			preload("res://assets/audio/movement/Player/metal/land_02.wav"),
			preload("res://assets/audio/movement/Player/metal/land_03.wav"),
		],
	},
	&"concrete": {
		&"walk": [
			preload("res://assets/audio/movement/Player/concrete/walk_01.wav"),
			preload("res://assets/audio/movement/Player/concrete/walk_02.wav"),
			preload("res://assets/audio/movement/Player/concrete/walk_03.wav"),
			preload("res://assets/audio/movement/Player/concrete/walk_04.wav"),
			preload("res://assets/audio/movement/Player/concrete/walk_05.wav"),
			preload("res://assets/audio/movement/Player/concrete/walk_06.wav"),
		],
		&"run": [
			preload("res://assets/audio/movement/Player/concrete/run_01.wav"),
			preload("res://assets/audio/movement/Player/concrete/run_02.wav"),
			preload("res://assets/audio/movement/Player/concrete/run_03.wav"),
			preload("res://assets/audio/movement/Player/concrete/run_04.wav"),
			preload("res://assets/audio/movement/Player/concrete/run_05.wav"),
			preload("res://assets/audio/movement/Player/concrete/run_06.wav"),
		],
		&"sneak": [
			preload("res://assets/audio/movement/Player/concrete/sneak_01.wav"),
			preload("res://assets/audio/movement/Player/concrete/sneak_02.wav"),
			preload("res://assets/audio/movement/Player/concrete/sneak_03.wav"),
			preload("res://assets/audio/movement/Player/concrete/sneak_04.wav"),
		],
		&"jump": [
			preload("res://assets/audio/movement/Player/concrete/jump_01.wav"),
			preload("res://assets/audio/movement/Player/concrete/jump_02.wav"),
		],
		&"land": [
			preload("res://assets/audio/movement/Player/concrete/land_01.wav"),
			preload("res://assets/audio/movement/Player/concrete/land_02.wav"),
			preload("res://assets/audio/movement/Player/concrete/land_03.wav"),
		],
	},
}

const GEAR := {
	&"crouch": [
		preload("res://assets/audio/movement/Player/gear/crouch_01.wav"),
		preload("res://assets/audio/movement/Player/gear/crouch_02.wav"),
	],
	&"stand": [
		preload("res://assets/audio/movement/Player/gear/stand_01.wav"),
		preload("res://assets/audio/movement/Player/gear/stand_02.wav"),
	],
}

const BUGS := {
	&"scuttle": [
		preload("res://assets/audio/movement/Bugs/ground/scuttle_01.wav"),
		preload("res://assets/audio/movement/Bugs/ground/scuttle_02.wav"),
		preload("res://assets/audio/movement/Bugs/ground/scuttle_03.wav"),
		preload("res://assets/audio/movement/Bugs/ground/scuttle_04.wav"),
		preload("res://assets/audio/movement/Bugs/ground/scuttle_05.wav"),
	],
	&"carapace": [
		preload("res://assets/audio/movement/Bugs/ground/carapace_01.wav"),
		preload("res://assets/audio/movement/Bugs/ground/carapace_02.wav"),
		preload("res://assets/audio/movement/Bugs/ground/carapace_03.wav"),
		preload("res://assets/audio/movement/Bugs/ground/carapace_04.wav"),
		preload("res://assets/audio/movement/Bugs/ground/carapace_05.wav"),
	],
	&"drag": [
		preload("res://assets/audio/movement/Bugs/ground/drag_01.wav"),
		preload("res://assets/audio/movement/Bugs/ground/drag_02.wav"),
		preload("res://assets/audio/movement/Bugs/ground/drag_03.wav"),
		preload("res://assets/audio/movement/Bugs/ground/drag_04.wav"),
		preload("res://assets/audio/movement/Bugs/ground/drag_05.wav"),
	],
	&"tank": [
		preload("res://assets/audio/movement/Bugs/ground/tank_01.wav"),
		preload("res://assets/audio/movement/Bugs/ground/tank_02.wav"),
		preload("res://assets/audio/movement/Bugs/ground/tank_03.wav"),
		preload("res://assets/audio/movement/Bugs/ground/tank_04.wav"),
		preload("res://assets/audio/movement/Bugs/ground/tank_05.wav"),
	],
	&"titan": [
		preload("res://assets/audio/movement/Bugs/ground/titan_01.wav"),
		preload("res://assets/audio/movement/Bugs/ground/titan_02.wav"),
		preload("res://assets/audio/movement/Bugs/ground/titan_03.wav"),
		preload("res://assets/audio/movement/Bugs/ground/titan_04.wav"),
		preload("res://assets/audio/movement/Bugs/ground/titan_05.wav"),
	],
}

const FLIGHT := {
	&"flyer": preload("res://assets/audio/movement/Bugs/flight/flyer_loop.wav"),
	&"kamikaze": preload("res://assets/audio/movement/Bugs/flight/kamikaze_loop.wav"),
	&"carrier": preload("res://assets/audio/movement/Bugs/flight/carrier_loop.wav"),
}
