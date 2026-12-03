"""T-3 four-bore air-defense installation with independently tuned assemblies."""

from math import cos, sin, tau

from mathutils import Vector

from fleet_geometry import mesh
from geometry import BACK, FRONT, UP, bolt, bracket, cartridge, hose, lathe, loft, octagon, plate, rod, vent


GUN_AXES = ((.12, 1.69), (.44, 1.63))
GUN_X = .72


def segmented_skirt(key, rank):
    radius = 1.047 + .011 * rank
    lathe(key, "Load spreading deck flange", "Chassis", (0, 0, 0), UP,
          [(.022, radius - .044), (.046, radius), (.091, radius), (.134, radius - .028),
           (.184, .943), (.228, .897)], 64)
    lathe(key, "Recessed air path between skirt and race", "Graphite", (0, 0, 0), UP,
          [(.143, .937), (.198, .922), (.246, .838), (.283, .804), (.343, .753)], 56)
    lathe(key, "Horizontal lip of the cooling tier", "Armor", (0, 0, 0), UP,
          [(.292, .741), (.318, .784), (.341, .774), (.356, .694), (.374, .630)], 64)
    lathe(key, "Exposed lower bearing rim", "Steel", (0, 0, 0), UP,
          [(.354, .563), (.377, .571), (.401, .529), (.441, .511)], 56)
    lathe(key, "Deep dark swivel neck", "Chassis", (0, 0, 0), UP,
          [(.441, .516), (.469, .498), (.523, .433), (.624, .352),
           (.697, .328), (.766, .345), (.804, .391)], 64)
    lathe(key, "Upper slewing track", "Trim", (0, 0, 0), UP,
          [(.741, .329), (.758, .353), (.778, .365), (.794, .385), (.805, .383)], 56)
    lathe(key, "Seal against the rotating central housing", "Gasket", (0, 0, 0), UP,
          [(.789, .360), (.808, .367), (.828, .361), (.840, .340)], 48)
    for index in range(10):
        angle = tau * (index + .5) / 10
        radius_at_upper_corner = .862 + rank * .004
        profile = [(radius - .098, .031), (radius - .007, .030), (radius + .002, .055),
                   (radius - .034, .154), (.979, .201), (radius_at_upper_corner, .273),
                   (.828, .249), (.888, .181)]
        # Broad plates wrap the lower circumference; a changing radius breaks the large faces.
        sections = []
        for step in range(5):
            at = angle + (step - 2) * .126
            sections.append([(r * cos(at), r * sin(at), z) for r, z in profile])
        mesh.ruled(key, "Wraparound cast skirt segment", "Armor", sections, .011)
        radial = Vector((cos(angle), sin(angle), 0))
        tangent = Vector((-radial.y, radial.x, 0))
        vent(key, radial * .818 + Vector((0, 0, .292)), radial, .262, .066, 4, "Trim")
        if index <= rank + 1 and index % 2 == 0:
            lamp = radial * (radius - .014) + Vector((0, 0, .112))
            bracket(key, "Framed skirt indicator cavity", lamp, radial, .214, .066, "Graphite", .028)
            bracket(key, "Armoured amber skirt interlock", lamp + radial * .017, radial,
                    .151, .023, "Amber diode", .008)
        for sign in (-1, 1):
            bolt(key, radial * (radius - .025) + tangent * (sign * .200) + Vector((0, 0, .134)),
                 radial + Vector((0, 0, .30)), .015)
        joint = angle + tau / 20
        normal = Vector((cos(joint), sin(joint), 0))
        bracket(key, "Captive seam between the skirt castings", normal * (radius - .059) + Vector((0, 0, .132)),
                normal + Vector((0, 0, .30)), .064 + .005 * rank, .170, "Trim", .046)
        if rank >= 3:
            bracket(key, "Reinforcing cap across the cooling tier", normal * .768 + Vector((0, 0, .325)),
                    normal + Vector((0, 0, .74)), .087 + rank * .006, .144, "Armor", .034)
    for index in range(18):
        angle = tau * index / 18
        axis = Vector((cos(angle), sin(angle), 0))
        bracket(key, "Rib at the end of the yaw gearbox", axis * .349 + Vector((0, 0, .740)), axis,
                .052, .092, "Chassis", .053)


def track_housing(key, rank):
    loft(key, "Closed central fire-control housing on the slew spindle", "Armor", [
        (-.595, 0, .145, .270, .334, .078, .078),
        (-.468, 0, .152, .380, .392, .076, .082),
        (-.245, 0, .154, .417, .400, .081, .085),
        (.146, 0, .128, .417, .386, .077, .081),
        (.354, 0, .099, .369, .315, .060, .077),
        (.543, 0, .043, .292, .239, .071, .047)
    ], .019)
    loft(key, "Low azimuth flange through the underside armor", "Chassis", [
        (-.422, 0, -.206, .238, .062, .066, .018),
        (-.264, 0, -.228, .344, .062, .074, .022),
        (.221, 0, -.217, .322, .056, .064, .023),
        (.376, 0, -.196, .258, .047, .052, .018)
    ], .012)
    loft(key, "Folded center armor plate with a wide lower lip", "Armor", [
        (.156, 0, .325, .356, .154, .087, .040),
        (.314, 0, .291, .327, .178, .071, .042),
        (.467, 0, .208, .297, .194, .064, .040),
        (.583, 0, .110, .264, .230, .065, .049)
    ], .017)
    front = Vector((0, .594, .041))
    bracket(key, "Lower frontal replaceable impact tile", front, FRONT, .456, .229, "Armor", .043)
    face = Vector((0, .691, .723))
    at = Vector((0, .495, .370))
    bracket(key, "Covered center diagnostic cavity", at, face, .257, .075, "Graphite", .033)
    if rank >= 1:
        bracket(key, "Shielded frontal amber status bar", at + face * .020, face,
                .171 + .010 * rank, .020, "Amber diode", .008)
    cover = at + Vector((0, -.090, .082))
    bracket(key, "Raised armoured equipment cover above the slit", cover, face,
            .254 + rank * .011, .137 + rank * .009, "Armor", .041)
    for side in (-1, 1):
        axis = Vector((side, 0, 0))
        loft(key, "Fixed shoulder with trunnion bearing spine", "Armor", [
            (-.482, side * .378, .101, .053, .232, .029, .054),
            (-.313, side * .403, .108, .060, .303, .032, .059),
            (.205, side * .404, .081, .060, .279, .031, .057),
            (.395, side * .354, .052, .046, .211, .025, .049)
        ], .014)
        lathe(key, "Fixed elevation shaft", "Steel", (side * .427, 0, 0), axis,
              [(0, .181), (.037, .186), (.061, .165), (.100, .156), (.132, .141)], 48)
        lathe(key, "Flexible seal on the visible elevation sleeve", "Gasket", (side * .465, 0, 0), axis,
              [(0, .177), (.021, .168), (.035, .178), (.053, .165), (.070, .172)], 40)
        bracket(key, "Vertical coupler cavity flanking the center plate", (side * .361, .415, .121),
                FRONT, .098, .376, "Graphite", .028)
        for step in range(5):
            z = -.013 + step * .064
            bracket(key, "Visible horizontal coupler barrel", (side * .361, .439, z), FRONT,
                    .060, .038, "Trim", .025)
            bolt(key, (side * .362, .454, z), FRONT, .009)
        for station, height in ((-.398, .268), (-.249, -.123), (.264, -.111), (.319, .211)):
            bolt(key, (side * .455, station, height), axis, .017)
        hose(key, "Wide arched flexible shoulder feed", "Steel", [
            (side * .358, -.457, .394), (side * .355, -.414, .564),
            (side * .358, -.317, .617), (side * .374, -.095, .617),
            (side * .410, -.018, .559), (side * .420, .006, .438)
        ], .040, 4)
        for y in (-.263, -.137):
            lathe(key, "Clamp around the arched shoulder feed", "Trim", (side * .368, y, .619), FRONT,
                  [(-.018, .041), (-.011, .047), (.011, .047), (.018, .041)], 24)
        if rank >= 3:
            bracket(key, "Additional inspection plate flanking the tracker", (side * .241, -.285, .526), UP,
                    .074 + .009 * rank, .187, "Armor", .043)
    for index in range(min(rank, 3)):
        at = ((index - (min(rank, 3) - 1) * .5) * .116, .619, .036)
        plate(key, "Center armor warning stencil", "Fleet yellow", at,
              [(-.032, -.065), (.009, -.065), (.061, .064), (.018, .064)], .003, FRONT, .001)
    bracket(key, "Rear service access door", (0, -.602, .123), BACK, .412, .291, "Armor", .036)
    bracket(key, "Dark inset rear door pull", (0, -.624, .164), BACK, .247, .086, "Graphite", .017)
    vent(key, (0, -.585, -.075), BACK, .291, .084, 4, "Trim")


def muzzle_brake(key, x, height, end, size):
    center = (x, 0, height)
    lathe(key, "Open bore at the front of the anti-aircraft brake", "Trim", center, FRONT,
          [(end - .058, size * .82), (end - .047, size), (end - .013, size),
           (end, size * .85), (end, .033), (end - .020, .031), (end - .058, .031)], 40, True)
    lathe(key, "Heat sleeve behind the open muzzle brake", "Trim", center, FRONT,
          [(end - .244, size * .80), (end - .220, size), (end - .174, size),
           (end - .167, size * .80), (end - .167, .043), (end - .244, .043)], 40, True)
    outer = size * .98
    inner = size * .77
    contour = [(end - .181, inner), (end - .179, outer), (end - .054, outer), (end - .050, inner)]
    for index in range(4):
        angle = tau * (index + .5) / 4
        sections = []
        for step in range(4):
            a = angle + (step - 1.5) * .219
            sections.append([(x + cos(a) * r, y, height + sin(a) * r) for y, r in contour])
        mesh.ruled(key, "Four axial ligaments of the open brake", "Steel", sections, .003)


def recoiling_pod(key, side, rank):
    x = side * GUN_X
    width = .209 + .005 * rank
    axis = Vector((side, 0, 0))
    loft(key, "Closed rear casting of the twin weapon nacelle", "Armor", [
        (-.473, x, .276, width * .81, .227, .065, .065),
        (-.341, x, .255, width, .266, .058, .071),
        (.161, x, .245, width, .276, .058, .071),
        (.432, x, .247, width * .95, .270, .055, .061),
        (.477, x, .246, width * .86, .237, .049, .053)
    ], .016)
    center_z = .273
    contours = [
        (.383, octagon(width * .985, .268, .055, .070)),
        (.503, octagon(width * .985, .281, .051, .067)),
        (.597, octagon(width * .845, .283, .044, .059)),
        (.598, octagon(width * .655, .244, .035, .046)),
        (.463, octagon(width * .625, .242, .033, .045))
    ]
    points = [(x + dx, y, center_z + dz) for y, outline in contours for dx, dz in outline]
    faces = []
    for station in range(len(contours)):
        a, b = station * 8, ((station + 1) % len(contours)) * 8
        faces.extend((a + i, a + (i + 1) % 8, b + (i + 1) % 8, b + i) for i in range(8))
    mesh.part(key, "True open beveled fighting face around both barrels", "Armor", points, faces, .010, smooth=False)
    bracket(key, "Dark steel back wall of the gun recess", (x, .479, center_z), FRONT,
            width * 1.37, .416, "Graphite", .031)
    for z, end in GUN_AXES:
        lathe(key, "Independent gun locking collar and recoil guide", "Trim", (x, 0, z), FRONT,
              [(.463, .078), (.500, .086), (.548, .086), (.596, .074), (.650, .064),
               (.650, .054), (.468, .051)], 40, True)
        radius = .045 + .0016 * rank
        lathe(key, "Long hollow anti-aircraft barrel", "Steel", (x, 0, z), FRONT,
              [(.496, .060), (.647, .063), (.694, radius + .006), (.755, radius),
               (end - .252, radius), (end - .233, radius - .002),
               (end - .078, radius - .002), (end - .077, .031), (end - .136, .030),
               (.496, .030)], 40, True)
        for station in (.749, .927, 1.162, end - .322):
            radius_at_band = radius + (.005 if station < 1.19 else .008)
            material = "Fleet yellow" if station > 1.19 else "Trim"
            lathe(key, "Barrel band on each gun", material, (x, 0, z), FRONT,
                  [(station, radius - .002), (station + .007, radius_at_band),
                   (station + .029, radius_at_band), (station + .035, radius - .002)], 32, True)
        muzzle_brake(key, x, z, end, .057 + .002 * rank)
    at = Vector((side * (GUN_X + width - .006), -.058, .267))
    bracket(key, "Layered removable outer side access panel", at, axis, .566, .317, "Armor", .058)
    bracket(key, "Rear vertical pull for the outer access panel", at + axis * .038 + Vector((0, -.180, .039)),
            axis, .063, .148, "Graphite", .013)
    for y, z in ((-.267, .379), (-.267, .154), (.130, .381), (.144, .153)):
        bolt(key, (side * (GUN_X + width + .025), y, z), axis, .014)
    vent(key, (x, -.181, .513), UP, .246, .190, 5, "Trim")
    vent(key, (x, -.067, -.012), (0, 0, -1), .237, .142, 4, "Trim")
    for y in (-.248, .207):
        bracket(key, "Proud receiver cap on the pod roof", (x, y, .530 + .003 * rank), UP,
                .257 + rank * .009, .187, "Armor", .050)
    # The sleeve stays visually engaged across the full longitudinal recoil travel.
    loft(key, "Inboard sliding clevis covering the fixed shaft", "Chassis", [
        (-.145, side * .591, -.018, .052, .106, .020, .033),
        (-.081, side * .571, -.027, .063, .145, .024, .044),
        (.270, side * .571, -.027, .063, .145, .024, .044),
        (.356, side * .595, -.025, .048, .106, .022, .025)
    ], .011)
    if rank >= 1:
        for index in range(min(rank, 3)):
            position = at + axis * .030 + Vector((0, .032 + index * .048, -.016))
            plate(key, "Outboard caution stencil", "Fleet yellow", position,
                  [(-.016, -.048), (.010, -.048), (.036, .049), (.007, .049)], .003, axis, .001)
    if rank >= 2:
        lamp = at + axis * .036 + Vector((0, .205, -.036))
        bracket(key, "Protected outboard control window", lamp, axis, .107, .184, "Graphite", .019)
        for index in range(rank - 1):
            bracket(key, "Paired gun synchronizer indicator", lamp + axis * .015 + Vector((0, 0, -.048 + .030 * index)),
                    axis, .062, .013, "Amber diode", .008)
    if rank == 5:
        bracket(key, "Final-rank auxiliary armored coil pack", (x, -.359, .484), BACK,
                .231, .173, "Armor", .117)


def tracker(key, rank):
    y = -.267
    height = .729 + .021 * rank
    width = .223 + .011 * rank
    lathe(key, "Low bearing and rectilinear riser under the tracker", "Trim", (0, y, .519), UP,
          [(0, .129), (.041, .154), (.088, .154), (.110, .134), (.148 + .021 * rank, .121)], 36)
    loft(key, "Armored three-lens tracking head", "Armor", [
        (y - .218, 0, height, width * .85, .107, .049, .031),
        (y - .143, 0, height + .014, width, .136, .048, .037),
        (y + .151, 0, height + .013, width, .132, .043, .034),
        (y + .204, 0, height, width * .90, .118, .042, .030)
    ], .012)
    bracket(key, "Deep dark plate under the lens retainers", (0, y + .199, height), FRONT,
            width * 1.69, .208, "Graphite", .047)
    lenses = ((-.059, 0, .085), (.097, .046, .034), (.098, -.040, .028))
    for index, (x, z, size) in enumerate(lenses):
        if index == 1 and rank >= 3:
            size = .057
        at = (x, y + .225, height + z)
        lathe(key, "Machined raised lens retaining ring", "Trim", at, FRONT,
              [(-.012, size * 1.14), (.015, size * 1.17), (.028, size),
               (.030, size * .78), (-.012, size * .78)], 40, True)
        material = "Amber diode" if index == 0 or index == 1 and rank >= 3 else "Glass"
        lathe(key, "Coated amber rangefinder glass", material, at, FRONT,
              [(.009, size * .76), (.022, size * .71), (.034, size * .53), (.040, size * .35)], 32)
    if rank >= 2:
        for side in (-1, 1):
            bracket(key, "Electronics expansion panel outside the tracker", (side * width, y -.028, height),
                    (side, 0, 0), .176, .097, "Trim", .041)
    if rank == 5:
        lathe(key, "Antenna spring base", "Trim", (.264, -.419, .570), UP,
              [(0, .052), (.039, .057), (.128, .035), (.166, .028)], 24)
        lathe(key, "Tapered radar whip", "Steel", (.264, -.419, .723), UP,
              [(0, .028), (.049, .028), (.242, .014), (.414, .008)], 24)


def build(keys, rank):
    base, head, guns, scan, feed = keys
    segmented_skirt(base, rank)
    track_housing(head, rank)
    for side in (-1, 1):
        recoiling_pod(guns, side, rank)
    tracker(scan, rank)
    cartridge(feed, .307 + rank * .036, .384 + rank * .039, .277 + rank * .010, "Armor")
