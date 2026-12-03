"""T-1 deck gun in its existing mount coordinates, with +Y forward."""

from math import cos, sin, tau

from mathutils import Vector

from fleet_geometry import optic, screws, strips
from geometry import BACK, FRONT, UP, bearing, bracket, hose, lathe, loft, mesh, rod, shell, vent


def mount_ring(key, rank):
    radius = .607 + .006 * rank
    lathe(key, "Flared anchor skirt", "Armor", (0, 0, 0), UP,
          [(.008, radius - .015), (.021, radius), (.091, radius - .009),
           (.118, radius - .041), (.125, .500), (.122, .470)], 48)
    lathe(key, "Recessed thrust cage", "Chassis", (0, 0, 0), UP,
          [(.100, .486), (.133, .493), (.171, .488), (.222, .443)], 48)
    lathe(key, "Stepped gearbox cover", "Armor", (0, 0, 0), UP,
          [(.190, .476), (.209, .483), (.230, .477), (.279, .449),
           (.298, .424), (.303, .397)], 48)
    lathe(key, "Recessed azimuth drive and seal", "Gasket", (0, 0, 0), UP,
          [(.279, .415), (.310, .414), (.346, .376), (.365, .356)], 48)
    lathe(key, "Upper slewing track", "Trim", (0, 0, 0), UP,
          [(.334, .399), (.345, .409), (.358, .405), (.367, .364)], 56)
    lathe(key, "Fixed spindle and upper bearing seat", "Trim", (0, 0, 0), UP,
          [(.345, .300), (.371, .313), (.410, .294), (.426, .267), (.426, .242)], 44)
    for index in range(12):
        angle = tau * (index + .5) / 12
        out = Vector((cos(angle), sin(angle), 0))
        left = angle - .089
        right = angle + .089
        profile = [(radius - .010, .013), (radius + .012, .023), (radius - .006, .081),
                   (radius - .048, .129), (.470, .128), (.496, .082), (.515, .020)]
        mesh.ruled(key, "Ribbed skirt segment and captive anchor", "Armor", [
            [(r * cos(a), r * sin(a), z) for r, z in profile] for a in (left, right)
        ], .009)
        center = out * .482 + Vector((0, 0, .173))
        bracket(key, "Visible transfer web between bearing bands", center, out, .076, .069,
                "Armor", .025)
        if index % 3 == 0:
            at = out * .482 + Vector((0, 0, .158))
            bracket(key, "Recessed maintenance bar seat", at, out, .181, .055, "Graphite", .022)
            bracket(key, "Guarded deck status bar", at + out * .016, out,
                    .103 + .012 * rank, .019, "Amber diode", .007)
        if rank >= 2 and index % 3 == 1:
            at = out * .476 + Vector((0, 0, .247))
            vent(key, at, out, .156 + .013 * rank, .046, 3 + rank, "Steel")
        if rank >= 4 and index % 3 == 2:
            bracket(key, "Removable anti-torque key", out * .516 + Vector((0, 0, .105)),
                    out, .147 + .008 * rank, .066, "Trim", .044)
        for offset in (-.039, .039):
            at = out * .470 + Vector((-out.y, out.x, 0)) * offset + Vector((0, 0, .270))
            mesh.screw(key, at, UP, .011)


def turret_head(key, rank):
    lathe(key, "Yaw carrier neck", "Chassis", (0, 0, 0), UP,
          [(-.379, .258), (-.357, .279), (-.321, .298), (-.304, .332)], 48)
    loft(key, "Closed yaw saddle over bearing", "Trim", [
        (-.535, 0, -.300, .252, .049, .077, .012),
        (-.353, 0, -.291, .397, .060, .078, .019),
        (.065, 0, -.297, .414, .054, .095, .014),
        (.280, 0, -.317, .286, .043, .096, .013),
    ], .016)
    loft(key, "Rear face of the armored action box", "Armor", [
        (-.683, 0, .014, .330, .188, .092, .058),
        (-.650, 0, .030, .395, .220, .064, .052),
        (-.485, 0, .071, .432, .257, .065, .045),
        (-.336, 0, .065, .379, .238, .094, .040),
    ], .017)
    loft(key, "Roof bridge over both recoiling breeches", "Armor", [
        (-.486, 0, .375, .348, .035, .063, .011),
        (-.121, 0, .377, .365, .045, .045, .020),
        (.087, 0, .343, .349, .031, .062, .015),
    ], .010)
    loft(key, "Lowered armored brow over the elevation pocket", "Chassis", [
        (-.027, 0, .294, .340, .057, .055, .029),
        (.080, 0, .302, .340, .058, .042, .027),
        (.139, 0, .323, .331, .037, .033, .018),
    ], .012)
    for side in (-1, 1):
        reach = .680 + .016 * rank
        loft(key, "Full depth cast cheek with sloping shoulder", "Armor", [
            (-.686, side * .403, .035, .115, .151, .029, .032),
            (-.574, side * .470, .062, .170, .245, .075, .048),
            (-.378, side * .473, .083, .190, .285, .077, .062),
            (.114, side * (.462 + .005 * rank), .095, .204 + .006 * rank, .263, .075, .067),
            (.345, side * (.455 + .005 * rank), .058, .179 + .008 * rank, .215, .062, .062),
            (.443, side * (.443 + .008 * rank), -.022, .155 + .008 * rank, .133, .036, .043),
        ], .018)
        facet = [(-.491, -.122), (.095, -.123), (.332, -.100), (.387, -.036),
                 (.259, .184), (.057, .295), (-.373, .329), (-.529, .245)]
        shell(key, "Replaceable armor facet over the casting", "Armor", facet,
              side * (reach - .066), side * reach, .015)
        front_facet = [(.224, -.124), (.410, -.100), (.449, -.035), (.398, .067),
                       (.254, .170), (.213, .128)]
        shell(key, "Angular forward armor toe", "Armor", front_facet, side * .365,
              side * (reach - .004), .014)
        ear = [(-.338, -.304), (.173, -.304), (.236, -.232), (.135, -.068),
               (.077, .112), (-.143, .119), (-.225, -.119)]
        shell(key, "Elevation tower and integral foot", "Chassis", ear,
              side * .246, side * .452, .016)
        bearing(key, (side * .310, 0, 0), -side, .092, "Trim")
        brace = [(-.285, -.314), (.196, -.314), (.264, -.275), (.241, -.232), (-.177, -.246)]
        shell(key, "Detachable lower saddle beam", "Armor", brace, side * .248,
              side * .517, .011)
        screws(key, side * (reach + .002), [
            (-.464, .237), (-.455, -.083), (.064, -.084), (.193, .186), (.320, -.049),
        ])
        strips(key, side * (reach + .005), .177, .004, .102)
        bracket(key, "Toe service plate", (side * .507, .444, -.051),
                FRONT, .110, .091, "Graphite", .019)
        bracket(key, "Captive inspection cap", (side * .507, .456, -.051),
                FRONT, .073, .058, "Trim", .018)
        hose(key, "Raised cheek lifting eye", "Trim", [
            (side * .431, -.327, .350), (side * .431, -.327, .390),
            (side * .431, -.306, .411), (side * .431, -.215, .411),
            (side * .431, -.194, .390), (side * .431, -.194, .348),
        ], .014, 5)
        for offset in (-.018, .018):
            hose(key, "Shielded feed return into the yaw saddle", "Gasket", [
                (side * (.317 + offset), .245, -.100), (side * (.317 + offset), .294, -.131),
                (side * (.331 + offset), .301, -.207), (side * (.350 + offset), .230, -.255),
                (side * (.350 + offset), .176, -.280),
            ], .016, 7)
        if rank:
            shoulder = [(-.262, .323), (-.111, .363 + .006 * rank), (.107, .353),
                        (.248, .223), (.167, .193), (-.038, .298)]
            shell(key, "Bolt-on upper recoil guard", "Armor", shoulder,
                  side * .424, side * (.539 + .013 * rank), .014)
        if rank >= 2:
            cover_y = -.629 - .007 * rank
            bracket(key, "Rear drive cooling cassette", (side * .456, cover_y, .057),
                    BACK, .262, .211, "Chassis", .075)
            vent(key, (side * .456, cover_y - .042, .057), BACK, .212, .136, 4 + rank, "Steel")
        if rank >= 3:
            footer = [(-.451, -.124), (-.367, -.200), (-.076, -.187),
                      (.121, -.161), (.213, -.100), (-.391, -.074)]
            shell(key, "Reinforced lower cheek seam", "Armor", footer, side * .551,
                  side * (reach + .017), .013)
        if rank >= 4:
            bracket(key, "Auxiliary charge accumulator", (side * (reach - .012), -.245, .189),
                    (side, 0, 0), .174, .128, "Armor", .052)
            bracket(key, "Accumulator diagnostics window", (side * (reach + .016), -.245, .191),
                    (side, 0, 0), .078, .041, "Amber diode", .014)
        if rank == 5:
            bracket(key, "Protected transfer box", (side * .447, -.739, -.067),
                    BACK, .259, .137, "Armor", .112)


def muzzle_brake(key, x, height, rank):
    sides = 24
    radius = .054 + .0025 * rank
    muzzle = 1.529395
    profile = [(1.277, .041), (1.311, radius - .004), (1.328, radius),
               (1.349, radius), (1.383, radius), (1.399, radius),
               (1.431, radius), (1.451, radius), (1.482, radius),
               (muzzle - .018, radius), (muzzle, radius - .008)]
    points = []
    for outer in (True, False):
        for depth, edge in profile:
            ring = edge if outer else .026
            points.extend((x + ring * cos(tau * i / sides), depth,
                           height + ring * sin(tau * i / sides)) for i in range(sides))
    ports = (3, 5, 7) if rank >= 3 else (3, 6)
    port_edges = (sides - 1, sides // 2 - 1)
    port_cells = {cell for edge in port_edges for cell in (edge, (edge + 1) % sides)}
    thickness = sides * len(profile)

    def at(j, i, inner=False):
        return (thickness if inner else 0) + j * sides + i % sides

    faces = []
    for j in range(len(profile) - 1):
        for i in range(sides):
            if j in ports and i in port_cells:
                continue
            faces.append((at(j, i), at(j, i + 1), at(j + 1, i + 1), at(j + 1, i)))
            faces.append((at(j, i, True), at(j + 1, i, True), at(j + 1, i + 1, True), at(j, i + 1, True)))
    for j in (0, len(profile) - 1):
        for i in range(sides):
            faces.append((at(j, i), at(j, i + 1), at(j, i + 1, True), at(j, i, True)))
    for j in ports:
        for i in port_cells:
            for end in (j, j + 1):
                faces.append((at(end, i), at(end, i + 1), at(end, i + 1, True), at(end, i, True)))
        for start in port_edges:
            for i in (start, start + 2):
                faces.append((at(j, i), at(j + 1, i), at(j + 1, i, True), at(j, i, True)))
    mesh.part(key, "Bored muzzle brake with through-wall exhaust slots", "Steel", points, faces, .0015)


def moving_guns(carriage, left, right, rank):
    loft(carriage, "Twin trunnion cradle with central web", "Trim", [
        (-.246, 0, .016, .143, .052, .034, .023),
        (-.188, 0, -.029, .224, .086, .058, .032),
        (.038, 0, -.068, .226, .115, .058, .032),
        (.237, 0, -.060, .193, .072, .038, .034),
        (.338, 0, -.055, .153, .051, .041, .020),
    ], .013)
    loft(carriage, "Central cast spine between the gun channels", "Chassis", [
        (-.214, 0, .032, .043, .110, .013, .021),
        (-.094, 0, .035, .043, .104, .012, .023),
        (.124, 0, .023, .039, .077, .012, .020),
        (.215, 0, .013, .033, .055, .011, .018),
    ], .008)
    lathe(carriage, "Transverse trunnion through the cradle", "Steel", (0, 0, 0), (1, 0, 0),
          [(-.239, .041), (-.224, .049), (.224, .049), (.239, .041)], 28)
    for side, key in ((-1, left), (1, right)):
        x = side * .11914
        height = .014
        loft(carriage, "Cast upper recoil block around each breech", "Armor", [
            (-.157, x, .065, .072, .057, .021, .015),
            (-.088, x, .071, .078, .080, .019, .027),
            (.067, x, .068, .075, .075, .024, .023),
            (.187, x, .055, .063, .056, .016, .014),
        ], .011)
        at = (x, .334 + .012 * rank, height)
        roller = .081 + .003 * rank
        lathe(carriage, "Open octagonal recoil guide and bushing", "Trim", at, FRONT,
              [(-.102, roller * .88), (-.080, roller), (.034, roller),
               (.062, roller * .88), (.062, .055), (-.102, .055)], 12, True)
        lathe(carriage, "Turned forward bearing race", "Steel", at, FRONT,
              [(.045, .067), (.063, .068), (.073, .058), (.069, .054), (.046, .054)], 24, True)
        rod(carriage, "Hard chrome return slide", "Pale zinc",
            (side * .207, -.100, -.074), (side * .207, .252 + .013 * rank, -.074), .016, 18)
        lathe(key, "Free recoiling barrel and machined step", "Steel", (x, 0, height), FRONT,
              [(.052, .042), (.287, .046), (.439, .048), (.486, .052), (.589, .051),
               (.643, .042), (.865, .041), (.897, .036), (1.221, .035), (1.304, .036),
               (1.304, .025), (.052, .024)], 32, True)
        muzzle_brake(key, x, height, rank)
        for depth in (.706, .873 + .012 * rank):
            lathe(key, "Threaded retaining band", "Trim", (x, depth, height), FRONT,
                  [(0, .041), (.009, .048 + .0013 * rank), (.028, .048 + .0013 * rank),
                   (.035, .041), (.035, .039), (0, .039)], 24, True)
        if rank >= 2:
            bracket(carriage, "Reinforced carriage spring keeper",
                    (side * .165, .132, -.108), UP, .119, .152 + .021 * rank, "Armor", .034)


def feed_tray(key, rank):
    width = .289 + .016 * rank
    loft(key, "Armored ammunition transfer locker", "Armor", [
        (-.778 - .023 * rank, 0, -.061, width * .81, .105, .055, .028),
        (-.696 - .018 * rank, 0, -.047, width, .122, .054, .032),
        (-.539, 0, -.079, width, .103, .052, .025),
    ], .014)
    bracket(key, "Recessed loader door", (0, -.774 - .024 * rank, -.041), BACK,
            width * 1.45, .123, "Chassis", .021)
    for side in (-1, 1):
        for index in range(1 + rank):
            depth = -.553 - index * .038
            bracket(key, "Feed lid stiffener", (side * width * .59, depth, .071), UP,
                    .102, .032, "Trim", .018)
    bracket(key, "Loader door operating handle", (0, -.790 - .024 * rank, -.035), BACK,
            .174, .039, "Trim", .028)


def build(keys, rank):
    base, head, carriage, sight, feed, left, right = keys
    mount_ring(base, rank)
    turret_head(head, rank)
    moving_guns(carriage, left, right, rank)
    optic(sight, (0, -.220, .544 + .012 * rank), .372 + .022 * rank, rank)
    feed_tray(feed, rank)
