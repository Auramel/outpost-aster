extends RefCounted

# Red Canyon, metres in the collision meshes' world frame. The first nodes
# are the permanent posts. Service ranges are shared with the native director.
const Operator := preload("res://scripts/operator_config.gd")
const Rest := preload("res://scripts/garrison_rest.gd")
const Fleet := preload("res://scripts/fleet_config.gd")
const LAYER := AsterArt.CREW
const LANES_PER_GROUP := AsterGarrison.LANES_PER_GROUP
const FIX := AsterGarrison.FIX
const ISSUE := AsterGarrison.ISSUE
const COVER := AsterGarrison.COVER
const LAND := AsterGarrison.LAND
const WAIT := AsterGarrison.WAIT
const LANE_SPACING := .82
const EXIT_DEPTH := 3.31
const RADIUS := .29
const HEIGHT := AsterPlayer.STAND_HEIGHT
const LIFT_LOW := 160
const LIFT_HIGH := 161
const NODES := {
	2: Vector3(31.075,16.193,7.19),
	3: Vector3(-18.98,7.02,10.48),
	# Rest centred between the two heavy guns on the western gallery.
	4: (Operator.HMG_SOCKETS[0]+Operator.HMG_SOCKETS[1])*.5 + Rest.GUNNER_OFFSET,
	5: Vector3(23.42,5.304,14.18),
	6: Vector3(0.,9.633,12.75) + Rest.GUNNER_OFFSET, # Gate axis
	7: Vector3(-1.75,7.02,-4.55), 8: Vector3(2.61,7.111,-8.6155),
	9: Vector3(-5.38,7.053,-6.92),
	10: Vector3(12.96,16.1824,3.98),
	11: Vector3(15.04,16.1824,4.62), 12: Vector3(16.55,16.1824,8.13),
	13: Vector3(14.86,16.1824,8.13), 14: Vector3(18.42,16.1824,8.13),
	15: Vector3(-10.92,7.02,9.40), 16: Vector3(25.28,5.304,13.69),
	17: Vector3(4.91,7.02,-5.88), 18: Vector3(-6.37,7.053,-13.93),
	# Outwork riflemen, west then east in each pair.
	19: Vector3(-26.22,2.444,16.27), 20: Vector3(5.10,2.444,21.44),
	21: Vector3(-19.33,2.444,19.45), 22: Vector3(11.36,2.444,22.29),
	23: Vector3(-7.73,2.444,20.75), 24: Vector3(24.34,2.444,21.98),
	25: Vector3(-5.00,2.444,20.95), 26: Vector3(30.91,2.444,19.26),
	ISSUE: Vector3(1.56,7.105,-11.94),
	# Cover under the gallery, bridge, depot, command room and clinic.
	30: Vector3(-18.19,7.02,3.65), 31: Vector3(24.22,16.1824,3.22),
	32: Vector3(-16.88,7.02,3.65), 33: Vector3(-15.52,7.02,3.65),
	34: Vector3(-14.18,7.02,3.65),
	35: Vector3(18.53,5.304,10.91), 36: Vector3(16.87,5.304,11.12),
	37: Vector3(.43,7.105,-9.76), 38: Vector3(2.68,7.105,-11.98),
	39: Vector3(-6.61,7.053,-6.98),
	40: Vector3(13.13,16.1824,1.3), 41: Vector3(14.3,16.1824,1.3),
	42: Vector3(19.28,16.1824,1.3), 43: Vector3(20.64,16.1824,1.3),
	44: Vector3(18.07,16.1824,1.3),
	45: Vector3(-12.72,7.02,3.65), 46: Vector3(21.87,5.304,11.0),
	47: Vector3(.43,7.105,-8.46), 48: Vector3(-7.59,7.053,-13.93),
	49: Vector3(-19.08,7.02,3.54), 50: Vector3(-15.27,7.02,5.51),
	51: Vector3(-13.94,7.02,5.51), 52: Vector3(-10.08,7.02,5.51),
	53: Vector3(14.03,5.304,10.94), 54: Vector3(15.39,5.304,10.94),
	55: Vector3(19.85,5.304,10.96), 56: Vector3(24.22,5.304,10.48),
	# Patient at the foot of the bed, medic beside the mattress.
	60: Vector3(-7.63,7.053,-8.327), 61: Vector3(-7.63,7.053,-10.447),
	62: Vector3(-7.63,7.053,-12.95), 63: Vector3(-6.31,7.053,-10.447),
	64: Vector3(-6.31,7.053,-12.95),
	80: Vector3(-8.97,7.053,-7.33), 81: Vector3(-8.97,7.053,-9.39),
	82: Vector3(-8.97,7.053,-11.68), 83: Vector3(-4.97,7.053,-9.50),
	84: Vector3(-4.97,7.053,-11.68),
	119: Vector3(2.61,7.111,-10.5305),
	# Court. Two cross aisles clear the freighter's four support pillars.
	120: Vector3(-7.64,7.02,-3.22), 121: Vector3(-5.02,7.02,-3.22),
	122: Vector3(-2.51,7.02,-3.22), 123: Vector3(1.56,7.02,-3.22),
	124: Vector3(5.47,7.02,-3.22), 125: Vector3(11.62,7.02,-3.22),
	126: Vector3(-5.02,7.02,-.64), 127: Vector3(-3.72,7.02,-.64),
	128: Vector3(1.56,7.02,-.64), 129: Vector3(3.54,7.02,-.64),
	130: Vector3(6.76,7.02,2.01), 131: Vector3(6.76,7.02,6.65),
	132: Vector3(6.76,7.02,7.82), 133: Vector3(6.76,5.296,10.93),
	134: Vector3(6.76,5.304,11.72), 135: Vector3(10.3,5.304,11.72),
	136: Vector3(16.87,5.304,11.97), 137: Vector3(18.53,5.304,11.72),
	138: Vector3(20.76,5.304,11.72), 139: Vector3(23.42,5.304,11.72),
	140: Vector3(25.28,5.304,11.72),
	# Left-hand gate stair, upper return over the clinic, western gun deck.
	141: Vector3(-3.72,7.02,2.085), 142: Vector3(-3.72,9.633,6.37),
	143: Vector3(-3.72,9.633,7.40), 144: Vector3(-4.68,9.633,7.40),
	145: Vector3(-4.68,9.65,5.14), 146: Vector3(-5.14,9.68,1.99),
	147: Vector3(-5.14,9.68,-2.91), 148: Vector3(-6.14,9.68,-2.91),
	149: Vector3(-11.32,12.324,-2.91), 150: Vector3(-12.34,12.324,-2.91),
	151: Vector3(-12.34,12.324,3.74), 152: Vector3(-15.55,12.324,3.74),
	153: Vector3(-18.40,12.324,3.74),
	# Approach the middle chair from the gap to its left.
	57: Vector3(16.11,16.1824,7.16),
	# Lift door pair and command access around the plotter.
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
	188: Vector3(-19.18,7.02,6.78), 189: Vector3(0,9.633,7.4),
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
	# Additional waiting points in the sheltered passages.
	225: Vector3(-20.12,7.02,4.99), 226: Vector3(11.02,5.304,11.02),
	227: Vector3(-20.4,7.02,6.12), 228: Vector3(14.66,5.304,10.92),
	229: Vector3(-14.51,7.02,6.17), 230: Vector3(15.85,5.304,11.02),
	231: Vector3(-11.98,7.02,6.17), 232: Vector3(24.39,5.304,9.43),
	# West flight and aisles behind the T-1 mounts.
	233: Vector3(-13.156,7.02,6.78), 234: Vector3(-13.156,7.02,10.55),
	235: Vector3(-13.156,7.01168,11.3344), 236: Vector3(-13.156,2.444,18.8744),
	237: Vector3(-13.156,2.444,19.72), 238: Vector3(-15.02,2.444,19.72),
	239: Vector3(-15.02,2.444,17.33), 240: Vector3(-18.93,2.444,17.05),
	241: Vector3(-21.34,2.444,16.5), 242: Vector3(-22.50,2.444,15.46),
	243: Vector3(-24.4,2.444,15.08), 244: Vector3(-11.38,2.444,19.72),
	245: Vector3(-11.38,2.444,18.06), 246: Vector3(-8.14,2.444,18.06),
	247: Vector3(-5.09,2.444,18.72),
	# East flight and aisles.
	248: Vector3(17.576,5.304,11.97), 249: Vector3(17.576,5.304,15.22),
	250: Vector3(17.576,5.29568,16.16), 251: Vector3(17.576,2.444,20.9856),
	252: Vector3(17.576,2.444,21.86), 253: Vector3(15.71,2.444,21.86),
	254: Vector3(15.71,2.444,19.68), 255: Vector3(11.12,2.444,19.39),
	256: Vector3(5.15,2.444,18.84), 257: Vector3(19.305,2.444,21.86),
	258: Vector3(19.305,2.444,19.60), 259: Vector3(24.36,2.444,19.00),
	260: Vector3(27.5,2.444,18.08), 261: Vector3(30.58,2.444,17.21),
}
const LANES := [
	[120,121,122,123,124], [LAND+18,125,159,160,161,162,163],
	[120,204,205,121], [205,126,127,128,129], [122,127,141,142,143,144,145,146,147,148,149,150,151,152,153],
	[123,128], [124,129], [175,2], [153,0], [152,FIX], [153,FIX],
	[126,180,181,182,183,184,185,186,187,188,3], [152,4], [182,190,15],
	[183,45], [184,34], [185,33], [186,32], [187,30],
	[129,130,131,132,133,134,135,136,137,138,139,140,16],
	[136,36], [137,35], [139,46], [143,189,6], [139,5],
	[163,164,165,166,169,168,167,163], [164,40], [164,41], [167,42], [167,43],
	[167,44], [165,10], [165,11], [166,57,169], [57,12], [166,13], [169,14],
	[169,170,171,172,173,174,175,176,1], [172,31], [175,FIX+1],
	[122,7], [124,17], [123,191,192,193,194,203,ISSUE],
	[193,8,119,194], [193,47], [194,37], [203,38],
	[120,195,196,197,198,199,200,201], [196,202,9], [196,80],
	[197,60], [198,81], [199,61], [200,82], [201,62], [199,63], [201,64],
	[198,83], [200,84], [201,18], [201,48], [196,39],
	[187,49], [185,50], [184,51], [182,52],
	[135,53], [136,54], [138,55], [139,56],
	[187,225], [135,226], [188,227], [136,228],
	[184,229], [136,230], [183,231], [139,232],
	[190,233,234,235,236,237,238,239,240,241,242,243,19],
	[240,21],
	[237,244,245,246,247,25],
	[246,23],
	[136,248,249,250,251,252,253,254,255,256,20],
	[255,22],
	[252,257,258,259,260,261,26],
	[259,24],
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
	_points.resize(262)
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
			var id := LAND + row*6 + col
			var x := col-1 if col < 3 else col-7
			_points[id] = pad + Vector3(x*LANE_SPACING,0,EXIT_DEPTH + row*.92)
			if col != 0 and col != 3:
				_link(id,id-1)
			if row:
				_link(id,id-6)
		_link(LAND+row*6,LAND+5+row*6)
		_link(LAND+3+row*6,129)
	_points[LAND+18] = Vector3(11.62,7.02,-1.79)
	_link(LAND+2,LAND+18)
	_link(LAND+3,124)
	_link(LAND+12,130)
	_link(LAND+17,130)
	# Waiting along the sides of the covered west and east passages.
	for i in 10:
		_points[WAIT+i] = Vector3(-16.37+i*.87,7.02,5.38)
		_link(WAIT+i,181 if i >= 8 else clampi(186-roundi((i*.87+.51)/1.34),182,186))
	for i in 5:
		_points[WAIT+10+i] = Vector3(8.81,7.02,1.58+i*.94)
		_link(WAIT+10+i,130 if i < 3 else 131)
	for i in 4:
		_points[WAIT+15+i] = Vector3(-5.71,7.02,-.64+i*1.1)
		_link(WAIT+15+i,126 if i < 2 else 180)
	var looks := PackedVector3Array()
	looks.resize(_points.size())
	for i in 2:
		var socket: Vector3 = Operator.HMG_SOCKETS[3*i]
		_points[i] = socket + Vector3.FORWARD * 1.27
		_points[FIX+i] = socket + Vector3(1.15 if i == 0 else -1.15,0,-.92)
		looks[i] = socket + Vector3.UP
		looks[FIX+i] = socket + Vector3.UP * .68
	for i in range(2,looks.size()):
		if i not in [FIX,FIX+1]:
			looks[i] = _points[i] + Vector3(0,1.48,4)
	# Centres of the lower steel ledges in the first two east bays.
	# Keep the carry lane back from the upright between the bays.
	for i in [8,119]:
		looks[i] = Vector3(3.44,7.4735,_points[i].z)
	looks[9] = BEDS[0] + Vector3.UP * .32
	looks[18] = _points[199] + Vector3.UP * 1.35
	looks[10] = Fleet.RACK - Vector3.UP * .32
	looks[11] = _points[11] + Vector3(.62,.96,0)
	for i in [12,13,14]:
		looks[i] = _points[i] + Vector3(0,.92,.62)
	looks[ISSUE] = Vector3(1.56,8.17,-12.45)
	for i in BEDS.size():
		var feet := Vector3.RIGHT if i < 3 else Vector3.LEFT
		looks[60+i] = _points[60+i] + feet
		looks[80+i] = BEDS[i] - feet * .3 + Vector3.UP * .28
	# The apron is clear of all six outwork foundations. The central ramp
	# connects it to the courtyard only while both gate openings are free.
	return {"apron":Vector3(0.,0.,28.), "yard":Vector3(0.,7.02,.16),
		"points":_points, "looks":looks, "edges":_edges, "beds":PackedVector3Array(BEDS), "bed_count":BEDS.size()}


func _link(a: int, b: int) -> void:
	_edges.append(a)
	_edges.append(b)


func create_body(parent: Node3D, at: Vector3) -> Soldier:
	var body := Soldier.new()
	body.add_to_group(&"wall_occupants")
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
