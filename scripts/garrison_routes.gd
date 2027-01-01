extends RefCounted

# Red Canyon, metres in the collision meshes' world frame. IDs below 120 are
# shared with the brain. Keep traffic lanes separate from occupied workplaces.
const Operator := preload("res://scripts/operator_config.gd")
const Fleet := preload("res://scripts/fleet_config.gd")
const LAYER := 8192
const LANES_PER_GROUP := 3
const LANE_SPACING := .82
const EXIT_DEPTH := 3.31
const RADIUS := .29
const HEIGHT := AsterPlayer.STAND_HEIGHT
const LIFT_LOW := 160
const LIFT_HIGH := 161
const NODES := {
	2: Vector3(31.075,16.193,7.19),
	3: Vector3(-18.98,7.02,10.48), 4: Vector3(-15.47,7.02,10.54),
	5: Vector3(23.42,5.304,14.18), 6: Vector3(19.72,5.304,14.92),
	7: Vector3(-1.75,7.02,-4.55), 8: Vector3(2.69,7.105,-8.6),
	9: Vector3(-5.38,7.053,-6.92),
	10: Vector3(12.96,16.1824,3.98),
	11: Vector3(15.04,16.1824,4.62), 12: Vector3(18.24,16.1824,4.62),
	13: Vector3(14.86,16.1824,8.13), 14: Vector3(18.42,16.1824,8.13),
	15: Vector3(-10.92,7.02,9.40), 16: Vector3(25.28,5.304,13.69),
	17: Vector3(4.91,7.02,-5.88), 18: Vector3(-6.37,7.053,-13.93),
	21: Vector3(1.56,7.105,-11.94),
	# Cover under the gallery, bridge, depot, command room and clinic.
	22: Vector3(-18.19,7.02,3.65), 23: Vector3(24.22,16.1824,3.22),
	24: Vector3(-16.88,7.02,3.65), 25: Vector3(-15.52,7.02,3.65),
	26: Vector3(-14.18,7.02,3.65),
	27: Vector3(18.53,5.304,10.91), 28: Vector3(16.87,5.304,11.12),
	29: Vector3(.43,7.105,-9.76), 30: Vector3(2.68,7.105,-11.98),
	31: Vector3(-6.61,7.053,-6.98),
	32: Vector3(13.13,16.1824,1.3), 33: Vector3(14.3,16.1824,1.3),
	34: Vector3(19.28,16.1824,1.3), 35: Vector3(20.64,16.1824,1.3),
	36: Vector3(18.07,16.1824,1.3),
	37: Vector3(-12.72,7.02,3.65), 38: Vector3(21.87,5.304,11.0),
	39: Vector3(.43,7.105,-8.46), 40: Vector3(-7.59,7.053,-13.93),
	# Patient at the foot of the bed, medic beside the mattress.
	60: Vector3(-7.63,7.053,-8.327), 61: Vector3(-7.63,7.053,-10.447),
	62: Vector3(-7.63,7.053,-12.95), 63: Vector3(-6.31,7.053,-10.447),
	64: Vector3(-6.31,7.053,-12.95),
	80: Vector3(-8.97,7.053,-7.33), 81: Vector3(-8.97,7.053,-9.39),
	82: Vector3(-8.97,7.053,-11.68), 83: Vector3(-4.97,7.053,-9.50),
	84: Vector3(-4.97,7.053,-11.68),
	119: Vector3(2.69,7.105,-10.53),
	# Court. Two cross aisles clear the freighter's four support pillars.
	120: Vector3(-7.64,7.02,-3.22), 121: Vector3(-5.02,7.02,-3.22),
	122: Vector3(-2.51,7.02,-3.22), 123: Vector3(1.56,7.02,-3.22),
	124: Vector3(5.47,7.02,-3.22), 125: Vector3(11.62,7.02,-3.22),
	126: Vector3(-5.02,7.02,-.64), 127: Vector3(-2.71,7.02,-.64),
	128: Vector3(1.56,7.02,-.64), 129: Vector3(3.54,7.02,-.64),
	130: Vector3(6.76,7.02,2.01), 131: Vector3(6.76,7.02,6.65),
	132: Vector3(6.76,7.02,7.82), 133: Vector3(6.76,5.296,10.93),
	134: Vector3(6.76,5.304,11.72), 135: Vector3(10.3,5.304,11.72),
	136: Vector3(16.87,5.304,11.97), 137: Vector3(18.53,5.304,11.72),
	138: Vector3(20.76,5.304,11.72), 139: Vector3(23.42,5.304,11.72),
	140: Vector3(25.28,5.304,11.72),
	# Left-hand gate stair, upper return over the clinic, western gun deck.
	141: Vector3(-2.71,7.02,2.085), 142: Vector3(-2.71,9.633,6.37),
	143: Vector3(-2.71,9.633,7.40), 144: Vector3(-4.53,9.633,7.40),
	145: Vector3(-4.53,9.65,5.14), 146: Vector3(-5.14,9.68,1.99),
	147: Vector3(-5.14,9.68,-2.91), 148: Vector3(-6.14,9.68,-2.91),
	149: Vector3(-11.32,12.324,-2.91), 150: Vector3(-12.34,12.324,-2.91),
	151: Vector3(-12.34,12.324,3.74), 152: Vector3(-15.35,12.324,3.74),
	153: Vector3(-18.40,12.324,3.74),
	# Lift door pair and command access, around the plotter and comms chairs.
	159: Vector3(12.57,7.02,-3.82),
	160: AsterCommandLift.COURTYARD, 161: AsterCommandLift.LANDING,
	162: Vector3(16.875,16.198,-2.72), 163: Vector3(16.875,16.1824,1.97),
	164: Vector3(14.12,16.1824,1.97), 165: Vector3(14.12,16.1824,4.62),
	166: Vector3(14.12,16.1824,6.97), 167: Vector3(19.48,16.1824,1.97),
	168: Vector3(19.48,16.1824,4.62), 169: Vector3(19.48,16.1824,6.97),
	170: Vector3(20.46,16.1824,6.44), 171: Vector3(24.28,16.1824,6.44),
	172: Vector3(24.28,16.1824,4.381), 173: Vector3(26.63,16.193,4.381),
	174: Vector3(27.5,16.193,5.75), 175: Vector3(31.075,16.193,5.75),
	176: Vector3(33.40,16.193,5.75),
	# West wall, below the elevated passage. Leave both turret sockets free.
	180: Vector3(-5.02,7.02,2.24), 181: Vector3(-5.02,7.02,5.57),
	182: Vector3(-10.92,7.02,4.35), 183: Vector3(-12.72,7.02,4.35),
	184: Vector3(-14.18,7.02,4.35), 185: Vector3(-15.52,7.02,4.35),
	186: Vector3(-16.88,7.02,4.35), 187: Vector3(-19.18,7.02,4.35),
	188: Vector3(-19.18,7.02,6.78), 189: Vector3(-15.47,7.02,6.78),
	190: Vector3(-10.92,7.02,6.78),
	# Actual depot portal and treatment aisle. Keep entrances unoccupied.
	191: Vector3(1.56,7.02,-5.66), 192: Vector3(1.56,7.105,-7.48),
	193: Vector3(1.56,7.105,-8.60), 194: Vector3(1.56,7.105,-10.53),
	195: Vector3(-7.64,7.053,-5.53), 196: Vector3(-7.64,7.053,-7.03),
	197: Vector3(-7.04,7.053,-8.33), 198: Vector3(-6.97,7.053,-9.44),
	199: Vector3(-6.97,7.053,-10.45), 200: Vector3(-6.97,7.053,-11.68),
	201: Vector3(-6.97,7.053,-12.95), 202: Vector3(-6.97,7.053,-7.02),
	203: Vector3(1.56,7.105,-11.11),
	204: Vector3(-7.64,7.02,-1.47), 205: Vector3(-5.02,7.02,-1.47),
}
const LANES := [
	[120,121,122,123,124], [59,125,159,160,161,162,163],
	[120,204,205,121], [205,126,127,128,129], [122,127,141,142,143,144,145,146,147,148,149,150,151,152,153],
	[123,128], [124,129], [175,2], [153,0], [152,19], [153,19],
	[126,180,181,182,183,184,185,186,187,188,3], [185,189,4], [182,190,15],
	[183,37], [184,26], [185,25], [186,24], [187,22],
	[129,130,131,132,133,134,135,136,137,138,139,140,16],
	[136,28], [137,27], [138,38], [137,6], [139,5],
	[163,164,165,166,169,168,167,163], [164,32], [164,33], [167,34], [167,35],
	[167,36], [165,10], [165,11], [168,12], [166,13], [169,14],
	[169,170,171,172,173,174,175,176,1], [172,23], [175,20],
	[122,7], [124,17], [123,191,192,193,194,203,21],
	[193,8,119,194], [193,39], [194,29], [203,30],
	[120,195,196,197,198,199,200,201], [196,202,9], [196,80],
	[197,60], [198,81], [199,61], [200,82], [201,62], [199,63], [201,64],
	[198,83], [200,84], [201,18], [201,40], [196,31],
]
const BEDS := [
	Vector3(-9.114,7.92,-8.327), Vector3(-9.114,7.92,-10.447), Vector3(-9.114,7.92,-12.95),
	Vector3(-4.827,7.92,-10.447), Vector3(-4.827,7.92,-12.95),
]

class Soldier extends CharacterBody3D:
	signal hit(amount: float, penetration: float)
	var alive := true
	var transit := 0.
	var contact := KinematicCollision3D.new()

	func damage(amount: float, penetration := 0.) -> void:
		if alive:
			hit.emit(amount, penetration)

var _lift: AsterCommandLift
var _capsule := CapsuleShape3D.new()
var _points := PackedVector3Array()
var _edges := PackedInt32Array()


static func threshold(pad: Vector3, lane: int) -> Vector3:
	return pad + Vector3((lane-1)*LANE_SPACING,.30,.72)


func setup(game: Node, pad := Vector3(8.35,7.02,-4.55)) -> Dictionary:
	_lift = game.command_lift
	_capsule.radius = RADIUS
	_capsule.height = HEIGHT
	_points.resize(206)
	_points.fill(Vector3.ZERO)
	_edges.clear()
	for id: int in NODES:
		_points[id] = NODES[id]
	for lane: Array in LANES:
		for i in range(1,lane.size()):
			_link(lane[i-1],lane[i])
	# Keep all permanent edges outside the landed hull and ramp. Three
	# parallel exits finish on the ground, then join the transverse aisles.
	for row in 3:
		for col in 6:
			var id := 41 + row*6 + col
			var x := col-1 if col < 3 else col-7
			_points[id] = pad + Vector3(x*LANE_SPACING,0,EXIT_DEPTH + row*.92)
			if col != 0 and col != 3:
				_link(id,id-1)
			if row:
				_link(id,id-6)
		_link(41+row*6,46+row*6)
		_link(44+row*6,129)
	_points[59] = Vector3(11.62,7.02,-1.79)
	_link(43,59)
	_link(44,124)
	_link(53,130)
	_link(58,130)
	# Waiting along the sides of the covered west and east passages.
	for i in 10:
		_points[100+i] = Vector3(-16.37+i*.87,7.02,5.38)
		_link(100+i,181 if i >= 8 else clampi(186-roundi((i*.87+.51)/1.34),182,186))
	for i in 5:
		_points[110+i] = Vector3(8.81,7.02,1.58+i*.94)
		_link(110+i,130 if i < 3 else 131)
	for i in 4:
		_points[115+i] = Vector3(-5.71,7.02,-.64+i*1.1)
		_link(115+i,126 if i < 2 else 180)
	var looks := PackedVector3Array()
	looks.resize(_points.size())
	for i in 2:
		var socket: Vector3 = Operator.HMG_SOCKETS[3*i]
		_points[i] = socket + Vector3.FORWARD * 1.27
		_points[19+i] = socket + Vector3(1.15 if i == 0 else -1.15,0,-.92)
		looks[i] = socket + Vector3.UP
		looks[19+i] = socket + Vector3.UP * .68
	for i in range(2,looks.size()):
		if i not in [19,20]:
			looks[i] = _points[i] + Vector3(0,1.48,4)
	for i in [8,119]:
		looks[i] = _points[i] + Vector3(.72,.368,0)
	looks[9] = BEDS[0] + Vector3.UP * .32
	looks[18] = _points[199] + Vector3.UP * 1.35
	looks[10] = Fleet.RACK - Vector3.UP * .32
	looks[11] = _points[11] + Vector3(.62,.96,0)
	looks[12] = _points[12] + Vector3(-.62,.96,0)
	for i in [13,14]:
		looks[i] = _points[i] + Vector3(0,.92,.62)
	looks[21] = Vector3(1.56,8.17,-12.45)
	for i in BEDS.size():
		var feet := Vector3.RIGHT if i < 3 else Vector3.LEFT
		looks[60+i] = _points[60+i] + feet
		looks[80+i] = BEDS[i] - feet * .3 + Vector3.UP * .28
	return {"points":_points, "looks":looks, "edges":_edges, "beds":PackedVector3Array(BEDS), "bed_count":BEDS.size()}


func _link(a: int, b: int) -> void:
	_edges.append(a)
	_edges.append(b)


func create_body(parent: Node3D, at: Vector3) -> Soldier:
	var body := Soldier.new()
	body.collision_layer = LAYER
	body.collision_mask = AsterArt.SOLID | AsterArt.ACCESS | AsterArt.OPERATOR_BARRIER | AsterArt.TANK | AsterArt.PLAYER | LAYER
	body.floor_snap_length = .45
	body.floor_constant_speed = true
	var shape := CollisionShape3D.new()
	shape.shape = _capsule
	shape.position.y = HEIGHT * .5
	body.add_child(shape)
	parent.add_child(body)
	body.global_position = at
	return body


func _travel(body: Soldier, target: Vector3, delta: float) -> void:
	# Same non-walkable link as the player. Never warp a stalled walker.
	body.velocity = Vector3.ZERO
	if _lift._left > 0.:
		return
	body.transit += delta
	if body.transit < AsterCommandLift.TRANSIT_TIME:
		return
	var pose := body.global_transform
	# Two-way traffic can occupy both door centres. Verify a side exit
	# with the same capsule before allowing the lift to deliver anyone.
	for dx: float in [0.,.78,-.78]:
		pose.origin = target + Vector3.RIGHT * dx
		if body.test_move(pose,Vector3.ZERO,body.contact,body.safe_margin,true):
			continue
		if body.test_move(pose,Vector3.DOWN * .24,body.contact) and body.contact.get_normal().y > .69:
			body.global_position = pose.origin
			body.transit = 0.
			return


func move(body: Soldier, target: Vector3, speed: float, delta: float) -> void:
	if not body.alive or delta <= 0.:
		return
	var at := body.global_position
	if (target == _points[LIFT_HIGH] and at.distance_squared_to(_points[LIFT_LOW]) < .16 \
			or target == _points[LIFT_LOW] and at.distance_squared_to(_points[LIFT_HIGH]) < .16):
		_travel(body,target,delta)
		return
	body.transit = 0.
	var offset := AsterArt.horizontal(target - at)
	var motion := offset.limit_length(speed * delta)
	# Scene bodies move sequentially. Allow for the opposite walker still
	# advancing by a frame before Jolt has published both transforms.
	if not motion.is_zero_approx() and body.test_move(body.global_transform,motion*2.,body.contact):
		var other := body.contact.get_collider() as Soldier
		# Stationary patients need no extra gap. Let move_and_slide handle
		# close approaches and overtaking without pinning the treatment aisle.
		if other and motion.dot(other.velocity) < 0.:
			motion = Vector3.ZERO
	# Protect approaches at missing wall bays. Sweep the actual capsule
	# ahead only as far as the waypoint. At a stop, the wall beyond it
	# must not be sampled as the floor of the remaining step.
	if at.z >= 7.5 and at.y < 8. and not motion.is_zero_approx():
		var pose := body.global_transform
		pose.origin += offset.limit_length(.38) + Vector3.UP * .29
		if not body.test_move(pose, Vector3.DOWN * .82, body.contact) or body.contact.get_normal().y < .69:
			motion = Vector3.ZERO
	var vy := 0. if body.is_on_floor() else body.velocity.y - 18. * delta
	body.velocity = Vector3(motion.x / delta,vy,motion.z / delta)
	body.move_and_slide()
