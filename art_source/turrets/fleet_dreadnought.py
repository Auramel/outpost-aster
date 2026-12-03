"""T-5 battery casemate, separate elevation assembly, and fixed service skirt."""

from math import cos, radians, sin, tau

from mathutils import Vector

from fleet_geometry import radar, screws, strips
from geometry import BACK, FRONT, UP, bracket, cartridge, jack, lathe, loft, mesh, octagon, plate, rod, shell, vent


def rail(key, start, end, height, count=3):
    start, end = Vector(start), Vector(end)
    vertical = Vector((0, 0, height))
    for index in range(count):
        foot = start.lerp(end, index / (count - 1))
        rod(key, "Welded railing standard", "Trim", foot, foot + vertical, .014, 12)
    for lift in (.48, 1):
        rod(key, "Narrow seam-welded guardrail", "Trim", start + vertical * lift, end + vertical * lift, .012, 12)


def skirt(key, rank):
    lathe(key, "Bastion fixing flange", "Chassis", (0, 0, 0), UP,
          [(.008, .961), (.039, .981), (.067, .961), (.083, .924)], 64)
    lathe(key, "Inset mass below gear room panels", "Graphite", (0, 0, 0), UP,
          [(.063, .886), (.124, .866), (.247, .816), (.322, .783)], 48)
    lathe(key, "Stepped gear chamber casting", "Chassis", (0, 0, 0), UP,
          [(.315, .769), (.393, .754), (.421, .723), (.472, .710), (.502, .701), (.572, .687),
           (.616, .654), (.705, .639), (.732, .619)], 64)
    lathe(key, "Upper and lower gear races", "Steel", (0, 0, 0), UP,
          [(.354, .767), (.384, .787), (.415, .774), (.437, .748), (.457, .748)], 64)
    lathe(key, "Recessed upper drive track", "Graphite", (0, 0, 0), UP,
          [(.430, .708), (.538, .680), (.566, .649)], 56)
    lathe(key, "Machined upper ring cap", "Trim", (0, 0, 0), UP,
          [(.535, .669), (.558, .692), (.598, .675), (.614, .649)], 64)
    lathe(key, "Protected rotary seal", "Gasket", (0, 0, 0), UP,
          [(.702, .652), (.727, .667), (.747, .642)], 56)
    for index in range(24):
        angle = tau * index / 24
        radial = Vector((cos(angle), sin(angle), 0))
        if index % 2 == 0:
            tangent = Vector((-sin(angle), cos(angle), 0))
            width = [.142, .140, .128, .108, .077, .081, .101]
            shape = [(.969, .025), (.976, .065), (.931, .103), (.820, .296 + rank * .004),
                     (.763, .316 + rank * .004), (.767, .245), (.885, .039)]
            if index not in (2, 14):
                mesh.ruled(key, "Separately bolted sloped skirt plate", "Armor",
                           [[tuple(radial * r + tangent * side * w + Vector((0, 0, z)))
                             for (r, z), w in zip(shape, width)] for side in (-1, 1)], .010)
            if index % 6 == 0:
                origin = radial * .884 + Vector((0, 0, .173))
                vent(key, origin, radial, .152 + rank * .007, .071 + rank * .005, 3 + rank, "Steel")
                bracket(key, "Fused maintenance port surround", origin - Vector((0, 0, .047)), radial,
                        .166, .050, "Graphite", .016)
                if rank >= 1:
                    bracket(key, "Recessed maintenance status bar", origin + radial * .011 - Vector((0, 0, .047)),
                            radial, .094, .012, "Amber diode", .008)
        center = radial * .725 + Vector((0, 0, .483))
        bracket(key, "Separately replaceable gear segment", center, radial, .074, .089, "Trim", .031)
    for side in (-1, 1):
        location = side * .831
        plate(key, "Antislip access landing", "Armor", (location, 0, .105),
              octagon(.117, .266, .034, .051), .043, UP, .007)
        for row in range(5):
            rod(key, "Raised antislip bar", "Trim", (location - .061, (row - 2) * .076, .132),
                (location + .085, (row - 2) * .076, .132), .009, 10)
        rail(key, (side * .918, -.211, .124), (side * .918, .211, .124), .148)
        for y in (-.211, .211):
            rail(key, (side * .918, y, .124), (side * .833, y * 1.033, .124), .148, 2)
        foot = Vector((side * .768, side * .458, .087))
        top = Vector((side * .635, side * .378, .365))
        span = Vector((-side * .036, side * .061, 0))
        for edge in (-1, 1):
            rod(key, "Sloping access ladder stringer", "Trim", foot + span * edge, top + span * edge, .016, 12)
        for step in range(1, 6):
            center = foot.lerp(top, step / 6)
            rod(key, "Non-slip ladder tread", "Trim", center - span, center + span, .011, 12)


def roof_panel(key, label, stations):
    sections = []
    for y, width, top, depth in stations:
        sections.append([(-width, y, top - depth * .80), (-width + .054, y, top - depth),
                         (width - .054, y, top - depth), (width, y, top - depth * .80),
                         (width, y, top - .041), (width - .060, y, top),
                         (-width + .060, y, top), (-width, y, top - .041)])
    mesh.ruled(key, label, "Armor", sections, .010)


def casemate_roof(key, armor):
    # The low continuous liner seals the narrow joints between the raised panels.
    loft(key, "Continuous roof liner closing the recoil compartment", "Chassis", [
        (-1.552, 0, 1.243, .974, .082, .156, .037), (-1.362, 0, 1.261, 1.152, .086, .052, .024),
        (-.851, 0, 1.257, 1.151, .065, .054, .024), (-.425, 0, 1.224, 1.150, .055, .058, .026),
        (-.119, 0, 1.237, 1.135, .059, .054, .022), (.164, 0, 1.251, 1.112, .039, .057, .018),
        (.283, 0, 1.266, 1.054, .031, .083, .016)], .012)
    roof_panel(key, "Aft stepped roof plate under the range director", [
        (-1.479, .996, 1.327, .068), (-1.316, 1.129, 1.390 + armor * .42, .094),
        (-.918, 1.118, 1.392 + armor * .42, .114), (-.800, 1.100, 1.365 + armor * .42, .106)])
    roof_panel(key, "Recessed central armor cover with a distinct forward step", [
        (-.782, 1.097, 1.333 + armor * .42, .087), (-.676, 1.095, 1.354 + armor * .42, .104),
        (-.277, 1.082, 1.342 + armor * .36, .116), (-.113, 1.033, 1.311 + armor * .34, .090)])
    roof_panel(key, "Broad front brow over both receiver roots", [
        (-.093, 1.031, 1.324 + armor * .31, .092), (.114, 1.062, 1.326 + armor * .29, .094),
        (.246, 1.002, 1.320 + armor * .29, .075), (.292, .930, 1.293 + armor * .25, .040)])
    loft(key, "Closed solid center breast between the gun mantlets", "Armor", [
        (-.224, 0, .925, .294, .348, .056, .054), (.123, 0, .916, .295, .347, .051, .053),
        (.421, 0, .792, .295, .330, .043, .048), (.733, 0, .635, .294, .320, .039, .050),
        (1.030, 0, .523, .284, .337, .046, .059), (1.139, 0, .472, .261, .297, .053, .048)], .014)
    bracket(key, "Inset replaceable nose panel between the barrel ports", (0, 1.150, .476), FRONT,
            .415, .416, "Chassis", .039)
    bracket(key, "Recess for the nose panel service fastener", (0, 1.171, .466), FRONT,
            .214, .116, "Graphite", .016)
    plate(key, "Rectangular recessed-roof maintenance hatch", "Armor", (0, -.449, 1.371 + armor * .39),
          octagon(.624, .193, .043, .024), .047, UP, .007)
    for x in (-.440, .440):
        rod(key, "Captured hinge on the central armor hatch", "Trim", (x - .080, -.265, 1.400 + armor * .39),
            (x + .080, -.265, 1.400 + armor * .39), .025, 12)
        bracket(key, "Central hatch latch keeper", (x, -.630, 1.405 + armor * .39), UP,
                .097, .056, "Chassis", .019)
    for side in (-1, 1):
        x = side * .827
        plate(key, "Separate rear cover alongside the range director", "Armor", (x, -1.191, 1.398 + armor * .42),
              octagon(.221, .183, .041, .028), .057, UP, .009)
        rod(key, "Protected external rear cover hinge", "Trim", (x - .055, -1.341, 1.434 + armor * .42),
            (x + .055, -1.341, 1.434 + armor * .42), .019, 12)


def cheek_box(key, side, armor):
    profiles = [(-1.631, 1.129, 1.662, .166, 1.104), (-1.447, 1.129, 1.770, .144, 1.362),
                (-1.172, 1.128, 1.787, .130, 1.517 + armor * .68),
                (-.708, 1.126, 1.788, .124, 1.558 + armor * .70),
                (-.156, 1.126, 1.790, .123, 1.506 + armor * .60),
                (.416, 1.127, 1.791, .127, 1.377 + armor * .55),
                (.760, 1.130, 1.788, .131, 1.209 + armor * .40),
                (1.022, 1.139, 1.738, .152, .948 + armor * .25),
                (1.158, 1.164, 1.651, .184, .729 + armor * .22)]
    sections = []
    for y, inner, outside, bottom, crown in profiles:
        inner = max(inner, 1.164)
        outside += armor * .71
        shape = [(inner, bottom + .113), (inner + .106, bottom), (outside - .106, bottom),
                 (outside, bottom + .118), (outside, crown - .345), (outside - .128, crown - .151),
                 (outside - .258, crown), (inner + .075, crown - .014),
                 (inner, crown - .140)]
        sections.append([(side * x, y, z) for x, z in shape])
    mesh.ruled(key, "Broad load-bearing faceted side armor box", "Armor", sections, .020)
    x = side * (1.792 + armor * .71)
    first = [(-1.348, .268), (-1.424, .435), (-1.327, .834), (-1.102, .987),
             (-.768, .973), (-.628, .832), (-.622, .285), (-.803, .211), (-1.179, .217)]
    second = [(-.590, .234), (-.602, .844), (-.466, .934), (-.073, .923),
              (.343, .858), (.558, .675), (.709, .481), (.706, .262), (.550, .204), (-.390, .198)]
    for label, outline in (("Replaceable aft hull cladding", first), ("Jointed broad forward flank cladding", second)):
        shell(key, label, "Armor", outline, x - side * .046, x + side * .024, .012)
    # The front toe is a separate protected fuse and towing pocket.
    bracket(key, "Front cheek inspection hatch with heavy border", (side * 1.389, 1.152, .420),
            FRONT, .307, .352, "Chassis", .107)
    bracket(key, "Inset rectangular cheek service door", (side * 1.389, 1.217, .422),
            FRONT, .225, .268, "Armor", .035)
    vent_at = (side * (1.400 + armor * .27), -.408, 1.565 + armor * .66)
    axis = Vector((side * .14, .170, .975)).normalized()
    bracket(key, "Beveled upper cooling-grate carrier", vent_at, axis, .458, .801, "Armor", .066)
    center = Vector(vent_at) + axis * .039
    bracket(key, "Sunken cooling passage below upper grate", center, axis, .345, .664, "Graphite", .011)
    for index in range(13):
        delta = (index - 6) * .046
        bar = center + Vector((0, delta, -delta * .172)) + axis * .010
        bracket(key, "Recessed transverse cooling blade", bar, axis, .302, .018, "Trim", .010)
    for side_of_grate in (-1, 1):
        beam = center + Vector((side_of_grate * .169, 0, -side * side_of_grate * .024)) + axis * .015
        bracket(key, "Cooling passage side flange", beam, axis, .028, .637, "Trim", .012)
    for y, z in ((-.886, 1.591), (.034, 1.533)):
        for dx in (-.118, .118):
            lathe(key, "Concealed cooling grate fastener", "Trim", (vent_at[0] + dx, y, z + armor * .66),
                  axis, [(0, .022), (.010, .020)], 8)
    for y in (-1.119, -.728, -.330, .136, .492):
        screws(key, x + side * .028, [(y, .290)])
    strips(key, x + side * .028, .607, .364, .129)


def casemate(key, rank):
    armor = rank * .020
    lathe(key, "Rotating casemate flange", "Trim", (0, 0, 0), UP,
          [(.012, .598), (.038, .648), (.075, .650), (.114, .591)], 56)
    loft(key, "Full-width enclosed rear traverse beam", "Chassis", [
        (-1.623, 0, .197, 1.294, .183, .265, .047), (-1.473, 0, .228, 1.573, .231, .193, .065),
        (-1.030, 0, .203, 1.448, .201, .204, .063), (-.942, 0, .163, 1.275, .142, .171, .044)], .022)
    loft(key, "Rear ammunition vault across both side housings", "Armor", [
        (-1.618, 0, .683, 1.288, .509, .213, .118), (-1.457, 0, .712, 1.499, .591, .223, .159),
        (-1.135, 0, .691, 1.548, .610 + armor, .208, .150), (-.982, 0, .717, 1.337, .530 + armor, .147, .112)], .028)
    loft(key, "Narrow central pivot and service column", "Chassis", [
        (-1.117, 0, .356, .190, .320, .033, .045), (-.660, 0, .360, .192, .301, .044, .058),
        (.391, 0, .337, .186, .289, .036, .048), (.874, 0, .271, .153, .202, .033, .037)], .018)
    casemate_roof(key, armor)
    for side in (-1, 1):
        cheek_box(key, side, armor)
        side_x = side * (1.792 + armor * .71)
        cx = side * (1.419 + armor * .29)
        loft(key, "Enclosed outboard recoil vault", "Chassis", [
            (-1.580, cx, .610, .223, .442, .062, .088), (-1.313, cx, .687, .303, .579, .066, .105),
            (-.595, cx, .685, .303, .606 + armor, .053, .097), (.271, cx, .584, .294, .502 + armor, .062, .068),
            (.993, cx, .416, .233, .294, .061, .082)], .025)
        bracket(key, "Protected alert lens mount blending into the cheek", (side * 1.736, -.81, 1.25),
                (side, 0, 0), .331, .220, "Armor", .174)
        bracket(key, "Fixed red-alert lens well", (side * 1.843, -.81, 1.25), (side, 0, 0),
                .286, .142, "Graphite", .026)
        bracket(key, "Fixed interior recoil shield", (side * 1.174, .312, .466), (side, 0, 0),
                .668, .559, "Chassis", .044)
        lathe(key, "Casemate-mounted traverse bearing", "Trim", (side * 1.142, .470, .560), (side, 0, 0),
              [(0, .267), (.037, .382), (.120, .412), (.184, .389)], 40)
        lathe(key, "Inner shoulder chrome thrust ring", "Steel", (side * 1.115, .470, .560), (side, 0, 0),
              [(0, .246), (.010, .283), (.027, .304), (.029, .250), (.018, .223)], 36, True)
        if rank >= 1:
            box = [(-1.668, .312), (-1.761, .847), (-1.594, 1.123 + armor),
                   (-1.278, 1.137 + armor), (-1.094, .899), (-1.093, .488), (-1.275, .305)]
            shell(key, "Removable external armored power vault", "Armor", box, side_x - side * .036,
                  side_x + side * (.061 + armor * .62), .021)
        if rank >= 2:
            x = side_x + side * (.071 + armor * .62)
            bracket(key, "Recessed power-vault instrument pocket", (x, -1.368, .686), (side, 0, 0),
                    .224, .269, "Graphite", .019)
            for i in range(rank - 1):
                bracket(key, "Battery condition point", (x + side * .013, -1.435 + .046 * i, .718),
                        (side, 0, 0), .019, .064, "Amber diode", .007)
        if rank >= 4:
            bracket(key, "Supplemental forward shoulder panel", (side * 1.400, 1.229, .435), FRONT,
                    .241, .264, "Armor", .087)
            if rank >= 5:
                vent(key, (side * 1.391, 1.277, .435), FRONT, .156, .095, 3, "Steel")
    bracket(key, "Rear ammunition-vault access panel", (0, -1.626, .555), BACK, 1.211, .594, "Armor", .088)
    vent(key, (0, -1.683, .407), BACK, .781, .132, 8, "Steel")


def guide_collar(key, side):
    x = side * .73
    # The collar opens overhead for access to the breech. Its underside is a
    # continuous casting and its inboard faces clear the moving square jacket.
    profile = [(.169, .401), (.210, .410), (.580, .410), (.621, .415),
               (.667, .410), (.687, .400), (.687, .386), (.643, .385),
               (.232, .385), (.169, .387)]
    angles = [radians(157 + 226 * segment / 24) for segment in range(25)]
    count = len(angles)
    vertices = []
    for y, radius in profile:
        for angle in angles:
            # Relieve the inboard toe where the fixed turret ring rises into
            # the depressed cradle's swept envelope.
            inward = min(1.0, max(0.0, -side * cos(angle) * 2.8))
            relief = .321 * inward * ((y - .169) / .518) ** 1.35
            vertices.append((x + cos(angle) * radius, y - relief, sin(angle) * radius))
    faces = []
    for ring in range(len(profile)):
        start = ring * count
        following = (ring + 1) % len(profile) * count
        for segment in range(count - 1):
            faces.append((start + segment, start + segment + 1,
                          following + segment + 1, following + segment))
    faces.append(tuple(ring * count for ring in range(len(profile))))
    faces.append(tuple(ring * count + count - 1 for ring in reversed(range(len(profile)))))
    mesh.part(key, "Open steel guide collar around the recoil slide", "Trim", vertices, faces, .006)


def receiver_hood(key, x):
    # The upper mantlet moves with elevation, while the paired inner runners
    # keep the gun free to travel along the bore underneath it.
    outer = [(-.434, .306, .405), (-.343, .349, .431), (-.212, .377, .467),
             (.413, .377, .467), (.591, .377, .463), (.718, .376, .444),
             (.867, .361, .424), (.926, .355, .419)]
    inner_profile = [(.926, .398, .344), (.859, .393, .365), (.598, .397, .377),
                     (.102, .400, .377), (-.206, .403, .365), (-.352, .395, .339), (-.434, .369, .296)]
    cross_section = [(-1, .30), (-1, .52), (-.83, .77), (-.66, 1), (0, 1),
                     (.66, 1), (.83, .77), (1, .52), (1, .30)]
    sections = []
    for index, (width_ratio, height_ratio) in enumerate(cross_section):
        vertices = [(x + width * width_ratio, depth, crown * height_ratio)
                    for depth, width, crown in outer]
        angle = radians(162 - 18 * index)
        vertices.extend((x + max(-width, min(width, radius * cos(angle))), depth, radius * sin(angle))
                        for depth, radius, width in inner_profile)
        sections.append(vertices)
    width = len(sections[0])
    faces = [tuple(reversed(range(width)))]
    for index in range(len(sections) - 1):
        row = index * width
        next_row = row + width
        for column in range(width):
            following = (column + 1) % width
            faces.append((row + column, row + following, next_row + following, next_row + column))
    last_row = (len(sections) - 1) * width
    faces.append(tuple(range(last_row, last_row + width)))
    mesh.part(key, "Separate stepped armor mantlet over the gun root", "Armor",
              [point for section in sections for point in section], faces, .006, smooth=False)
    throat = [(.866, .402), (.881, .408), (.925, .408), (.940, .402),
              (.940, .389), (.898, .386), (.878, .388)]
    inner = []
    for i in range(19):
        angle = radians(28 + i * 124 / 18)
        inner.append([(x + radius * cos(angle), depth, radius * sin(angle)) for depth, radius in throat])
    mesh.ruled(key, "Recessed curved steel barrel aperture liner", "Trim", inner, .003)
    plate(key, "Inset inspection hatch on the crown of the mantlet", "Chassis", (x, .431, .479),
          octagon(.209, .159, .033, .027), .030, UP, .007)
    plate(key, "Removable mantlet maintenance plate", "Armor", (x, .439, .499),
          octagon(.177, .133, .028, .023), .031, UP, .006)
    rod(key, "Short mantlet cover hinge", "Trim", (x - .087, .309, .509), (x + .087, .309, .509), .019, 12)
    for dx in (-.122, .122):
        lathe(key, "Countersunk tool retainer on the mantlet hatch", "Trim", (x + dx, .535, .514), UP,
              [(0, .016), (.007, .014)], 8)


def build_cradle(key):
    for side in (-1, 1):
        x = side * .73
        outward = (side, 0, 0)
        lathe(key, "Elevation journal seated in the casemate bearing", "Steel", (side * 1.046, 0, 0), outward,
              [(0, .187), (.024, .226), (.055, .234), (.065, .218), (.099, .218)], 36)
        lathe(key, "Recessed dust lip around the journal", "Gasket", (side * 1.100, 0, 0), outward,
              [(0, .219), (.009, .235), (.016, .234), (.021, .221)], 32)
        arm = [(-.268, -.125), (-.235, .098), (-.131, .210), (.095, .198),
               (.333, .116), (.522, .075), (.631, -.067), (.589, -.224),
               (.343, -.312), (.108, -.331), (-.135, -.242)]
        shell(key, "Forged side arm carrying the recoiling gun", "Armor", arm, side * 1.052, side * 1.103, .015)
        gusset = [(.020, -.193), (.253, -.153), (.480, -.180), (.583, -.243),
                  (.452, -.325), (.253, -.368), (.084, -.354)]
        shell(key, "Lower rib tying the guide bed to the journal", "Chassis", gusset,
              side * .990, side * 1.073, .013)
        guide_collar(key, side)
        receiver_hood(key, x)
        shell(key, "Upper saddle from the bearing cap to the receiver", "Armor",
              [(-.121, .137), (-.083, .266), (.173, .317), (.398, .245),
               (.604, .169), (.563, .102), (.259, .114), (.055, .068)],
              side * 1.070, side * 1.109, .012)
        for offset in (-.136, .136):
            shaft = x + offset
            loft(key, "Replaceable steel bearing shoe under the slide runner", "Chassis", [
                (.146, shaft, -.300, .048, .032, .014, .012),
                (.237, shaft, -.304, .069, .037, .017, .013),
                (.546, shaft, -.309, .067, .038, .017, .014),
                (.668, shaft, -.301, .054, .026, .014, .011)], .007)
            for edge in (-1, 1):
                guide = shaft + edge * .058
                loft(key, "Hardened runner retainer", "Steel", [
                    (.206, guide, -.266, .011, .024, .004, .008),
                    (.295, guide, -.258, .013, .031, .005, .006),
                    (.532, guide, -.258, .013, .031, .005, .006),
                    (.640, guide, -.271, .011, .020, .004, .007)], .004)
        panel = (side * 1.107, .300, -.061)
        bracket(key, "Recessed guide-lubrication access", panel, outward, .177, .116, "Graphite", .016)
        screws(key, side * 1.109, [(-.141, .133), (.386, .040), (.363, -.215)])


def gun(key, side, rank):
    x = .73 * side
    armor = rank * .010
    lathe(key, "Forged gun and deep muzzle interior", "Steel", (x, 0, 0), FRONT,
          [(.541, .112), (.598, .176), (.673, .228), (.781, .269), (.904, .311),
           (1.191, .307), (1.405, .261), (1.591, .236 + armor), (2.151, .210 + armor),
           (2.720, .192 + armor * .63), (3.321, .159 + armor * .37), (3.742, .147),
           (3.894, .157), (3.894, .110), (3.715, .105), (.541, .087)], 40, True)
    loft(key, "Squared armored breech and guide shoe", "Armor", [
        (.542, x, .024, .142, .146, .037, .044), (.659, x, .016, .237 + armor * .25, .213, .046, .058),
        (.725, x, .011, .291 + armor * .43, .279, .062, .069),
        (1.159, x, .015, .266 + armor * .37, .255, .048, .050), (1.389, x, .015, .216, .197, .044, .047)], .015)
    for offset in (-.136, .136):
        shaft = x + offset
        loft(key, "Longitudinal slide runner fixed to the recoiling gun", "Steel", [
            (.551, shaft, -.233, .028, .025, .009, .006), (.729, shaft, -.243, .043, .039, .011, .010),
            (1.756, shaft, -.243, .042, .039, .010, .010), (1.842, shaft, -.224, .035, .026, .008, .008)], .006)
    for y, radius, length in ((1.404, .296, .202), (1.851, .266, .154), (2.326, .233, .129), (3.012, .198, .092)):
        radius += armor * .40
        lathe(key, "Stepped sleeve and wear flange", "Trim", (x, y, 0), FRONT,
              [(0, radius * .89), (.023, radius), (length - .027, radius), (length, radius * .85)], 32)
    if rank >= 1:
        lift = .225 + armor * .28
        loft(key, "Armored barrel umbilical shoe", "Armor", [
            (.866, x, lift, .151, .060, .032, .019), (1.321, x, lift, .169, .077, .035, .022),
            (1.713 + armor * 5, x, lift, .146, .060, .036, .017)], .012)
    if rank >= 3:
        for dx in (-.151, .151):
            jack(key, (x + dx, .717, -.137), (x + dx, 1.569 + armor * 4, -.165), .042)
    if rank >= 5:
        bracket(key, "Replaceable breech tool plate", (x, 1.109, .327), UP, .238, .245, "Trim", .041)
    lathe(key, "Brake body rear octagonal collar", "Trim", (x, 3.819, 0), FRONT,
          [(0, .177), (.051, .214), (.141, .222), (.177, .216), (.177, .125), (0, .117)], 16, True)
    for sign in (-1, 1):
        loft(key, "Full-length web enclosing the port row", "Armor", [
            (3.841, x, sign * .147, .153, .046, .030, .018), (3.994, x, sign * .188, .196, .037, .034, .014),
            (4.542, x, sign * .187, .188, .039, .031, .014), (4.655, x, sign * .151, .158, .040, .028, .016)], .010)
        for center in (4.000, 4.141, 4.286, 4.435, 4.570):
            yz = [(center - .027, -.158), (center + .026, -.151),
                  (center + .029, .149), (center - .029, .154)]
            shell(key, "Muzzle brake port wall with real opening", "Armor", yz,
                  x + sign * .143, x + sign * .199, .009)
    lathe(key, "Octagonal open muzzle crown", "Trim", (x, 4.601, 0), FRONT,
          [(0, .210), (.029, .232), (.099, .219), (.099, .114), (.065, .110), (0, .117)], 16, True)


def range_head(key, rank):
    lift = rank * .036
    loft(key, "Serviceable central director pedestal", "Chassis", [
        (-1.273, 0, 1.296, .287, .155, .057, .044), (-1.137, 0, 1.415, .325, .182, .065, .062),
        (-.706, 0, 1.410 + lift * .3, .327, .182 + lift * .3, .065, .060),
        (-.535, 0, 1.319, .254, .107, .052, .044)], .018)
    loft(key, "Wide rectangular armor for director optics", "Armor", [
        (-1.322, 0, 1.613 + lift, .308, .151, .043, .048), (-1.189, 0, 1.651 + lift, .360, .157, .047, .041),
        (-.704, 0, 1.633 + lift, .342, .133, .053, .036), (-.571, 0, 1.613 + lift, .283, .102, .034, .039)], .015)
    bracket(key, "Deepblack optic sockets", (0, -.553, 1.616 + lift), FRONT,
            .506, .181, "Graphite", .043)
    for dx, dz, radius in ((-.168, -.013, .060), (.142, .018, .058), (.144, -.055, .029)):
        bore = (dx, -.525, 1.616 + dz + lift)
        lathe(key, "Steel shade for rangefinder glass", "Steel", bore, FRONT,
              [(0, radius), (.038, radius), (.041, radius * .75), (0, radius * .74)], 28, True)
        lathe(key, "Recessed rangefinder glass", "Glass", bore, FRONT,
              [(.003, radius * .71), (.021, radius * .61), (.027, radius * .42)], 24)
    if rank >= 2:
        at = (-.446, -1.174, 1.543 + lift * .61)
        lathe(key, "Armored director antenna root", "Trim", at, UP, [(0, .066), (.087, .054), (.123, .040)], 20)
        lathe(key, "Long protected range aerial", "Steel", at, UP,
              [(.101, .025), (.241, .022), (.418 + rank * .047, .009)], 16)
    if rank >= 4:
        bracket(key, "Prismatic secondary director", (.352, -.904, 1.639 + lift), FRONT,
                .259, .249, "Armor", .264)
    if rank == 5:
        radar(key, (0, -1.101, 1.870 + lift), .829)


def build(keys, rank):
    base, head, weapon, scan, feed = keys
    skirt(base, rank)
    casemate(head, rank)
    range_head(scan, rank)
    for side in (-1, 1):
        gun(weapon, side, rank)
    cartridge(feed, .698 + rank * .065, .523 + rank * .059, .337 + rank * .016, "Armor")
    vent(feed, (0, -.260 - rank * .028, .033), BACK, .464 + rank * .029, .123, 4 + rank, "Steel")
