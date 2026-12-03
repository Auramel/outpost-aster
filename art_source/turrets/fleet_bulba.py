"""T-4 launch cassettes and the stationary armor between their journals."""

from math import cos, sin, tau

from mathutils import Vector

from fleet_geometry import optic, screws, strips
from geometry import BACK, FRONT, UP, bracket, cartridge, hose, lathe, loft, mesh, octagon, plate, rod, shell, vent


def pedestal(key, rank):
    lathe(key, "Skirt backing flange", "Chassis", (0, 0, 0), UP,
          [(.008, .928), (.032, .945), (.114, .865), (.154, .815)], 48)
    lathe(key, "Recessed rotary chamber", "Graphite", (0, 0, 0), UP,
          [(.127, .758), (.208, .756), (.312, .548), (.409, .399), (.514, .264)], 48)
    lathe(key, "Interrupted lower ring", "Trim", (0, 0, 0), UP,
          [(.205, .772), (.224, .788), (.251, .782), (.274, .729)], 48)
    lathe(key, "Upper slewing track", "Trim", (0, 0, 0), UP,
          [(.300, .535), (.326, .552), (.359, .533), (.378, .486)], 48)
    lathe(key, "Protected pitch-height neck", "Chassis", (0, 0, 0), UP,
          [(.351, .386), (.426, .348), (.523, .221), (.754, .208), (.777, .196)], 40)
    lathe(key, "Upper rotary seal", "Gasket", (0, 0, 0), UP,
          [(.746, .203), (.753, .216), (.772, .213), (.788, .200)], 36)
    for index in range(12):
        azimuth = tau * index / 12
        radial = Vector((cos(azimuth), sin(azimuth), 0))
        tangent = Vector((-sin(azimuth), cos(azimuth), 0))
        outline = [(.951, .021), (.973, .077), (.941, .127), (.789, .195 + rank * .007),
                   (.710, .181 + rank * .005), (.746, .128), (.866, .036)]
        widths = (.094, .109, .113, .103, .077, .081, .092)
        mesh.ruled(key, "Individual ramped deck shoe", "Armor",
                   [[tuple(radial * distance + tangent * side * width + Vector((0, 0, height)))
                     for (distance, height), width in zip(outline, widths)] for side in (-1, 1)], .009)
        lathe(key, "Countersunk skirt hold-down", "Steel", radial * .910 + Vector((0, 0, .129)), UP,
              [(0, .020), (.014, .017)], 8)
        if index % 2 == 0:
            center = radial * .847 + Vector((0, 0, .130))
            vent(key, center, radial, .162, .064, 3, "Steel")
        if index in (0, 3, 6, 9) or rank >= 4 and index % 2 == 0:
            center = radial * .943 + Vector((0, 0, .077))
            bracket(key, "Recessed shoe status window", center, radial, .107, .042, "Graphite", .024)
            if rank:
                bracket(key, "Amber deck locator", center + radial * .018, radial,
                        .073 + rank * .003, .012, "Amber diode", .008)


def center_hull(key, rank):
    loft(key, "Cast central cable and bearing trunk", "Chassis", [
        (-.476, 0, .087, .154, .255, .029, .043), (-.316, 0, .107, .204, .290, .035, .053),
        (.251, 0, .098, .203, .273, .033, .042), (.393, 0, .085, .172, .223, .031, .051)], .016)
    loft(key, "Faceted stationary roof", "Armor", [
        (-.508, 0, .339, .160, .119, .034, .032), (-.305, 0, .346, .217, .154 + rank * .012, .038, .054),
        (.252, 0, .347, .216, .125 + rank * .009, .039, .048), (.486, 0, .306, .172, .075, .032, .034)], .013)
    shape = [(-.449, -.117), (-.442, .284), (-.222, .417), (.216, .398),
             (.530, .245), (.566, -.101), (.456, -.173), (-.325, -.185)]
    for side in (-1, 1):
        shell(key, "Fixed high-backed cheek beside cassette journal", "Armor", shape,
              side * (.151 + rank * .003), side * (.219 + rank * .005), .012)
        axis = (side, 0, 0)
        lathe(key, "Fixed pitch bearing", "Trim", (side * .208, 0, 0), axis,
              [(0, .153), (.025, .171), (.039, .167), (.061, .149)], 32)
        lathe(key, "Radial shaft seal", "Gasket", (side * .249, 0, 0), axis,
              [(0, .127), (.018, .128), (.029, .122)], 28)
        loft(key, "Lower conduit enclosure", "Chassis", [
            (-.327, side * .151, -.112, .065, .087, .020, .025),
            (.012, side * .166, -.111, .078, .094, .022, .027),
            (.328, side * .149, -.120, .066, .073, .021, .021)], .008)
        for z in (-.105, .233):
            lathe(key, "Captive front armor bolt", "Steel", (side * .178, .553, z), FRONT,
                  [(0, .012), (.012, .010)], 8)
    bracket(key, "Black recessed front instrument well", (0, .436, .163), FRONT, .339, .168, "Graphite", .037)
    bracket(key, "Upper crown of front face", (0, .475, .271), FRONT, .357, .099, "Armor", .087)
    face_y = .507 + rank * .005
    plate(key, "Thick lower front blast plate", "Armor", (0, face_y, -.003),
          octagon(.201 + rank * .003, .135, .040, .028), .105, FRONT, .012)
    bracket(key, "Lower front black service slot", (0, face_y + .055, -.088), FRONT,
            .181, .032, "Graphite", .010)
    bracket(key, "Shrouded armed indicator", (0, .469, .173), FRONT,
            .206 + rank * .010, .037, "Amber diode" if rank else "Trim", .020)
    if rank >= 2:
        for index in range(3):
            plate(key, "Positive-ID safety stripe", "Fleet yellow",
                  ((index - 1) * .095, face_y + .055, .004),
                  [(-.050, -.053), (-.018, -.053), (.047, .053), (.014, .053)], .002, FRONT, .001)
    bracket(key, "Rear control and connector hatch", (0, -.491, .126), BACK, .286, .258, "Armor", .074)
    vent(key, (0, -.541, .146), BACK, .215, .086, 3 + rank, "Steel")


def cassette(key, side, rank):
    x = side * .61
    profiles = [(-.357, .213, .116, .042, .037, .256), (-.278, .293, .189, .058, .047, .205),
                (-.064, .344, .259, .052, .044, .145), (.440, .348, .267, .063, .056, .132),
                (.714, .348, .259, .057, .055, .132), (.785, .331, .244, .051, .053, .132),
                (.785, .302, .216, .036, .037, .132), (.706, .307, .222, .043, .041, .132),
                (.254, .290, .212, .042, .039, .136), (-.267, .237, .149, .048, .042, .215),
                (-.357, .174, .081, .035, .025, .257)]
    points = [(x + dx, y, z + dz) for y, w, h, cx, cz, z in profiles for dx, dz in octagon(w, h, cx, cz)]
    faces = []
    for index in range(len(profiles)):
        back = index * 8
        front = (index + 1) % len(profiles) * 8
        for corner in range(8):
            adjacent = (corner + 1) % 8
            faces.append((back + corner, back + adjacent, front + adjacent, front + corner))
    mesh.part(key, "Structural octagonal cassette with open face", "Armor", points, faces, .006)
    bracket(key, "Blind rear receiver behind the launch cells", (x, .212, .137), FRONT,
            .540, .389, "Graphite", .060)
    for row in (-1, 1):
        for column in (-1, 0, 1):
            bore = (x + .208 * column, 0, .132 + .121 * row)
            lathe(key, "Deep steel launch tube", "Steel", bore, FRONT,
                  [(.247, .059), (.283, .078), (.684, .082), (.754, .092), (.790, .087),
                   (.790, .067), (.745, .065), (.282, .061), (.247, .054)], 32, True)
    axis = (side, 0, 0)
    lathe(key, "Rotating raised pitch hub", "Chassis", (side * .268, 0, 0), axis,
          [(0, .125), (.017, .150), (.064, .157), (.115, .145)], 32)
    lathe(key, "Replaceable journal flange", "Steel", (side * .303, 0, 0), axis,
          [(0, .144), (.010, .162), (.019, .160), (.023, .149)], 32)
    side_x = x + side * .354
    flank = [(-.293, -.020), (-.328, .147), (-.248, .272), (.515, .292),
             (.633, .224), (.635, -.021), (.539, -.087), (-.185, -.101)]
    shell(key, "Removable flat side cassette armor", "Armor", flank, side_x - side * .027, side_x + side * .012, .010)
    screws(key, side_x + side * .013, [(-.224, .190), (.482, .235), (.458, -.054)])
    bracket(key, "Gasketed rear loader door", (x, -.352, .252), BACK, .382, .167, "Chassis", .045)
    bracket(key, "Rear loader access cover", (x, -.375, .253), BACK, .306, .114, "Armor", .024)
    for dx in (-.166, .166):
        xa = x + dx
        loft(key, "Boxed extraction-handle foot", "Armor", [
            (-.234, xa, .357, .045, .045, .013, .014), (-.111, xa, .440, .055, .071, .013, .022),
            (-.010, xa, .451 + rank * .004, .052, .061, .015, .016),
            (.077, xa, .401, .045, .046, .016, .017)], .007)
    rod(key, "Pivoted steel extraction handle", "Steel", (x - .180, -.073, .489), (x + .180, -.073, .489), .027, 16)
    if rank >= 1:
        bracket(key, "Overpressure shield below the cassette face", (x, .628, -.138 - rank * .005),
                UP, .482, .164, "Armor", .049)
    if rank >= 2:
        strips(key, side_x + side * .020, .323, .112, .103)
        for y in (.013, .273):
            bracket(key, "Raised root of blast-transfer stiffener", (x, y, .399), UP,
                    .376, .098 + rank * .014, "Chassis", .042)
    if rank >= 3:
        bracket(key, "Protective socket for side readiness light", (side_x, .562, .166), axis,
                .057, .197, "Graphite", .024)
        bracket(key, "Side readiness light", (side_x + side * .017, .562, .168), axis,
                .018, .146, "Amber diode", .009)
    if rank >= 4:
        bracket(key, "Captive replaceable face corner", (x + side * .316, .679, .262), axis,
                .150, .110, "Armor", .047)
    if rank >= 5:
        bracket(key, "Shielded redundant case PLC", (x, -.388, .302), BACK, .207, .063, "Trim", .025)


def build(keys, rank):
    base, head, pods, scan, feed = keys
    pedestal(base, rank)
    center_hull(head, rank)
    for side in (-1, 1):
        cassette(pods, side, rank)
        x = .168 * side
        hose(scan, "Armored optical pedestal conduit", "Trim",
             [(x, -.388, .383), (x, -.357, .520), (x, -.267, .574 + rank * .018),
              (x, -.160, .573 + rank * .018)], .025, 3)
    lift = rank * .027
    bracket(scan, "Raised compact optical deck", (0, -.269, .465 + lift * .5), UP,
            .271, .272, "Chassis", .150 + lift)
    optic(scan, (0, -.273, .570 + lift), .390 + rank * .018, min(rank, 4), rank >= 2)
    if rank >= 3:
        for side in (-1, 1):
            x = side * .140
            lathe(scan, "Antenna isolation boot", "Trim", (x, -.509, .553 + lift), UP,
                  [(0, .032), (.053, .029), (.074, .018)], 16)
            lathe(scan, "Twin short sequencing aerial", "Steel", (x, -.509, .605 + lift), UP,
                  [(0, .016), (.069, .014), (.261 + rank * .016, .006)], 16)
    cartridge(feed, .344 + rank * .034, .350 + rank * .033, .232 + rank * .010, "Armor")
    bracket(feed, "Indexed reload transfer plate", (0, -.170 - rank * .017, .025), BACK,
            .226 + rank * .021, .106 + rank * .007, "Chassis", .040)
