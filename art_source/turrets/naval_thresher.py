"""T-1 deck turret. Blender coordinates are +Y forward, +Z up."""
from math import cos, sin, tau

from geometry import (BACK, FRONT, UP, bracket, hose, lathe, loft, mesh, octagon,
                      plate, rod, sensor, shell, vent)
from mathutils import Vector

RANKS = range(6)
CHANGING = ("turret_base", "turret_head", "thresher_mount", "thresher_left",
            "thresher_right", "thresher_sight", "thresher_feed")
FIXED = ("thresher_cartridge", "thresher_payload", "thresher_dock", "thresher_drum_left",
         "thresher_drum_right", "turret_damage_light", "turret_damage_heavy", "thresher_wreck")


def name_at(part, rank):
    return part if rank == 0 else f"{part}_r{rank}"


def finishes():
    mesh.FINISHES.update({
        "Armor": ("#27292d", "#66615b", .58, .14, 0),
        "Chassis": ("#1d2024", "#555658", .61, .21, 0),
        "Trim": ("#414449", "#857663", .48, .35, 0),
        "Steel": ("#47474e", "#928776", .37, .82, 0),
        "Graphite": ("#191e22", "#56514a", .64, .19, 0),
        "Caution enamel": ("#b58a25", "#d0a151", .58, .08, 0),
        "Service glass": ("#a17533", "#c5a865", .42, .16, .43),
        "TurretScanLamp": ("#327a88", "#9dced2", .23, .10, .45),
        "Exposed alloy": ("#817359", "#a69880", .63, .49, 0),
    })
    for name in ("Armor", "Chassis", "Trim", "Steel", "Caution enamel"):
        mat = mesh.shade(name)
        nodes = mat.node_tree.nodes
        link = mat.node_tree.links.new
        source = nodes.get("Principled BSDF")
        coordinate = nodes.new("ShaderNodeNewGeometry")
        islands = nodes.new("ShaderNodeTexVoronoi")
        islands.feature = "DISTANCE_TO_EDGE"
        islands.inputs["Scale"].default_value = 63
        link(coordinate.outputs["Position"], islands.inputs["Vector"])
        fine = nodes.new("ShaderNodeTexNoise")
        fine.inputs["Scale"].default_value = 105
        fine.inputs["Detail"].default_value = 3
        link(coordinate.outputs["Position"], fine.inputs["Vector"])
        scratches = nodes.new("ShaderNodeMapRange")
        scratches.inputs["From Min"].default_value = .033
        scratches.inputs["From Max"].default_value = .119
        scratches.inputs["To Min"].default_value = .98
        scratches.inputs["To Max"].default_value = 0
        link(islands.outputs[0], scratches.inputs["Value"])
        chip = nodes.new("ShaderNodeMath")
        chip.operation = "GREATER_THAN"
        chip.inputs[1].default_value = .57 if name != "Caution enamel" else .54
        link(fine.outputs[0], chip.inputs[0])
        worn = nodes.new("ShaderNodeMath")
        worn.operation = "MULTIPLY"
        link(chip.outputs[0], worn.inputs[0])
        link(scratches.outputs[0], worn.inputs[1])
        tint = nodes.new("ShaderNodeMixRGB")
        tint.inputs[2].default_value = mesh.linear_rgba("#9b815b" if name != "Caution enamel" else "#524839")
        link(worn.outputs[0], tint.inputs[0])
        link(source.inputs["Base Color"].links[0].from_socket, tint.inputs[1])
        patina = nodes.new("ShaderNodeTexNoise")
        patina.inputs["Scale"].default_value = 8.7
        patina.inputs["Detail"].default_value = 5
        link(coordinate.outputs["Position"], patina.inputs["Vector"])
        coat = nodes.new("ShaderNodeMapRange")
        coat.inputs["From Min"].default_value = .33
        coat.inputs["From Max"].default_value = .73
        coat.inputs["To Min"].default_value = .12
        coat.inputs["To Max"].default_value = .54
        link(patina.outputs[0], coat.inputs["Value"])
        field = nodes.new("ShaderNodeMixRGB")
        field.inputs[2].default_value = mesh.linear_rgba("#100e0d" if name != "Caution enamel" else "#8a6221")
        link(coat.outputs[0], field.inputs[0])
        link(tint.outputs[0], field.inputs[1])
        link(field.outputs[0], source.inputs["Base Color"])
        bump = nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = .22
        bump.inputs["Distance"].default_value = .009
        link(fine.outputs[0], bump.inputs["Height"])
        link(bump.outputs[0], source.inputs["Normal"])


def mark(group, point, axis, count, size):
    normal = Vector(axis).normalized()
    across = Vector((-normal.y, normal.x, 0))
    for ix in range(count):
        p = Vector(point) + across * ((ix - (count - 1) / 2) * size * .72)
        outline = [(-.36 * size, -.48 * size), (.08 * size, -.48 * size),
                   (.47 * size, .48 * size), (.03 * size, .48 * size)]
        plate(group, "Non-slip yellow stencil", "Caution enamel", p, outline,
              .003, normal, .001)


def fastener(group, at, axis, size=.012, high_only=False):
    lathe(group, "Flush captive fastener", "Graphite", at, axis,
          [(0, size), (.004, size), (.005, size * .6)], 10, detail=high_only)
    p = Vector(at) + Vector(axis) * .004
    lathe(group, "Countersunk tool recess", "Trim", p, axis,
          [(0, size * .46), (.002, size * .43)], 6, detail=high_only)


def rack(group, point, axis, w, h, count=6):
    bracket(group, "Inset service grille surround", point, axis, w + .035, h + .027, "Trim", .024)
    vent(group, Vector(point) + Vector(axis) * .018, axis, w, h, count, "Graphite")


def lamp(group, point, axis, w, h):
    bracket(group, "Recessed lamp housing", point, axis, w + .046, h + .025, "Graphite", .019)
    bracket(group, "Amber service index", Vector(point) + Vector(axis) * .009,
            axis, w, h, "Service glass", .008)


def base(group, rank):
    r = .785 + .020 * rank
    lathe(group, "Bolted deck ring", "Chassis", (0, 0, 0), UP,
          [(.027, r + .02), (.092, r + .02), (.134, r - .01), (.240, r - .112),
           (.277, r - .130), (.31, r - .140)], 64)
    lathe(group, "Recess under ring gear", "Graphite", (0, 0, 0), UP,
          [(.24, .634), (.33, .624), (.37, .56), (.414, .568)], 64)
    lathe(group, "Upper slewing bearing seat", "Steel", (0, 0, 0), UP,
          [(.364, .562), (.382, .594), (.44, .594), (.46, .562)], 64)
    for i in range(32):
        angle = tau * i / 32
        d = Vector((cos(angle), sin(angle), 0))
        plate(group, "Machined azimuth drive tooth", "Trim", d * .613 + Vector((0, 0, .303)),
              octagon(.018, .035, .004, .006), .031, d, .003)
    for i in range(12):
        angle = tau * (i + .5) / 12
        footprint = tau * (.40 if rank < 2 else .46) / 12
        panels = []
        for a in (angle - footprint, angle + footprint):
            panels.append([(cos(a) * rr, sin(a) * rr, z)
                           for rr, z in ((r - .047, .02), (r + .065, .018), (r + .062, .087),
                                        (r + .018, .135), (r - .091, .234 + .012 * rank),
                                        (r - .150, .250 + .012 * rank), (r - .154, .204))])
        mesh.ruled(group, "Sloped segmented bearing skirt", "Armor", panels, .012)
        d = Vector((cos(angle), sin(angle), 0))
        transverse = Vector((-d.y, d.x, 0))
        if i % 3 == 0:
            rack(group, d * (r + .058) + Vector((0, 0, .071)), d, .157 + .008 * rank, .061, 4)
        elif i % 3 == 1 and rank >= 1:
            lamp(group, d * (r + .060) + Vector((0, 0, .071)), d, .11, .016)
        if rank >= 3 and i % 3 == 2:
            mark(group, d * (r + .063) + Vector((0, 0, .067)), d, 3, .054)
        for side in (-1, 1):
            fastener(group, d * (r + .056) + transverse * side * .11 + Vector((0, 0, .076)), d)
        if rank >= 4 and i % 2 == 0:
            rod(group, "Deck pad hanger", "Steel", d * (r - .18) + Vector((0, 0, .13)),
                d * (r + .067) + Vector((0, 0, .044)), .033, 12)


def turret_hull(group, rank):
    width = (.718, .736, .762, .785, .824, .856)[rank]
    cw = width - .155
    lathe(group, "Rotating mantle over fixed deck ring", "Armor", (0, 0, 0), UP,
          [(-.362, .526), (-.34, .558), (-.290, .566), (-.274, .603), (-.218, .594),
           (-.15, .55), (-.137, .525)], 64)
    lathe(group, "Azimuth dust seal", "Graphite", (0, 0, 0), UP,
          [(-.371, .526), (-.337, .535), (-.330, .566)], 64)
    loft(group, "Welded receding upper bridge", "Chassis", [
        (-.77, 0, .086, .40, .198, .105, .055), (-.65, 0, .150, .573, .264, .122, .078),
        (-.28, 0, .149, .545, .258, .088, .075), (.005, 0, .183, .411, .210, .101, .065),
        (.20, 0, .262, .232, .125, .051, .043)
    ], .019)
    loft(group, "Overhead bridge armour", "Armor", [
        (-.651, 0, .397, .474, .062, .105, .025), (-.30, 0, .415, .453, .071, .128, .026),
        (.014, 0, .390, .406, .077, .096, .037), (.204, 0, .328, .349, .048, .090, .026)
    ], .012)
    for side in (-1, 1):
        cx = side * (cw - .074)
        prow = side * (.646 + .018 * rank)
        loft(group, "Forged cheek armour outside the gun bay", "Armor", [
            (-.813 - .024 * rank, cx, .079, .122 + .004 * rank, .202, .038, .054),
            (-.632 - .018 * rank, cx, .109, .217 + .003 * rank, .298, .059, .074),
            (-.208, prow - side * .015, .106, .116, .307, .035, .097),
            (.121, prow, .025, .112, .254, .026, .072),
            (.433 + .022 * rank, prow + side * .010, -.046, .096, .167, .028, .055),
            (.507 + .022 * rank, prow + side * .019, -.087, .072, .104, .024, .035),
        ], .014)
        x = side * (cw + .148 + .002 * rank)
        outer = (side, 0, 0)
        shell(group, "Angled applique plate and shadow seam", "Trim",
              [(-.644, -.141), (-.570, -.201), (.251, -.159), (.389, -.073),
               (.286, .043), (.006, .331), (-.432, .350), (-.605, .246)],
              x - side * .019, x + side * (.018 + .005 * rank), .014)
        shell(group, "Outer sacrificial armor panel", "Armor",
              [(-.616, -.141), (-.551, -.181), (.191, -.142), (.334, -.075),
               (.255, .025), (-.021, .296), (-.415, .315), (-.574, .227)],
              x + side * (.012 + .005 * rank), x + side * (.032 + .006 * rank), .009)
        x += side * (.033 + .006 * rank)
        shell(group, "Recessed plate joint", "Graphite",
              [(-.081, -.130), (-.069, -.137), (.119, .100), (.107, .114)],
              x, x + side * .0032, .0007)
        for y in (-.442, -.224):
            bracket(group, "Stamped lower access dog", (x, y, -.125), outer, .058, .042, "Graphite", .013)
            fastener(group, (x + side * .010, y, -.125), outer, .010)
        hose(group, "Replaceable service step", "Steel",
             [(x, -.277, .016), (x + side * .034, -.263, .014), (x + side * .035, -.193, .013),
              (x, -.176, .016)], .011, 5)
        for y, z in [(-.58, -.12), (-.48, .262), (-.263, .276), (-.028, .256),
                     (.18, .055), (.285, -.074), (-.275, -.153), (.035, -.14)]:
            fastener(group, (x, y, z), outer, .012)
        if rank:
            mark(group, (x, .107, -.080), outer, 3, .095)
        bracket(group, "Armored service lid", (x, -.380, .179), outer, .208 + rank * .021, .102, "Trim", .013)
        if rank >= 3:
            rack(group, (x, -.368, .178), outer, .16 + rank * .018, .058)
        if rank >= 4:
            lamp(group, (x, -.407, -.037), outer, .119, .028)
        if rank >= 2:
            # Welded additional rear block set outside the recoil envelope.
            xx = cx + side * (.038 + .010 * rank)
            loft(group, "Rear capacitor armour saddle", "Chassis", [
                (-1.005, xx, -.009, .126, .123, .040, .045),
                (-.900, xx, .040, .194, .200, .056, .079),
                (-.654, xx, .056, .198, .211, .053, .070),
                (-.565, xx, .058, .167, .156, .053, .061)
            ], .018)
            rack(group, (xx, -1.004, .021), BACK, .205, .116, 5)
            if rank >= 4:
                lamp(group, (xx, -1.009, -.067), BACK, .139, .015)
        hose(group, "Protected hydraulic return", "Graphite",
             [(side * .719, .322, -.178), (side * .624, .352, -.237),
              (side * .546, .264, -.284), (side * .531, .100, -.280)], .029, 6)
        hose(group, "Detachable armor lifting loop", "Steel",
             [(side * .493, -.49, .393), (side * .490, -.467, .452),
              (side * .490, -.336, .452), (side * .493, -.319, .388)], .016, 6)
    for side in (-1, 1):
        for y in (-.498, -.235):
            bracket(group, "Countersunk roof mounting pad", (side * .347, y, .467), UP,
                    .118, .080, "Chassis", .012)
            fastener(group, (side * .347, y, .477), UP, .013)
    rack(group, (0, -.775, .209), BACK, .36, .12, 8)
    for x in (-.232, .232):
        bracket(group, "Keyed rear maintenance socket", (x, -.788, .19), BACK, .062, .111, "Graphite")


def cradle(group, rank):
    # All external trunnion arms stay between the two stationary cheek plates.
    loft(group, "U-shaped oscillating gun cradle spine", "Graphite", [
        (-.27, 0, -.049, .342, .126, .052, .053), (.095, 0, -.092, .388, .121, .059, .061),
        (.416 + .014 * rank, 0, -.118, .389, .105, .060, .047),
        (.512 + .014 * rank, 0, -.11, .321, .071, .060, .023),
    ], .015)
    for side in (-1, 1):
        x = side * .41
        lathe(group, "Sliding anti-rotation bearing", "Steel", (x, .19, .014), FRONT,
              [(0, .108), (.24, .108), (.26, .091), (.26, .060), (0, .058)], 32, True)
        xx = side * .32
        loft(group, "Angled central recoil channel", "Trim", [
            (-.143, xx, -.006, .084, .125, .035, .044), (.01, xx, .008, .124, .143, .044, .044),
            (.33, xx, .014, .118, .132, .039, .037), (.47 + rank * .013, xx, .007, .071, .088, .034, .032),
        ], .013)
        rod(group, "Polished guide rail", "Steel", (side * .276, .126, -.12),
            (side * .279, .567 + rank * .018, -.11), .028, 18)
        if rank >= 3:
            bracket(group, "Shock isolation shoe", (side * .270, .385, -.187), UP,
                    .151, .234, "Armor", .043)


def barrel(group, side, rank):
    x = .41 * side
    tip = 1.617
    z = .014
    turn = (.0, .016, .033, .058, .082, .104)[rank]
    lathe(group, "Counterbored barrel with internal throat", "Steel", (x, .378, z), FRONT,
          [(0, .072), (.112 + turn, .073), (.159 + turn, .061), (.24 + turn, .055),
           (.36 + turn, .048), (.916, .039), (.961, .040), (1.239, .041),
           (1.239, .026), (1.15, .026), (1.12, .019), (0, .019)], 40, True)
    for y, radius, length in ((.554, .076 + .004 * rank, .10 + turn),
                              (.831 + turn, .064, .071), (1.144, .048, .053)):
        lathe(group, "Replaceable retaining collar", "Trim", (x, y, z), FRONT,
              [(0, radius * .85), (.012, radius), (length - .011, radius),
               (length, radius * .85), (length, radius * .72), (0, radius * .72)], 32, True)
    if rank >= 2:
        lathe(group, "Identification stripe on bore sleeve", "Caution enamel", (x, 1.059, z), FRONT,
              [(0, .046), (.023 + rank * .003, .046), (.024 + rank * .003, .043), (0, .043)], 28, True)
    # The brake is open. Six radial gaps separate the bridges from the front collar.
    length = .078 + .018 * rank
    dia = .055 + .004 * rank
    lathe(group, "Muzzle ferrule with actual bore", "Trim", (x, tip - .045, z), FRONT,
          [(0, dia), (.033, dia), (.045, dia * .88), (.045, .032),
           (.027, .026), (0, .026)], 36, True)
    lathe(group, "Muzzle brake rear hoop", "Trim", (x, tip - length - .040, z), FRONT,
          [(0, dia * .90), (.018, dia), (.031, dia), (.031, .042), (0, .042)], 36, True)
    for index in range(6):
        a = tau * index / 6
        dx, dz = cos(a) * (dia - .008), sin(a) * (dia - .008)
        rod(group, "Open brake channel bridge", "Steel", (x + dx, tip - length - .02, z + dz),
            (x + dx, tip - .034, z + dz), .011, 10)


def sight(group, rank):
    z = .491 + .016 * min(4, rank)
    y = -.268
    w = (.169, .182, .208, .226, .239, .248)[rank]
    lathe(group, "Elastomer optical pedestal", "Graphite", (0, y, 0), UP,
          [(.431, .115), (z - .011, .121), (z + .034, .108)], 28)
    loft(group, "Machine-vision gimbal shield", "Armor", [
        (y - .182, -.021, z + .099, w * .78, .074, .041, .023),
        (y - .103, -.012, z + .118, w, .102, .058, .035),
        (y + .100, .0, z + .118, w * .95, .100, .042, .035),
        (y + .167, .009, z + .114, w * .83, .085, .039, .022),
    ], .014)
    bracket(group, "Optical mask", (.009, y + .169, z + .114), FRONT, w * 1.54, .147, "Graphite", .015)
    sensor(group, (-.030, y + .176, z + .12), FRONT, .077, "Primary objective")
    sensor(group, (.089, y + .173, z + .147), FRONT, .035, "Reticle camera", "Graphite")
    sensor(group, (.086, y + .174, z + .086), FRONT, .027, "Near-scene channel", "Graphite")
    if rank >= 2:
        rack(group, (0, y - .18, z + .12), BACK, .22, .08, 5)
    if rank >= 4:
        bracket(group, "Optics impact brow", (0, y + .079, z + .222), UP, .40, .181, "Trim", .028)
    if rank == 5:
        # Flat fire-control panel on a hinge, behind the objective cone.
        q = y - .298
        bracket(group, "Rangefinding panel hinge bed", (0, q, z + .220), UP, .39, .186, "Graphite", .085)
        plate(group, "Armored planar fire-control array", "Armor", (0, q + .016, z + .367),
              octagon(.308, .146, .046, .041), .072, (0, .958, .288), .017)
        plate(group, "Inset array face", "Graphite", (0, q + .054, z + .375),
              octagon(.274, .113, .030, .026), .020, (0, .958, .288), .009)
        for xi in range(10):
            for zi in range(3):
                zz = (zi - 1) * .059
                plate(group, "Dull ochre ceramic antenna tile", "Caution enamel",
                      ((xi - 4.5) * .047, q + .073 - .3 * zz, z + .38 + zz),
                      octagon(.018, .023, .004, .004), .006, (0, .958, .288), .002)


def feed(group, rank):
    span = .308 + .024 * rank
    loft(group, "Bolt-on armoured ammunition saddle", "Armor", [
        (-.795 - .024 * rank, 0, -.055, span * .79, .062, .082, .023),
        (-.689 - .022 * rank, 0, -.028, span, .096, .088, .038),
        (-.451, 0, -.039, span, .088, .091, .032),
        (-.319, 0, -.057, span * .75, .066, .059, .019)
    ], .013)
    if rank:
        for i in range(rank):
            y = -.402 - i * .074
            bracket(group, "Isolated feed saddle brace", (0, y, .056), UP, span * 1.46, .036, "Trim", .026)
    if rank >= 3:
        rack(group, (0, -.798 - .024 * rank, -.027), BACK, .332, .080, 6)


def fixed_parts():
    group = "thresher_cartridge"
    # Containers stay compatible with the visible game ammo layers and the reload cradle.
    for side in (-1, 1):
        x = side * .211
        loft(group, "Magazine armoured guide wall", "Armor", [
            (-.240, x, .01, .043, .12, .010, .025), (-.16, x, .01, .053, .142, .014, .027),
            (.18, x, .01, .053, .142, .014, .030), (.251, x, 0, .041, .106, .010, .022),
        ], .011)
    bracket(group, "Recessed ammunition bed", (0, .004, -.117), UP, .462, .501, "Graphite", .033)
    bracket(group, "Rear removable tally door", (0, -.238, -.009), BACK, .426, .230, "Armor", .039)
    mark(group, (0, -.259, .033), BACK, 3, .058)
    bracket("thresher_payload", "Keyed special ammo cassette lid", (0, -.265, .053), BACK,
            .419, .118, "Caution enamel", .024)
    bracket("thresher_dock", "Flush service docking plate", (0, 0, 0), UP,
            .227, .272, "Graphite", .029)
    bracket("thresher_dock", "Docking contact fork", (0, .014, .015), UP,
            .128, .17, "Trim", .014)
    for side, part in ((-1, "thresher_drum_left"), (1, "thresher_drum_right")):
        x = side * .617
        loft(part, "Enclosed supplementary belt guide", "Chassis", [
            (-.794, x, .015, .068, .081, .016, .022),
            (-.682, x, .039, .134, .143, .049, .040),
            (-.398, x, .029, .104, .115, .039, .038),
            (-.294, x, .010, .071, .085, .016, .019)
        ], .013)
        rack(part, (side * .728, -.581, .052), (side, 0, 0), .180, .084, 5)
    for name, material, width, high in [
        ("turret_damage_light", "Exposed alloy", .094, .037),
        ("turret_damage_heavy", "Graphite", .168, .072),
    ]:
        for px in (-.38, .38):
            plate(name, "Spalled weld", material, (px, -.259, .459),
                  [(-width, 0), (-.044, -high), (.062, -high * .64), (width, high * .46), (-.039, high)],
                  .012, UP, .003)
    g = "thresher_wreck"
    loft(g, "Collapsed turret casting", "Chassis", [
        (-.702, .08, .416, .49, .16, .12, .05), (-.381, .086, .52, .66, .286, .17, .093),
        (.024, .106, .50, .60, .255, .16, .078), (.565, .026, .401, .43, .183, .13, .047)
    ], .028)
    for side in (-1, 1):
        rod(g, "Sheared gun stub", "Steel", (side * .41, .131, .60),
            (side * .41, .634 + .058 * side, .39), .056, 20)
        hose(g, "Broken hydraulic feed", "Graphite", [(side * .546, -.33, .65),
              (side * .696, -.172, .38), (side * .631, -.061, .275)], .032)


def create():
    names = tuple(name_at(part, rank) for part in CHANGING for rank in RANKS) + FIXED
    root = mesh.bpy.context.scene.collection
    high = mesh.collection("01 Editable high-poly", root)
    low = mesh.collection("02 Gameplay cages", root)
    mesh.PARTS = {name: {"high": [], "game": []} for name in names}
    mesh.COLLECTIONS = {(name, quality): mesh.collection(name, parent)
                        for name in names for quality, parent in (("high", high), ("game", low))}
    finishes()
    for rank in RANKS:
        base(name_at("turret_base", rank), rank)
        turret_hull(name_at("turret_head", rank), rank)
        cradle(name_at("thresher_mount", rank), rank)
        barrel(name_at("thresher_left", rank), -1, rank)
        barrel(name_at("thresher_right", rank), 1, rank)
        sight(name_at("thresher_sight", rank), rank)
        feed(name_at("thresher_feed", rank), rank)
    fixed_parts()
    return high, low, names
