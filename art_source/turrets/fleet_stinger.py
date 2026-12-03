"""T-2 enclosed Gauss installation at the original azimuth and elevation axes."""

from math import cos, sin, tau

from mathutils import Vector

from fleet_geometry import mesh
from geometry import BACK, FRONT, UP, bolt, bracket, cartridge, hose, lathe, loft, plate, rod, vent


MUZZLE = 2.61
BORE_HEIGHT = .015


def mounting_shoes(key, rank):
    radius = .926 + .006 * rank
    lathe(key, "Deck locating flange", "Chassis", (0, 0, 0), UP,
          [(.017, .867), (.036, radius), (.083, radius), (.129, radius - .044),
           (.187, .748), (.207, .697)], 64)
    lathe(key, "Gearcase between deck shoes", "Graphite", (0, 0, 0), UP,
          [(.140, .775), (.206, .754), (.246, .754), (.276, .687),
           (.323, .679), (.358, .602)], 48)
    lathe(key, "Wide flanged slewing gearbox", "Armor", (0, 0, 0), UP,
          [(.281, .633), (.341, .647), (.387, .608), (.433, .561),
           (.467, .506), (.503, .438), (.530, .365)], 64)
    lathe(key, "Upper slewing track", "Trim", (0, 0, 0), UP,
          [(.515, .363), (.533, .384), (.549, .381), (.566, .350)], 64)
    lathe(key, "Protected dividing seal", "Gasket", (0, 0, 0), UP,
          [(.549, .328), (.574, .307), (.602, .290), (.636, .287)], 56)
    lathe(key, "Azimuth spindle", "Trim", (0, 0, 0), UP,
          [(.563, .301), (.594, .285), (.626, .244), (.660, .214), (.685, .188), (.721, .177)], 56)
    for index in range(8):
        angle = tau * (index + .5) / 8
        radial = Vector((cos(angle), sin(angle), 0))
        tangent = Vector((-radial.y, radial.x, 0))
        shoe = [(radius - .151, .014, .129), (radius - .022, .017, .158),
                (radius, .044, .167), (radius - .027, .103, .160),
                (radius - .170, .205, .130), (radius - .217, .196, .120),
                (radius - .204, .091, .124)]
        mesh.ruled(key, "Flared individual deck shoe", "Armor", [
            [tuple(radial * r + tangent * (side * width) + Vector((0, 0, z)))
             for r, z, width in shoe] for side in (-1, 1)
        ], .013)
        clamp = [(.633, .213, .064), (.778, .213, .083), (.761, .274, .093),
                 (.669, .389, .071), (.607, .414, .061), (.588, .388, .054)]
        mesh.ruled(key, "Upper clamp bridging the drive channel", "Armor", [
            [tuple(radial * r + tangent * (side * width) + Vector((0, 0, z)))
             for r, z, width in clamp] for side in (-1, 1)
        ], .012)
        bolt(key, radial * (.718 + rank * .003) + Vector((0, 0, .319)), radial * .55 + Vector(UP), .020, True)
        for side in (-1, 1):
            bolt(key, radial * (radius - .061) + tangent * (side * .111) + Vector((0, 0, .125)),
                 radial * .58 + Vector(UP), .014)
        between = angle + tau / 16
        toward = Vector((cos(between), sin(between), 0))
        start = Vector((0, 0, .250)) + radial * .753
        end = Vector((0, 0, .250)) + Vector((cos(angle + tau / 8), sin(angle + tau / 8), 0)) * .753
        rod(key, "Exposed length of the deck coolant loop", "Steel", start, end, .024, 24)
        for distance in (.23, .79):
            spot = start.lerp(end, distance)
            lathe(key, "Coolant loop union ferrule", "Trim", spot, end - start,
                  [(-.022, .026), (-.014, .030), (.014, .030), (.022, .026)], 16)
        at = toward * (radius - .061) + Vector((0, 0, .086))
        if index <= rank:
            bracket(key, "Protected indicator pocket between shoes", at, toward, .226, .079, "Graphite", .030)
            bracket(key, "Deck interlock lamp", at + toward * .017, toward, .142, .023, "Amber diode", .008)
        else:
            vent(key, at, toward, .211, .064, 3, "Trim")
        if rank >= 3 and index % 2 == 0:
            bracket(key, "Replaceable clamp doubler", radial * .660 + Vector((0, 0, .404)), UP,
                    .132, .102, "Trim", .020)


def trunnion_hatch(key, side, reach):
    # The outer cheek genuinely ends at this circular aperture. The lid is a separate stack.
    directions = [(cos(tau * i / 40), sin(tau * i / 40)) for i in range(40)]
    outer = []
    for y, z in directions:
        distance = min(.327 / max(abs(y), .001), .275 / max(abs(z), .001), .546 / (abs(y) + abs(z)))
        outer.append((y * distance, z * distance))
    circle = [(y * .243, z * .243) for y, z in directions]
    sections = [(reach - .102, outer), (reach - .010, outer),
                (reach + .004, circle), (reach - .075, circle)]
    vertices = [(side * x, y, z) for x, outline in sections for y, z in outline]
    count = len(circle)
    faces = []
    for index in range(len(sections)):
        a, b = index * count, ((index + 1) % len(sections)) * count
        faces.extend((a + i, a + (i + 1) % count, b + (i + 1) % count, b + i) for i in range(count))
    mesh.part(key, "Armoured annulus with recessed trunnion opening", "Armor", vertices, faces, .006, smooth=False)
    axis = Vector((side, 0, 0))
    center = Vector((side * (reach - .048), 0, 0))
    lathe(key, "Hatch rubber labyrinth", "Gasket", center, axis,
          [(0, .245), (.046, .244), (.053, .228), (.053, .207), (.012, .207), (0, .216)], 48, True)
    lathe(key, "Circular side service lid", "Trim", center, axis,
          [(.015, .204), (.040, .212), (.055, .204), (.060, .193)], 48)
    bracket(key, "Machined service lid keyway", center + axis * .064, axis, .042, .221, "Graphite", .008)
    rod(key, "Diagonal captive keyway rail", "Steel",
        center + axis * .072 + Vector((0, -.057, .082)),
        center + axis * .072 + Vector((0, .056, -.076)), .012, 16)
    for index in range(8):
        angle = tau * index / 8
        bearing = Vector((0, cos(angle) * .172, sin(angle) * .172))
        bolt(key, center + axis * .060 + bearing, axis, .010)


def cast_hull(key, rank):
    loft(key, "Closed rear foot of the trunnion bridge", "Chassis", [
        (-.768, 0, -.171, .390, .087, .081, .025),
        (-.560, 0, -.196, .572, .095, .111, .028),
        (-.378, 0, -.206, .499, .081, .108, .023)
    ], .019)
    for side in (-1, 1):
        loft(key, "Side arm of the open elevation-clearance bridge", "Chassis", [
            (-.443, side * .399, -.185, .171, .084, .049, .022),
            (-.255, side * .392, -.209, .147, .084, .041, .023),
            (.137, side * .406, -.219, .142, .065, .035, .023),
            (.331, side * .410, -.213, .087, .052, .029, .019)
        ], .014)
    sole = [(-.276, .246, .158), (-.251, .281, .189), (-.226, .278, .184), (-.205, .262, .170)]
    mesh.ruled(key, "Rear-biased sole flange with forward gun clearance", "Armor", [
        [(x * cos(tau * i / 40), -.127 + y * sin(tau * i / 40), z) for i in range(40)]
        for z, x, y in sole
    ], .008)
    loft(key, "Closed capacitor chamber across the stern", "Armor", [
        (-.914, 0, .111, .576, .264, .146, .073),
        (-.771, 0, .136, .684, .306, .123, .085),
        (-.590, 0, .156, .679, .326, .114, .087),
        (-.480, 0, .158, .560, .309, .103, .061)
    ], .025)
    loft(key, "Raised armoured heat exchanger roof", "Armor", [
        (-.836, 0, .390, .421, .052, .083, .024),
        (-.680, 0, .468, .483, .067, .096, .035),
        (-.444, 0, .454, .454, .062, .107, .026),
        (-.342, 0, .414, .379, .041, .095, .024)
    ], .015)
    at = (0, -.930, .106)
    bracket(key, "Framed rectangular rear service door", at, BACK, .532, .292, "Trim", .035)
    bracket(key, "Recessed rear door pull", (0, -.956, .165), BACK, .270, .085, "Graphite", .014)
    vent(key, (0, -.904, -.102), BACK, .423, .086, 4, "Trim")
    for side in (-1, 1):
        axis = Vector((side, 0, 0))
        reach = .743 + rank * .013
        trunnion_hatch(key, side, reach)
        mesh.ruled(key, "Thick forward wedge with oblique impact face", "Armor", [
            [(side * x, y, z) for y, z in outline]
            for x, outline in (
                (.317, [(.085, .301), (.334, .251), (.562, .099), (.510, -.177),
                        (.305, -.243), (.096, -.249)]),
                (reach - .061, [(.241, .348), (.399, .272), (.503, .114), (.523, -.123),
                                  (.411, -.247), (.243, -.248)]),
                (reach + .018, [(.245, .276), (.346, .213), (.429, .103), (.444, -.132),
                                  (.380, -.222), (.247, -.230)])
            )
        ], .015)
        loft(key, "Rear cheek armor over the capacitor cooling cassette", "Armor", [
            (-.847, side * (reach - .119), .114, .068, .152, .039, .041),
            (-.738, side * (reach - .098), .111, .110, .222, .040, .062),
            (-.390, side * (reach - .082), .087, .111, .251, .044, .069),
            (-.301, side * (reach - .069), .081, .095, .230, .041, .063)
        ], .017)
        loft(key, "Sloping shoulder over the elevation chamber", "Armor", [
            (-.468, side * .484, .388, .162, .095, .067, .042),
            (-.230, side * .488, .385, .151, .093, .064, .034),
            (.122, side * .473, .348, .145, .080, .044, .029),
            (.355, side * .451, .268, .124, .070, .079, .024),
            (.515, side * .387, .189, .076, .060, .044, .021)
        ], .019)
        # The grille has a recessed dark back and discrete metal ribs in the open lower bay.
        rear = Vector((side * (reach + .026), -.552, -.147))
        bracket(key, "Lower rear cooling recess", rear, axis, .277, .130, "Graphite", .051)
        vent(key, rear + axis * .028, axis, .214, .094, 5, "Trim")
        bracket(key, "Rear cheek service socket protector", (side * (reach + .035), -.557, .138),
                axis, .220, .115, "Trim", .039)
        bracket(key, "Rear cheek service socket insert", (side * (reach + .060), -.557, .138),
                axis, .137, .055, "Graphite", .014)
        if rank >= 1:
            bracket(key, "Visible capacitor status bar", (side * (reach + .069), -.557, .144),
                    axis, .091, .016, "Amber diode", .007)
        for y, z in ((-.719, .154), (-.373, .206), (.285, -.177), (.386, -.142)):
            bolt(key, (side * (reach + .021), y, z), axis, .015, True)
        if rank >= 2:
            for i in range(min(rank - 1, 3)):
                point = (side * (reach + .021), .279 + i * .041, -.160 + i * .006)
                plate(key, "Identification on the impact plate", "Fleet yellow", point,
                      [(-.021, -.030), (.005, -.030), (.034, .032), (.008, .032)], .003, axis, .001)
        if rank >= 3:
            tab = (side * (reach + .010), -.428, .256)
            bracket(key, "Enlarged rear capacitor coupler", tab, axis, .228, .089, "Armor", .048 + rank * .004)
        if rank >= 4:
            for index in range(rank - 2):
                at = (side * (reach + .038), .374 - index * .032, -.152 + index * .012)
                bracket(key, "Front cheek capacitor pilot lamp", at, axis, .019, .042, "Amber diode", .008)
        hose(key, "Coolant return loop above the rear cheek", "Steel", [
            (side * .444, -.795, .435), (side * .438, -.752, .527),
            (side * .406, -.673, .557), (side * .361, -.437, .557),
            (side * .334, -.362, .526), (side * .326, -.346, .458)
        ], .034, 3)
        for y in (-.631, -.484):
            x = side * (.399 if y < -.55 else .368)
            lathe(key, "Coolant return union ferrule", "Trim", (x, y, .558), FRONT,
                  [(-.022, .035), (-.014, .041), (.015, .041), (.022, .035)], 20)
    hose(key, "Armoured crossover over the capacitor roof", "Steel", [
        (-.305, -.509, .505), (-.283, -.515, .591), (-.211, -.520, .632),
        (.214, -.520, .632), (.281, -.518, .593), (.304, -.508, .513)
    ], .042, 3)
    for x in (-.185, .046, .183):
        lathe(key, "Crossover flange with split seal", "Trim", (x, -.521, .632), (1, 0, 0),
              [(-.020, .044), (-.013, .050), (.013, .050), (.020, .044)], 20)


def build_breech(key):
    # The fixed-to-elevation mantle encloses the recoiling collar without crossing its bore.
    center = (0, 0, BORE_HEIGHT)
    lathe(key, "Non-recoiling mantlet shell with an open centre", "Armor", center, FRONT,
          [(-.197, .215), (-.141, .252), (.098, .266), (.245, .285),
           (.321, .298), (.324, .276), (.223, .261), (.100, .230), (-.197, .190)], 48, True)
    lathe(key, "Mantlet inner dust wiper", "Gasket", center, FRONT,
          [(.269, .280), (.298, .287), (.325, .296), (.330, .276), (.305, .270)], 48, True)
    for side in (-1, 1):
        rod(key, "Side trunnion shaft", "Steel", (side * .244, 0, 0), (side * .660, 0, 0), .106, 28)
        loft(key, "Moving blast shield beside the Gauss collar", "Armor", [
            (.043, side * .180, .255, .039, .040, .015, .015),
            (.184, side * .185, .261, .052, .042, .027, .015),
            (.255, side * .185, .250, .057, .045, .023, .017)
        ], .012)
    bracket(key, "Gauss diagnostic window in the mantle", (0, .266, .300), FRONT,
            .164, .051, "Graphite", .038)
    bracket(key, "Gauss diagnostic lamp", (0, .288, .303), FRONT, .110, .017, "Amber diode", .008)


def gauss_barrel(key, rank):
    center = (0, 0, BORE_HEIGHT)
    sleeve = .197 + .004 * rank
    lathe(key, "Sliding mantlet running surface", "Trim", center, FRONT,
          [(.145, .154), (.341, .164), (.395, .187), (.457, .190),
           (.532, .188), (.577, .169), (.577, .138), (.145, .138)], 48, True)
    lathe(key, "Insulated Gauss induction core", "Chassis", center, FRONT,
          [(.540, .157), (.588, .177), (.864, .175), (.918, .148)], 40)
    for a, b in ((.533, .621), (.836, .926)):
        lathe(key, "Heat sleeve retaining ring", "Trim", center, FRONT,
              [(a, .172), (a + .019, sleeve), (b - .016, sleeve), (b, .174),
               (b, .148), (a, .148)], 48, True)
    for index in range(8):
        angle = tau * (index + .5) / 8
        outward = Vector((cos(angle), 0, sin(angle)))
        at = Vector((0, .727, BORE_HEIGHT)) + outward * .180
        bracket(key, "Recessed induction cage window", at, outward, .127, .099, "Graphite", .021)
        for row in (-1, 1):
            rail = at + Vector((-sin(angle), 0, cos(angle))) * .033 * row + outward * .009
            rod(key, "Induction guard rail", "Steel", rail + Vector((0, -.101, 0)),
                rail + Vector((0, .101, 0)), .008 + .0007 * rank, 12)
    long_radius = .105 + .003 * rank
    jacket = .125 + .003 * rank
    lathe(key, "Continuous single rifled bore and outer barrel", "Steel", center, FRONT,
          [(.695, .129), (.966, .143), (1.021, .133), (1.091, long_radius),
           (1.608, long_radius), (1.676, long_radius + .011),
           (1.750, jacket), (2.398, jacket), (2.466, jacket + .009),
           (2.568, jacket + .009), (MUZZLE, jacket - .003), (MUZZLE, .071),
           (MUZZLE - .045, .066), (2.245, .062), (.695, .061)], 56, True)
    for at in (1.032, 1.669, 2.399, 2.489):
        radius = long_radius + .012 if at < 1.5 else jacket + .008
        material = "Fleet yellow" if at == 2.489 else "Trim"
        lathe(key, "Replaceable barrel binding ring", material, center, FRONT,
              [(at, radius - .007), (at + .014, radius), (at + .040, radius),
               (at + .052, radius - .006), (at + .052, radius - .011),
               (at, radius - .011)], 40, True)
    for station in (1.834, 2.128):
        bracket(key, "Spare gun jacket top service rail", (0, station, BORE_HEIGHT + jacket), UP,
                .106 + .004 * rank, .236, "Armor", .030 + .002 * rank)
    if rank >= 2:
        for station in (.673, .796):
            bracket(key, "Upgraded induction heat bridge", (0, station, BORE_HEIGHT + sleeve), UP,
                    .158 + .007 * rank, .128, "Armor", .035)
    if rank >= 4:
        for side in (-1, 1):
            bracket(key, "Replaceable muzzle protector flank", (side * (jacket + .003), 2.545, BORE_HEIGHT),
                    (side, 0, 0), .094, .068, "Trim", .018)


def scan_head(key, rank):
    from fleet_geometry import optic

    if rank == 5:
        optic(key, (0, -.407, .714), .365, 4)
        return
    at = (0, -.402, .480 + .021 * rank)
    bracket(key, "Flush armoured rangefinder brow", at, UP, .246 + .024 * rank, .173, "Armor", .078)
    bracket(key, "Submerged wide rangefinder glass", (0, -.311, at[2] + .013), FRONT,
            .133 + .020 * rank, .025, "Glass", .018)
    if rank >= 2:
        bracket(key, "Weather cover above the rangefinder", (0, -.304, at[2] + .043), UP,
                .171 + .016 * rank, .104, "Armor", .023)


def build(keys, rank):
    base, head, barrel, scanner, supply = keys
    mounting_shoes(base, rank)
    cast_hull(head, rank)
    gauss_barrel(barrel, rank)
    scan_head(scanner, rank)
    cartridge(supply, .390 + .035 * rank, .340 + .049 * rank, .306 + .010 * rank, "Armor")
