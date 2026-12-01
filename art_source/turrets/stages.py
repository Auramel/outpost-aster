"""Model the rank-specific fitted assemblies and Stinger's light service chassis."""
from geometry import (mesh, loft, plate, octagon, lathe, rod, hose, bolt, vent,
                      diagonal_mount, bearing, optics, cartridge, ripped, bracket, FRONT, UP)

# Positions are local to the moving assembly named in the Godot mounting code.
# Each entry locates a row of four substantial fitted plates, ribs or auxiliary cases.
RANK_TRAINS = {
    "thresher": {
        "thresher_drive": ("top", .464, -.058, .104, .064, .071, .044),
        "thresher_sleeve": ("ring", 0, -.087, 0, .057, .141, .025),
        "thresher_optics": ("top", .092, -.116, .121, .059, .069, .045),
        "thresher_feed": ("top", .393, -.384, .156, .105, .13, .057),
        "thresher_brace": ("top", .598, -.141, .124, .071, .103, .048),
        "thresher_dock": ("top", .11, -.087, .055, .058, .061, .029),
    },
    "stinger": {
        "stinger_coil": ("top", .414, -.322, .347, .139, .162, .064),
        "stinger_jacket": ("ring", 0, 1.14, .015, .266, .152, .057),
        "stinger_scope": ("top", .125, -.492, .613, .095, .081, .045),
        "stinger_reserve": ("top", .339, -.75, .181, .088, .141, .043),
        "stinger_brace": ("top", .419, -.30, .19, .094, .123, .065),
    },
    "dragonfly": {
        "dragonfly_servos": ("top", .89, -.345, .33, .100, .091, .070),
        "dragonfly_clamps": ("top", .72, .823, .521, .133, .107, .087),
        "dragonfly_optics": ("top", .114, -.425, .687, .096, .071, .051),
        "dragonfly_reserve": ("top", .316, -.789, .098, .075, .125, .064),
        "dragonfly_skid": ("top", .771, -.49, .274, .096, .137, .055),
    },
    "bulba": {
        "bulba_cycling": ("top", .633, -.798, .312, .104, .149, .055),
        "bulba_nose_armor": ("top", .828, .589, .532, .098, .108, .058),
        "bulba_optics": ("top", .093, -.107, .626, .077, .081, .051),
        "bulba_reserve": ("top", .338, -.811, -.022, .099, .129, .056),
        "bulba_expansion": ("flank", .996, -.289, -.188, .175, .073, .051),
    },
    "dreadnought": {
        "dreadnought_salvos": ("top", .944, -.503, .433, .208, .235, .107),
        "dreadnought_damage": ("twin_ring", .73, -.213, 0, .189, .278, .083),
        "dreadnought_range": ("top", .258, -.132, .367, .119, .173, .079),
        "dreadnought_radius": ("flank", 1.894, -.285, -.013, .147, .147, .087),
    },
}


def rank_parts(family):
    for group, (style, x, start, z, step, width, depth) in RANK_TRAINS[family].items():
        for rank in range(2, 6):
            name = f"{group}_r{rank}"
            y = start + (rank - 2) * step
            if style.endswith("ring"):
                for side in (-1, 1) if style == "twin_ring" else (1,):
                    lathe(name, "Split structural hoop", "Trim", (x * side, y, z), FRONT,
                          [(0, width - .019), (.009, width), (depth * .79, width),
                           (depth, width - .018), (depth, width - .038), (0, width - .038)], 36, True)
                continue
            for side in (-1, 1):
                axis = (side, 0, 0) if style == "flank" else UP
                point = (side * x, y, z)
                plate(name, "Interlocking load shoe", "Chassis", point,
                      octagon(step * .54, width * .54, step * .14, width * .18),
                      depth, axis, depth * .13)
                offset = mesh.Vector(point) + mesh.Vector(axis) * depth * .57
                plate(name, "Replaceable raised contact pad", "Trim", offset,
                      octagon(step * .38, width * .40, step * .08, width * .11),
                      depth * .28, axis, depth * .055)
                bolt(name, offset + mesh.Vector(axis) * depth * .17, axis, depth * .18, True)



def late_armor(family):
    if family == "thresher":
        group = "thresher_feed_r5"
        for side in (-1, 1):
            x = side * .575
            loft(group, "Armored link-feed bridge", "Naval armor", [
                (-.382, x, .168, .091, .063, .021, .021),
                (-.222, x, .208, .133, .116, .040, .032),
                (.252, x - side * .057, .224, .123, .101, .038, .034),
                (.468, x - side * .105, .169, .087, .069, .026, .021),
            ], .016)
            vent(group, (side * .693, -.073, .223), (side, 0, 0), .220, .091, 7, "Trim")
            rod(group, "Feed bridge locking pin", "Steel", (x, .36, .141),
                (side * .695, .36, .141), .028, 20)
    elif family == "dragonfly":
        group = "dragonfly_optics_r5"
        loft(group, "Raised sealed optical cradle", "Naval armor", [
            (-.456, 0, .635, .175, .104, .055, .034),
            (-.320, 0, .709, .209, .134, .071, .044),
            (.002, 0, .724, .191, .128, .057, .044),
            (.213, 0, .685, .134, .098, .049, .029),
        ], .017)
        for side in (-1, 1):
            optics(group, (side * .087, .218, .712), .111, .123, .096, "Armor")
            hose(group, "Cradle yaw loop", "Gasket", [(side * .163, -.356, .597),
                 (side * .246, -.268, .555), (side * .234, -.120, .475)], .022, 6)
    elif family == "bulba":
        group = "bulba_nose_armor_r5"
        for side in (-1, 1):
            x = side * .895
            loft(group, "Replaceable stand-off pod shield", "Naval armor", [
                (.246, x, .495, .071, .049, .023, .017),
                (.443, x, .558, .115, .079, .032, .027),
                (.632, x, .583, .119, .085, .032, .030),
                (.742, x, .547, .082, .063, .028, .021),
            ], .014)
            for y in (.402, .598):
                bolt(group, (side * 1.005, y, .555), (side, 0, 0), .024, True)
    elif family == "dreadnought":
        group = "dreadnought_range_r5"
        loft(group, "Raised rangefinder citadel", "Naval armor", [
            (-.563, 0, .024, .226, .13, .065, .049),
            (-.400, 0, .246, .355, .253, .095, .063),
            (.115, 0, .275, .372, .261, .105, .064),
            (.398, 0, .168, .304, .187, .078, .060),
        ], .024)
        vent(group, (0, -.562, .173), (0, -1, 0), .360, .127, 8, "Trim")
        for side in (-1, 1):
            optics(group, (side * .19, .399, .259), .163, .226, .147, "Armor")


def stinger():
    # The high-end reference stays intact. The early carriage exposes its oscillator rails.
    diagonal_mount("stinger_base", 4, .67, 1.31, .46, "Armor")
    for side in (-1, 1):
        for end in (-1, 1):
            axis = mesh.Vector((side, end, 0)).normalized()
            tangent = mesh.Vector((-axis.y, axis.x, 0))
            rings = [[tuple(axis * r + tangent * side_offset + mesh.Vector((0, 0, z)))
                      for r, z in ((.57, .075), (.69, .045), (1.33, .033), (1.33, .109),
                                   (1.21, .134), (.69, .183), (.57, .154))]
                     for side_offset in (-.072, .072)]
            mesh.ruled("stinger_base", "Diagonal forged shoe bridge", "Chassis", rings, .009)
            rod("stinger_base", "Diagonal retaining rail", "Armor", axis * .67 + mesh.Vector((0, 0, .173)),
                axis * 1.24 + mesh.Vector((0, 0, .125)), .032, 18)
    g = "stinger_head"
    lathe(g, "Azimuth bellows", "Graphite", (0, 0, -.525), UP,
          [(0, .389), (.37, .369), (.42, .434), (.52, .418)], 48)
    for index in range(6):
        lathe(g, "Ribbed torsional isolator", "Trim", (0, 0, -.493 + index * .065), UP,
              [(0, .384), (.008, .425), (.023, .425), (.029, .377)], 40)
    for side in (-1, 1):
        x = side * .45
        loft(g, "Forged pitch fork", "Armor", [
            (-.41, x, -.09, .11, .13, .05, .047), (-.18, x, -.05, .17, .237, .069, .074),
            (.2, x, -.045, .15, .235, .063, .057), (.37, x, -.118, .10, .121, .041, .047)
        ])
        bearing(g, (side * .598, 0, 0), side, .188)
        hose(g, "Pitch sensor bus", "Gasket", [(x, -.24, -.35), (side * .51, -.39, -.22),
                                               (side * .54, -.37, -.08)], .025, 5)
    g = "stinger_breech"
    loft(g, "Central alloy oscillator", "Chassis", [
        (-.78, 0, .172, .29, .164, .075, .065), (-.614, 0, .196, .36, .225, .099, .068),
        (.15, 0, .167, .351, .213, .089, .070), (.483, 0, .101, .262, .152, .057, .038)
    ], .019)
    vent(g, (0, -.792, .201), (0, -1, 0), .50, .19, 9, "Trim")
    optics(g, (.139, .379, .332), .121, .164, .078, "Armor")
    for side in (-1, 1):
        rod(g, "Exposed slide bearing", "Steel", (side * .252, -.23, .008),
            (side * .252, .653, .008), .053, 26)
        bracket(g, "Travel guide flange", (side * .318, -.395, .405), UP, .113, .264, "Trim", .044)
    g = "stinger_barrel"
    loft(g, "Serrated guide spine", "Chassis", [
        (.21, 0, .049, .166, .132, .052, .037), (.82, 0, .047, .157, .118, .040, .028),
        (1.42, 0, .03, .132, .101, .037, .025), (2.415, 0, .022, .095, .077, .026, .019)
    ])
    lathe(g, "Hollow forward ferrule", "Steel", (0, 2.264, .015), FRONT,
          [(0, .094), (.143, .127), (.312, .123), (.346, .10), (.346, .058),
           (.310, .05), (0, .048)], 48, True)
    cartridge("stinger_cartridge", .421, .397, .304)

    for side in (-1, 1):
        g = "stinger_coil"
        x = .43 * side
        loft(g, "Detachable outboard induction pack", "Armor", [
            (-.689, x, .214, .13, .129, .041, .040), (-.562, x, .284, .212, .195, .075, .064),
            (.237, x, .244, .202, .176, .057, .052), (.439, x, .194, .141, .137, .047, .046)
        ], .018)
        vent(g, (side * .642, -.305, .244), (side, 0, 0), .325, .132, 8, "Trim")
        optics(g, (x, .447, .245), .112, .098, .067, "Chassis")
        g = "stinger_reserve"
        loft(g, "Rear reserve power and ammunition bay", "Chassis", [
            (-.912, side * .311, .031, .146, .105, .04, .033), (-.818, side * .33, .039, .198, .141, .054, .036),
            (-.573, side * .33, .055, .153, .119, .044, .034)
        ], .012)
        hose("stinger_brace", "Damped elevation stabilizer", "Steel",
             [(side * .45, -.307, -.21), (side * .549, -.356, -.12), (side * .581, -.38, .08),
              (side * .524, -.328, .21)], .051, 5)
    for y in (1.11, 1.56, 1.91):
        lathe("stinger_jacket", "Machined jacket shell clamp", "Trim", (0, y, .015), FRONT,
              [(0, .129), (.027, .152), (.122, .151), (.141, .125),
               (.141, .105), (0, .106)], 40, True)
    optics("stinger_scope", (0, -.384, .509), .33, .257, .113, "Armor")
    loft("stinger_wreck", "Torn induction receiver", "Carbon scale", [
        (-.62, .08, .273, .325, .17, .081, .068), (-.205, -.09, .36, .538, .221, .15, .097),
        (.187, -.039, .281, .478, .193, .092, .081), (.587, .074, .204, .206, .089, .061, .033)
    ], .019)
    ripped("stinger_wreck", .526, .32, 1.18)


def payload(family):
    name = f"{family}_payload"
    # A keyed magazine face with a physically different cassette latch.
    color = {"thresher": "Red ceramic", "stinger": "Naval armor",
             "dragonfly": "Pale zinc", "bulba": "Red ceramic"}[family]
    plate(name, "Special ammunition armored cap", color, (0, -.220, .042),
          octagon(.211, .107, .036, .038), .056, (0, -1, 0), .013)
    for x in (-.166, .166):
        bracket(name, "Captive load gate", (x, -.25, .038), (0, -1, 0), .069, .141, "Trim", .035)
        bolt(name, (x, -.277, -.002), (0, -1, 0), .018, True)


def thresher_details():
    for side, name in ((-1, "thresher_drum_left"), (1, "thresher_drum_right")):
        x = side * .805
        lathe(name, "Circular belt drum with inset keeper", "Armor", (x, -.125, -.065), (side, 0, 0),
              [(0, .23), (.095, .24), (.161, .223), (.174, .185), (.18, .144)], 48)
        lathe(name, "Belt drum end plate", "Trim", (side * .979, -.125, -.065), (side, 0, 0),
              [(0, .141), (.02, .129), (.021, .051)], 36)
        for i in range(9):
            t = i / 8
            z = -.252 - .12 * (4 * t * (1 - t)) + .194 * t
            plate(name, "Interlocked articulated feed link", "Graphite",
                  (side * (.782 - .208 * t), -.143 + t * .446, z),
                  octagon(.045, .044, .009, .008), .032, UP, .007)
    for side in (-1, 1):
        bracket("thresher_feed", "Feed trunk lower saddle", (side * .40, -.03, .12), UP, .253, .57,
                "Armor", .09)


def dragonfly_details():
    from math import cos, sin, tau

    rows = [(-.303, .566), (-.198, .609), (-.056, .614), (.118, .576),
            (.280, .472), (.422, .376), (.542, .258), (.599, .119)]
    for segment in range(10):
        first = segment * tau / 10 + .019
        last = (segment + 1) * tau / 10 - .019
        angles = [first + (last - first) * j / 5 for j in range(6)]
        rings = [[(sin(a) * r, cos(a) * r * 1.095, z) for a in angles] for z, r in rows]
        points = sum(rings, [])
        faces = [(a * 6 + b, a * 6 + b + 1, (a + 1) * 6 + b + 1, (a + 1) * 6 + b)
                 for a in range(len(rings) - 1) for b in range(5)]
        mesh.part("dragonfly_head", "Curved segmented dome skin",
                         "Armor" if segment in (0, 4, 5, 9) else "Naval armor", points, faces)
        # Keep the aperture lip closed and retain the curved skin in the near LOD.
        for obj in mesh.PARTS["dragonfly_head"]["high"][-1:] + mesh.PARTS["dragonfly_head"]["game"][-1:]:
            wall = obj.modifiers.new("Shell thickness", "SOLIDIFY")
            wall.thickness = .024
    lathe("dragonfly_head", "Segment crown joint", "Trim", (0, 0, .577), UP,
          [(0, .140), (.034, .131), (.038, .09)], 32)


def create(family):
    if family in RANK_TRAINS and family != "stinger":
        import geometry
        builder, names = geometry.FAMILIES[family]
    else:
        builder = stinger
        names = ("stinger_base", "stinger_head", "stinger_breech", "stinger_barrel",
                 "stinger_cartridge", "stinger_coil", "stinger_jacket", "stinger_scope",
                 "stinger_reserve", "stinger_brace", "stinger_wreck")
    if family == "thresher":
        names += ("thresher_feed",)
    if family != "dreadnought":
        names += (f"{family}_payload",)
    names += tuple(f"{part}_r{rank}" for part in RANK_TRAINS[family] for rank in range(2, 6))

    root = mesh.bpy.context.scene.collection
    high = mesh.collection("01 Editable high-poly", root)
    low = mesh.collection("02 Gameplay cages", root)
    mesh.PARTS = {name: {"high": [], "game": []} for name in names}
    mesh.COLLECTIONS = {(name, quality): mesh.collection(name, parent)
                        for name in names for quality, parent in (("high", high), ("game", low))}
    builder()
    if family == "thresher":
        thresher_details()
    if family == "dragonfly":
        dragonfly_details()
    if family != "dreadnought":
        payload(family)
    rank_parts(family)
    late_armor(family)
    return high, low, names
