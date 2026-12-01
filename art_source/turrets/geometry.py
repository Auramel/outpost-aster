"""Original turret geometry authored in Blender space, +Y forward and +Z up.

Each named group is built at the origin of its existing Godot mount. Rotating
and recoiling groups are exported independently, sharing one bake per turret.
"""

from math import cos, pi, sin
from pathlib import Path
import sys

from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "stinger"))
import build as mesh

UP = (0, 0, 1)
FRONT = (0, 1, 0)
BACK = (0, -1, 0)

plate = mesh.plate
loft = mesh.longitudinal
lathe = mesh.turned
rod = mesh.axial
hose = mesh.conduit
bolt = mesh.screw
vent = mesh.grille
octagon = mesh.octagon

mesh.FINISHES.update({
    "Steel": ("#4e5961", "#98a2a3", .44, .68, 0),
    "Trim": ("#626d74", "#9aa4a6", .52, .26, 0),
    "Field enamel": ("#596772", "#8a989d", .59, .09, 0),
    "Naval armor": ("#46575e", "#8d9fa1", .48, .10, 0),
    "Pale zinc": ("#81898d", "#adb3b4", .63, .22, 0),
    "Red ceramic": ("#744439", "#9e7165", .65, .05, 0),
    "Carbon scale": ("#30312f", "#68635a", .79, .04, 0),
    "SignalLamp": ("#b94933", "#df927d", .32, .11, .75),
    "TurretScanLamp": ("#57aab6", "#a5e5e9", .23, .10, .66),
})


def shell(group, label, material, outline, near, far, bevel=.015):
    """Sweep a side silhouette between two armor faces."""
    return mesh.ruled(group, label, material,
                     [[(x, y, z) for y, z in outline] for x in (near, far)], bevel)


def bracket(group, name, origin, out, width, height, finish="Trim", thickness=.029):
    x, z = width / 2, height / 2
    return plate(group, name, finish, origin,
                 [(-x, -z * .65), (-x * .66, -z), (x * .82, -z),
                  (x, -z * .35), (x, z * .68), (x * .61, z), (-x * .73, z)],
                 thickness, out, min(width, height) * .075)


def sensor(group, center, axis, radius, label, emission="TurretScanLamp"):
    point = Vector(center)
    normal = Vector(axis).normalized()
    lathe(group, label + " retainer", "Steel", point, normal,
          [(-.042, radius * .9), (-.027, radius), (.025, radius), (.052, radius * .83),
           (.051, radius * .66), (-.015, radius * .65)], 40, True)
    lathe(group, label + " lens", "Glass", point + normal * .005, normal,
          [(0, radius * .66), (.011, radius * .63), (.021, radius * .46)], 32)
    lathe(group, label + " emitter", emission, point + normal * .026, normal,
          [(0, radius * .36), (.003, radius * .32)], 24)


def diagonal_mount(group, units, radius, foot_at, height, finish):
    """A ribbed race with individually fixed deck shoes and cast covers."""
    for name, material, profile in (
        ("Sealed foundation skirt", "Chassis", [(.018, radius * 1.01), (.08, radius * 1.015),
                                                  (.15, radius * .91), (height * .59, radius * .76)]),
        ("Lower stainless flange", "Steel", [(.04, radius * 1.004), (.064, radius * 1.025),
                                                (.085, radius * 1.02), (.098, radius)]),
        ("Azimuth drive cover", finish, [(height * .47, radius * .76), (height * .65, radius * .83),
                                           (height * .79, radius * .83), (height * .86, radius * .75)]),
        ("Recessed race seal", "Gasket", [(height * .76, radius * .73), (height * .89, radius * .758),
                                          (height * .93, radius * .741)]),
        ("Azimuth bearing track", "Steel", [(height * .89, radius * .75), (height * .95, radius * .777),
                                             (height, radius * .74)]),
    ):
        lathe(group, name, material, (0, 0, 0), UP, profile, 64 if radius < 1.3 else 96)
    for i in range(units):
        angle = (i + .5) * 2 * pi / units
        axis = Vector((cos(angle), sin(angle), 0))
        mount = axis * foot_at + Vector((0, 0, .068))
        bracket(group, "Captive deck shoe", mount, axis, radius * .33, .125, finish, radius * .19)
        axis_point = axis * foot_at + Vector((0, 0, .135))
        bolt(group, axis_point, UP, radius * .034, True)
        if i % 2 == 0:
            at = axis * radius * .825 + Vector((0, 0, height * .71))
            bracket(group, "Protected service index", at, axis, radius * .16, .055, "Graphite", .027)
            bracket(group, "Amber deck index", at + axis * .019, axis, radius * .094, .014,
                    "Amber diode", .007)
    for i in range(units * 2):
        angle = i * 2 * pi / (units * 2)
        radial = Vector((cos(angle), sin(angle), 0))
        bolt(group, radial * radius * .689 + Vector((0, 0, height * .945)), UP, radius * .018)


def jack(group, a, b, radius):
    origin, point = Vector(a), Vector(b)
    middle = origin.lerp(point, .57)
    rod(group, "Forged actuator barrel", "Chassis", origin, middle, radius, 24)
    rod(group, "Hard chrome piston", "Steel", origin.lerp(point, .48), point, radius * .53, 24)
    axis = Vector((1, 0, 0))
    for pin in (origin, point):
        rod(group, "Adjustable clevis", "Trim", pin - axis * radius * 1.09,
            pin + axis * radius * 1.09, radius * .77, 20)


def bearing(group, center, side, radius, rings="Trim"):
    axis = Vector((side, 0, 0))
    p = Vector(center)
    for name, finish, profile in [
        ("Cast trunnion shoulder", rings, [(-.038, radius * .84), (-.018, radius),
                                           (.056, radius), (.074, radius * .87)]),
        ("Labyrinth trunnion seal", "Gasket", [(.068, radius * .72), (.089, radius * .75)]),
        ("Captive inspection cap", "Steel", [(.082, radius * .54), (.101, radius * .58),
                                              (.12, radius * .51)]),
    ]:
        lathe(group, name, finish, p, axis, profile, 48)
    for i in range(8):
        angle = i * pi / 4
        bolt(group, p + Vector((side * .076, cos(angle) * radius * .78, sin(angle) * radius * .78)),
             axis, radius * .105, radius >= .18)


def tag(group, x, y, z, side, mark, size=.21):
    f = "Pale zinc"
    out = (side, 0, 0)
    bracket(group, "Stamped identification plate", (x, y, z), out, size * 1.24, size * .5, "Graphite")
    for j in range(mark):
        pos = Vector((x + side * .019, y + (j - (mark - 1) / 2) * size * .156, z))
        outline = [(-size * .032, -size * .091), (size * .006, -size * .091),
                   (size * .031, size * .081), (-size * .006, size * .081)]
        plate(group, "Equipment class stamp", f, pos, outline, .004, out, .001)


def cartridge(group, width, depth, height, shade="Field enamel"):
    w, y, h = width / 2, depth / 2, height / 2
    loft(group, "Sealed magazine casting", shade, [
        (-y, 0, -.014, w * .85, h * .84, w * .20, h * .25),
        (-y * .77, 0, 0, w, h, w * .24, h * .24),
        (y * .78, 0, 0, w, h, w * .24, h * .24),
        (y, 0, -.018, w * .87, h * .77, w * .21, h * .22),
    ], .008)
    for side in (-1, 1):
        p = Vector((side * (w - .001), -.02, .014))
        bracket(group, "Magazine guide shoe", p, (side, 0, 0), depth * .80, height * .31, "Trim")
        for at in (-y * .63, y * .64):
            bolt(group, (side * w * .67, at, h * .95), UP, .012)
    for at in (-y * .55, y * .61):
        plate(group, "Stamped reinforcement bridge", "Chassis", (0, at, h * .94),
              octagon(w * .86, depth * .058, .026, .007), .019, UP, .004)
    bracket(group, "Magazine tally inset", (0, -y - .008, h * .20), BACK, w * 1.34, h * .56, "Graphite")
    for side in (-1, 1):
        bolt(group, (side * w * .69, -y - .019, h * .17), BACK, .012)
    hose(group, "Insulated service handle", "Gasket", [
        (-w * .48, -y, h * .36), (-w * .39, -y - .045, h * .51),
        (w * .36, -y - .045, h * .51), (w * .48, -y, h * .36)
    ], .016, 4)
    for i in range(4):
        bracket(group, "Magazine state flag", (w * .34, y * .9, -.06 + i * .028),
                FRONT, .045, .012, "Amber diode", .005)


def thresher():
    diagonal_mount("turret_base", 8, .70, .714, .43, "Armor")
    head = "turret_head"
    loft(head, "Tapered central receiver", "Chassis", [
        (-.53, 0, -.055, .39, .275, .097, .058),
        (-.29, 0, .015, .52, .358, .146, .105),
        (.22, 0, .029, .48, .31, .092, .081),
        (.48, 0, .01, .30, .208, .078, .066)
    ], .019)
    for side in (-1, 1):
        x = side * .53
        loft(head, "Recessed load-bearing cheek", "Armor", [
            (-.44, x, .075, .105, .229, .03, .052),
            (-.24, side * .54, .089, .153, .288, .048, .11),
            (.21, side * .53, .077, .139, .271, .032, .075),
            (.42, side * .48, .086, .11, .21, .033, .071),
        ], .018)
        bearing(head, (side * .645, .11, .04), side, .176)
        vent(head, (side * .648, -.205, .225), (side, 0, 0), .20, .09, 5)
        tag(head, side * .650, -.25, .085, side, 1, .17)
        hose(head, "Protected data umbilical", "Gasket", [
            (side * .61, -.34, -.12), (side * .63, -.39, -.22),
            (side * .53, -.27, -.29), (side * .4, -.15, -.31),
        ], .022, 5)
        jack(head, (side * .40, -.23, -.34), (side * .53, .11, -.16), .045)
        for y in (-.32, .31):
            bolt(head, (side * .65, y, .21), (side, 0, 0), .016, True)
    loft(head, "Folded top inspection lid", "Trim", [
        (-.39, 0, .36, .34, .074, .059, .019), (-.11, 0, .402, .43, .079, .064, .028),
        (.31, 0, .33, .30, .074, .057, .025)
    ], .012)
    for x in (-.20, .20):
        bracket(head, "Dovetail diagonal lock", (x, -.225, .472), UP, .13, .075, "Graphite", .024)
        bolt(head, (x, -.225, .494), UP, .019, True)
    loft(head, "Central optical prism armor", "Chassis", [
        (.36, 0, .172, .185, .129, .05, .037), (.561, 0, .194, .169, .111, .049, .030),
    ], .012)
    sensor(head, (.055, .55, .215), FRONT, .075, "Search glass")
    sensor(head, (-.086, .555, .161), FRONT, .026, "Status glass", "SignalLamp")
    vent(head, (0, -.546, .12), BACK, .39, .19, 7, "Trim")

    carriage = "thresher_mount"
    loft(carriage, "Twin oscillator crosshead", "Chassis", [
        (-.14, 0, .004, .356, .098, .051, .027), (.075, 0, .026, .526, .152, .084, .055),
        (.35, 0, .024, .457, .145, .09, .044), (.65, 0, .014, .44, .101, .088, .035)
    ], .014)
    for side in (-1, 1):
        x = side * .410
        lathe(carriage, "Independent recuperator seat", "Trim", (x, .48, .014), FRONT,
              [(0, .151), (.061, .147), (.24, .132), (.293, .122)], 40)
        hose(carriage, "Grease line with strain loop", "Gasket", [
            (side * .27, .215, -.071), (side * .36, .31, -.126),
            (side * .49, .43, -.101), (side * .53, .61, -.031),
        ], .015, 4)
        g = "thresher_left" if side < 0 else "thresher_right"
        z = .014
        lathe(g, "Fluted recovery sleeve", "Chassis", (x, .705, z), FRONT,
              [(0, .134), (.073, .147), (.117, .147), (.155, .114), (.184, .11)], 48)
        lathe(g, "Bored main jacket", "Graphite", (x, .861, z), FRONT,
              [(0, .107), (.063, .095), (.59, .095), (.64, .102), (.72, .102),
               (.756, .092), (.756, .052), (.683, .047), (0, .056)], 48, True)
        for i in range(6):
            a = i * pi / 3
            xx, zz = x + cos(a) * .106, z + sin(a) * .106
            rod(g, "Tensioned jacket stave", "Steel", (xx, .893, zz), (xx, 1.49, zz), .012, 12)
        for y in (1.055, 1.386):
            lathe(g, "Jacket retaining band", "Trim", (x, y, z), FRONT,
                  [(0, .108), (.009, .126), (.054, .126), (.065, .110)], 40)
        lathe(g, "Replaceable recessed muzzle crown", "Steel", (x, 1.545, z), FRONT,
              [(0, .094), (.018, .107), (.058, .107), (.072, .098), (.072, .053),
               (.057, .044), (-.008, .044)], 48, True)
        for i in range(5):
            angle = i * 2 * pi / 5 + pi / 2
            bx, bz = x + cos(angle) * .099, z + sin(angle) * .099
            lathe(g, "Auxiliary cluster bore", "Steel", (bx, 1.487, bz), FRONT,
                  [(0, .020), (.014, .025), (.107, .026), (.126, .022),
                   (.126, .013), (.066, .012), (0, .013)], 20, True)
    cartridge("thresher_cartridge", .406, .398, .322)
    for side, label in ((-1, "thresher_drum_left"), (1, "thresher_drum_right")):
        x = side * .69
        loft(label, "Armored belt pannier", "Field enamel", [
            (-.48, x, -.09, .133, .127, .045, .042), (-.34, side * .72, -.064, .217, .191, .061, .073),
            (.11, side * .72, -.049, .197, .181, .05, .06), (.28, x, -.073, .14, .13, .043, .048)
        ], .015)
        vent(label, (side * .918, -.21, -.12), (side, 0, 0), .25, .09, 5, "Trim")
        tag(label, side * .913, .073, -.024, side, 1, .12)
        for at in (-.32, .15):
            bolt(label, (x, at, .116), UP, .018, True)
    drive = "thresher_drive"
    for side in (-1, 1):
        origin = (side * .34, -.15, .027)
        loft(drive, "Two-stage feed actuator", "Field enamel", [
            (-.15, origin[0], .026, .129, .052, .028, .016), (-.045, origin[0], .045, .171, .085, .047, .027),
            (.176, origin[0], .036, .153, .076, .040, .024), (.236, origin[0], .024, .108, .058, .023, .017)
        ], .008)
        vent(drive, (side * .501, .016, .065), (side, 0, 0), .22, .056, 5, "Steel")
        rod(drive, "Feed coupling", "Steel", (side * .26, -.21, .035), (side * .26, -.145, .034), .039, 20)
    g = "thresher_sleeve"
    lathe(g, "Split thermal collector", "Graphite", (0, -.129, 0), FRONT,
          [(0, .119), (.035, .126), (.222, .126), (.25, .115), (.25, .099), (0, .10)], 48, True)
    for i in range(5):
        lathe(g, "Thermal collar fin", "Steel", (0, -.102 + i * .046, 0), FRONT,
              [(0, .12), (.008, .132), (.022, .132), (.029, .121), (.029, .113), (0, .113)], 32, True)
    g = "thresher_optics"
    optics(g, (.012, .04, .058), .17, .24, .077, "Armor")
    g = "thresher_brace"
    for side in (-1, 1):
        jack(g, (side * .43, -.05, .155), (side * .715, .088, -.112), .063)
        bracket(g, "Stabilizer weld shoe", (side * .688, .058, -.14), UP, .177, .113, "Trim", .055)
    dock = "thresher_dock"
    plate(dock, "Floating cartridge landing saddle", "Chassis", (0, 0, -.008),
          [(-.226, -.176), (-.165, -.224), (.169, -.224), (.229, -.166), (.229, .17),
           (.167, .223), (-.226, .223)], .068, UP, .01)
    for x in (-.15, .15):
        bracket(dock, "Electrical docking guide", (x, .007, .034), UP, .085, .343, "Trim", .024)
        bracket(dock, "Conductive strip", (x, .007, .052), UP, .026, .226, "Cyan diode", .008)
    jack(dock, (0, -.137, -.245), (0, .053, -.043), .058)

    # Deformed plates follow the existing damage-overlay and wreck pivots.
    for index, name in enumerate(("turret_damage_light", "turret_damage_heavy")):
        for side in (-1, 1):
            xm = side * (.64 + index * .014)
            coords = [(-.27, .161), (-.147, .238), (-.035, .209), (.048, .273),
                      (.143, .228), (.114, .125), (-.031, .12), (-.131, .068)]
            shell(name, "Dented fractured edge", "Carbon scale", coords, xm, xm + side * .012, .005)
            if index:
                hose(name, "Severed harness", "Red ceramic",
                     [(xm, -.225, .109), (side * .69, -.08, .061),
                      (side * .682, .022, .112), (side * .66, .16, .044)], .017, 4)
    g = "thresher_wreck"
    loft(g, "Folded receiver wreck", "Carbon scale", [
        (-.52, -.075, .28, .34, .16, .12, .063), (-.21, -.105, .34, .46, .22, .15, .081),
        (.18, -.07, .27, .46, .155, .11, .056), (.60, .12, .20, .24, .102, .065, .04)
    ], .019)
    ripped(g, .45, .29, 1.0)


def optics(g, center, width, depth, height, finish):
    x, y, z = center
    loft(g, "Sealed electro-optical housing", finish, [
        (y - depth, x, z, width * .73, height * .73, width * .19, height * .29),
        (y - depth * .72, x, z, width, height, width * .21, height * .22),
        (y + depth * .57, x, z + height * .06, width * .94, height * .89, width * .18, height * .24),
        (y + depth * .91, x, z, width * .80, height * .74, width * .19, height * .24)
    ], .011)
    sensor(g, (x + width * .31, y + depth * .9, z), FRONT, height * .68, "Active optical", "Cyan diode")
    sensor(g, (x - width * .36, y + depth * .91, z - height * .18), FRONT, height * .43, "Passive optical")
    for side in (-1, 1):
        bolt(g, (x + side * width * .78, y - depth * .22, z + height * .95), UP, .015, True)
    vent(g, (x, y - depth, z), BACK, width * 1.25, height * .85, 4, "Trim")


def ripped(group, half_width, height, length):
    for side in (-1, 1):
        x = side * half_width * .89
        outline = [(-length * .24, height + .012), (-length * .13, height + .127),
                   (-length * .044, height + .080), (length * .082, height + .18),
                   (length * .21, height + .11), (length * .26, height - .092),
                   (length * .02, height - .12), (-length * .245, height - .08)]
        shell(group, "Torn armor with surviving flange", "Graphite", outline, x, x + side * .038)
        hose(group, "Dropped coolant line", "Gasket", [
            (x, -.48 * length, height), (side * half_width * 1.17, -.22 * length, height * .67),
            (side * half_width * .95, .18 * length, height * .37),
            (side * half_width * .71, .35 * length, height * .57)
        ], .031, 5)


def dragonfly():
    diagonal_mount("dragonfly_base", 8, .89, .93, .61, "Naval armor")
    g = "dragonfly_head"
    loft(g, "Raised narrow tracking chassis", "Chassis", [
        (-.65, 0, -.11, .33, .239, .10, .070), (-.36, 0, -.035, .47, .335, .141, .11),
        (.22, 0, .018, .419, .303, .098, .103), (.55, 0, .087, .245, .161, .068, .059)
    ], .019)
    for side in (-1, 1):
        outline = [(-.47, -.29), (-.446, -.087), (-.28, .214), (-.12, .301),
                   (.27, .20), (.47, .10), (.39, -.13), (.27, -.25), (-.17, -.416)]
        shell(g, "Raked elevation yoke", "Naval armor", outline, side * .31, side * .56)
        bearing(g, (side * .55, -.03, .04), side, .205)
        tag(g, side * .569, -.30, -.15, side, 3, .15)
        jack(g, (side * .37, -.39, -.32), (side * .548, -.19, -.105), .058)
        hose(g, "Elevation bus seal", "Gasket", [
            (side * .41, -.43, -.17), (side * .49, -.48, .011),
            (side * .523, -.36, .14), (side * .54, -.17, .155),
        ], .019, 5)
    optics(g, (.012, .54, .225), .187, .17, .091, "Armor")
    vent(g, (0, -.665, -.03), BACK, .487, .183, 7, "Trim")

    g = "dragonfly_guns"
    for side in (-1, 1):
        x = side * .72
        loft(g, "Three-channel gun pod", "Naval armor", [
            (-.43, x, .185, .19, .222, .049, .067), (-.22, side * .73, .223, .223, .273, .075, .091),
            (.30, x, .223, .224, .269, .069, .081), (.55, x, .227, .204, .237, .069, .066),
            (.74, x, .251, .142, .208, .05, .063)
        ], .015)
        bracket(g, "Ejection port armor brow", (side * .936, .025, .188),
                (side, 0, 0), .33, .15, "Chassis")
        vent(g, (side * .94, .30, .394), (side, 0, 0), .258, .123, 6, "Steel")
        tag(g, side * .948, -.246, .285, side, 3, .135)
        for row in range(3):
            z, end = .12 + .16 * row, 1.69 - .06 * row
            lathe(g, "Stepped receiver socket", "Trim", (x, .668, z), FRONT,
                  [(0, .080), (.036, .081), (.169, .075), (.194, .065)], 40)
            lathe(g, "Bored rapid-fire tube", "Graphite", (x, .838, z), FRONT,
                  [(0, .064), (.097, .058), (end - .958, .051), (end - .857, .057),
                   (end - .838, .050), (end - .838, .031), (end - 1.037, .029), (0, .03)], 40, True)
            lathe(g, "Gas check collar", "Steel", (x, 1.23 - .036 * row, z), FRONT,
                  [(0, .052), (.015, .068), (.067, .068), (.079, .053)], 32)
        bolt(g, (side * .864, .46, .451), UP, .018, True)
        bolt(g, (side * .862, -.20, .467), UP, .018, True)
    cartridge("dragonfly_cartridge", .436, .46, .336, "Naval armor")

    for side in (-1, 1):
        g = "dragonfly_servos"
        jack(g, (side * .854, -.478, -.015), (side * .848, .106, .269), .072)
        bearing(g, (side * .873, -.22, .143), side, .105)
        g = "dragonfly_clamps"
        for y in (.83, 1.121):
            shell(g, "Open three-barrel vibration bridge", "Trim",
                  [(y - .056, .085), (y + .052, .085), (y + .052, .467), (y - .026, .49)],
                  side * .791, side * .834, .007)
            for row in range(3):
                bracket(g, "Open clamp finger", (side * .773, y, .12 + row * .16),
                        (side, 0, 0), .074, .063, "Steel")
        g = "dragonfly_skid"
        jack(g, (side * .879, -.50, .17), (side * .66, -.226, .52), .063)
        bracket(g, "Anchored stabilizing shoe", (side * .864, -.416, .114), UP, .19, .29, "Naval armor", .053)
    optics("dragonfly_optics", (0, -.275, .537), .217, .214, .10, "Naval armor")
    g = "dragonfly_reserve"
    loft(g, "Split reserve ammunition trunk", "Naval armor", [
        (-.843, 0, -.071, .42, .103, .061, .041), (-.735, 0, -.051, .536, .143, .10, .052),
        (-.468, 0, -.07, .479, .125, .071, .046)
    ], .012)
    for x in (-.287, .287):
        bracket(g, "Quick release track", (x, -.758, .093), UP, .26, .129, "Trim", .025)
        bolt(g, (x, -.757, .114), UP, .019, True)
    g = "dragonfly_wreck"
    loft(g, "Collapsed tracking yoke", "Carbon scale", [
        (-.489, .10, .28, .49, .177, .07, .054), (-.206, .139, .33, .56, .28, .16, .089),
        (.36, .071, .26, .44, .156, .091, .051), (.70, .01, .16, .2, .084, .055, .029)
    ], .016)
    ripped(g, .51, .322, 1.16)


def bulba():
    diagonal_mount("bulba_base", 8, .89, .94, .55, "Field enamel")
    g = "bulba_head"
    loft(g, "Single cast launcher saddle", "Chassis", [
        (-.49, 0, -.13, .52, .211, .10, .075), (-.28, 0, -.075, .685, .296, .14, .09),
        (.11, 0, -.025, .68, .271, .116, .092), (.48, 0, .026, .417, .207, .093, .05)
    ], .023)
    for side in (-1, 1):
        x = side * .605
        outline = [(-.378, -.213), (-.302, .04), (-.129, .23), (.181, .259),
                   (.339, .166), (.411, .021), (.309, -.173), (.029, -.334)]
        shell(g, "Heavy elevation fulcrum", "Armor", outline, side * .477, side * .696, .021)
        bearing(g, (side * .684, .004, .052), side, .212, "Pale zinc")
        tag(g, side * .707, -.235, -.10, side, 4)
        jack(g, (x, -.421, -.287), (side * .685, -.267, .032), .076)
    optics(g, (0, .571, .191), .166, .139, .083, "Field enamel")
    vent(g, (0, -.512, .028), BACK, .411, .127, 6)

    g = "bulba_pods"
    for side in (-1, 1):
        x = side * .61
        loft(g, "Beveled rocket pallet carcass", "Field enamel", [
            (-.692, x, .134, .258, .35, .065, .077), (-.498, x, .126, .347, .417, .080, .103),
            (.263, x, .132, .341, .423, .096, .095), (.596, x, .135, .297, .399, .063, .07),
        ], .021)
        for offset in (-1, 1):
            xt = x + offset * .273
            shell(g, "Open mouth cheek frame", "Chassis",
                  [(.579, -.223), (.623, -.244), (.768, -.212), (.763, .479),
                   (.679, .527), (.579, .495)], xt - .026, xt + .026, .008)
        for z in (-.264, .531):
            loft(g, "Open mouth transverse frame", "Trim",
                 [(.55, x, z, .268, .027, .035, .010), (.747, x, z, .261, .026, .025, .010)], .007)
        for row in range(3):
            for col in (-1, 1):
                xx, zz = x + .12 * col, .37 - .24 * row
                lathe(g, "Deep honeycomb launch cell", "Graphite", (xx, .485, zz), FRONT,
                      [(0, .103), (.105, .11), (.252, .112), (.29, .103), (.305, .094),
                       (.305, .074), (.258, .070), (.024, .061), (0, .069)], 44, True)
                lathe(g, "Recessed captive seal", "Carbon scale", (xx, .583, zz),
                      FRONT, [(0, .065), (.009, .062)], 32)
                if (row + col) % 2:
                    lathe(g, "Zinc mouth collar", "Pale zinc", (xx, .744, zz), FRONT,
                          [(0, .109), (.018, .112), (.028, .107), (.028, .097), (0, .097)], 40, True)
        out = (side, 0, 0)
        vent(g, (side * .958, .111, .302), out, .372, .169, 7, "Pale zinc")
        tag(g, side * .958, -.193, -.110, side, 4, .18)
        for y in (-.38, .36):
            bracket(g, "Tie-down pallet saddle", (x, y, .533), UP, .245, .068, "Chassis", .027)
            bolt(g, (x, y, .56), UP, .024, True)
        for i in range(3):
            bracket(g, "Thermal status flag", (side * .952, -.16 + i * .06, -.160),
                    out, .023, .028, "Amber diode", .007)
        hose(g, "Sheathed ignition loom", "Gasket", [
            (side * .855, -.52, -.13), (side * .946, -.455, -.178),
            (side * .966, -.249, -.199), (side * .874, .182, -.218),
        ], .018, 6)

    cartridge("bulba_cartridge", .454, .485, .333)
    for side in (-1, 1):
        xx = side * .633
        g = "bulba_cycling"
        loft(g, "Quick-cycle block breech", "Red ceramic", [
            (-.831, xx, .12, .207, .191, .054, .05), (-.75, xx, .138, .255, .217, .065, .06),
            (-.587, xx, .129, .201, .181, .06, .053)
        ], .015)
        vent(g, (xx, -.849, .126), BACK, .284, .158, 6, "Pale zinc")
        g = "bulba_nose_armor"
        shell(g, "Outboard deflection guard",
              "Naval armor",
              [(.414, -.162), (.53, -.292), (.704, -.263), (.736, .477), (.613, .53), (.407, .402)],
              side * .916, side * .965, .016)
        g = "bulba_expansion"
        shell(g, "Double-layer blast harness", "Pale zinc",
              [(-.51, -.18), (-.37, -.278), (.326, -.315), (.49, -.244),
               (.398, -.101), (-.404, -.063)], side * .875, side * .991, .018)
        bolt(g, (side * .994, .23, -.201), (side, 0, 0), .025, True)
    optics("bulba_optics", (0, .074, .504), .16, .234, .111, "Field enamel")
    g = "bulba_reserve"
    loft(g, "Insulated ignition pack", "Naval armor", [
        (-.887, 0, -.198, .327, .116, .067, .037), (-.738, 0, -.187, .538, .151, .076, .051),
        (-.481, 0, -.166, .448, .127, .06, .043)
    ], .013)
    vent(g, (0, -.895, -.178), BACK, .462, .122, 7, "Steel")
    g = "bulba_salvo_cell"
    lathe(g, "Auxiliary firing sequencer cartridge", "Red ceramic", (0, -.211, -.054), FRONT,
          [(0, .094), (.064, .116), (.366, .113), (.433, .106),
           (.501, .082), (.501, .062), (.425, .061), (0, .068)], 40, True)
    for y in (-.114, .142):
        lathe(g, "Sequencer locking ring", "Trim", (0, y, -.054), FRONT,
              [(0, .113), (.017, .124), (.045, .12), (.049, .111)], 32)
    g = "bulba_wreck"
    loft(g, "Twisted launcher cradle", "Carbon scale", [
        (-.54, -.04, .27, .337, .21, .075, .068), (-.26, -.12, .32, .58, .26, .11, .09),
        (.21, -.09, .27, .523, .18, .16, .065), (.61, .095, .17, .19, .092, .04, .024)
    ], .018)
    ripped(g, .50, .287, 1.24)


def dreadnought():
    g = "dreadnought_ring"
    diagonal_mount(g, 14, 2.08, 2.08, .68, "Naval armor")
    for index in range(14):
        angle = index * pi / 7
        out = Vector((cos(angle), sin(angle), 0))
        plate(g, "Open skirt inspection cover", "Naval armor",
              out * 1.948 + Vector((0, 0, .22)), octagon(.249, .079, .032, .027), .073, out, .014)
        for x in (-.18, .18):
            along = Vector((-out.y, out.x, 0)) * x
            bolt(g, out * 1.989 + along + Vector((0, 0, .217)), out, .025, True)
    g = "dreadnought_housing"
    loft(g, "Tapered armored naval turret body", "Chassis", [
        (-1.84, 0, .683, 1.19, .74, .294, .198), (-1.49, 0, .718, 1.51, .888, .316, .206),
        (-.54, 0, .753, 1.702, .920, .298, .248), (.37, 0, .743, 1.72, .879, .284, .213),
        (1.13, 0, .62, 1.57, .788, .274, .134), (1.67, 0, .526, 1.32, .630, .228, .160),
    ], .046)
    for side in (-1, 1):
        a = side * 1.0
        # The upper wedge has a lower nose and a separate back lit by the deck.
        loft(g, "Sloped segmented armor flank", "Naval armor", [
            (-1.662, side * 1.32, .66, .122, .43, .035, .159),
            (-1.272, side * 1.494, .758, .195, .667, .085, .162),
            (.20, side * 1.575, .750, .266, .689, .10, .201),
            (.77, side * 1.453, .697, .223, .638, .069, .178),
            (1.425, side * 1.242, .599, .169, .526, .052, .141),
        ], .040)
        bearing(g, (side * 1.67, .337, .572), side, .326, "Naval armor")
        out = (side, 0, 0)
        vent(g, (side * 1.704, -.863, 1.01), out, .604, .299, 12, "Pale zinc")
        tag(g, side * 1.836, .374, .997, side, 5, .373)
        bracket(g, "Removable side armor cassette", (side * 1.724, -.559, .193),
                out, .803, .326, "Trim", .086)
        for y in (-1.05, -.68, .69):
            bolt(g, (side * 1.754, y, 1.273), out, .036, True)
        for y in (-1.177, .294):
            shell(g, "Flared tow lug", "Steel",
                  [(y - .18, 1.43), (y - .143, 1.515), (y + .152, 1.515),
                   (y + .187, 1.447), (y + .091, 1.356), (y - .118, 1.356)],
                  side * 1.338, side * 1.385, .014)
        hose(g, "Sealed route to range equipment", "Gasket", [
            (a * 1.118, -1.733, .532), (a * 1.341, -1.718, .69),
            (a * 1.417, -1.534, .949), (a * 1.45, -1.288, 1.11),
        ], .039, 5)
    loft(g, "Faceted upper sight deck", "Naval armor", [
        (-1.544, 0, 1.522, .876, .107, .184, .033), (-1.02, 0, 1.64, 1.14, .094, .171, .039),
        (.061, 0, 1.642, 1.13, .080, .197, .029), (.517, 0, 1.536, .97, .102, .164, .034),
    ], .019)
    optics(g, (.02, .44, 1.715), .36, .34, .153, "Naval armor")
    for x in (-.63, .63):
        bracket(g, "Roof hatch collar", (x, -.792, 1.744), UP, .515, .623, "Chassis", .078)
        bracket(g, "Roof hatch lid", (x, -.785, 1.802), UP, .422, .513, "Armor", .046)
        hose(g, "Hatch pull", "Steel", [(x - .1, -.942, 1.833), (x - .082, -.945, 1.876),
                                      (x + .072, -.945, 1.876), (x + .104, -.942, 1.833)], .025, 5)
    vent(g, (0, -1.843, .969), BACK, 1.45, .34, 10, "Steel")
    for side in (-1, 1):
        bracket(g, "Armored service ladder shoe", (side * .986, -1.856, .425),
                BACK, .262, .495, "Trim", .081)
        for offset in range(3):
            rod(g, "Service ladder rung", "Steel", (side * .986 - .126, -1.93, .26 + offset * .16),
                (side * .986 + .126, -1.93, .26 + offset * .16), .026, 16)

    g = "dreadnought_barrels"
    for side in (-1, 1):
        x = side * .73
        loft(g, "Independent armored recuperator skirt", "Naval armor", [
            (-.81, x, .025, .272, .281, .076, .087), (-.55, x, .033, .35, .357, .093, .099),
            (.84, x, .018, .333, .328, .072, .077),
            (1.485, x, .012, .253, .25, .063, .056)
        ], .030)
        lathe(g, "Precision-stepped cannon tube", "Graphite", (x, 1.08, 0), FRONT,
              [(0, .26), (.19, .256), (.38, .225), (1.11, .219), (1.46, .205),
               (2.12, .195), (2.82, .167), (3.17, .156), (3.54, .174), (3.62, .173),
               (3.62, .105), (3.537, .094), (3.19, .092), (0, .089)], 64, True)
        for y, radius in ((1.38, .254), (2.28, .225), (3.67, .187), (4.39, .186)):
            lathe(g, "Segmented inspection band", "Steel", (x, y, 0), FRONT,
                  [(0, radius), (.05, radius * 1.104), (.14, radius * 1.085),
                   (.18, radius * .97), (.18, radius * .9), (0, radius * .89)], 48, True)
        lathe(g, "Deeply recessed machined muzzle crown", "Steel", (x, 4.491, 0), FRONT,
              [(0, .176), (.058, .206), (.163, .206), (.209, .182), (.209, .104),
               (.173, .095), (.081, .092), (0, .094)], 64, True)
        for offset in (-1, 1):
            o = offset * .246
            jack(g, (x + o, -.45, -.095), (x + o, 1.24, -.092), .061)
        for yy in (-.43, .28, 1.04):
            bolt(g, (x, yy, .304), UP, .031, True)
    g = "dreadnought_salvos"
    for side in (-1, 1):
        x = side * .943
        loft(g, "Armored external handling cask", "Field enamel", [
            (-.553, x, .15, .31, .213, .071, .054), (-.432, x, .16, .37, .255, .081, .079),
            (.169, x, .158, .37, .245, .075, .068), (.467, x, .137, .297, .194, .064, .061)
        ], .022)
        vent(g, (x, -.564, .149), BACK, .47, .212, 7, "Trim")
        bracket(g, "Cask capture guide", (x, -.301, .413), UP, .395, .222, "Steel", .037)
    g = "dreadnought_damage"
    for side in (-1, 1):
        x = side * .73
        for offset in (-.20, .09):
            lathe(g, "Segmented structural collar", "Naval armor", (x, offset, 0), FRONT,
                  [(0, .24), (.05, .277), (.105, .281), (.154, .261), (.154, .213), (0, .218)], 48, True)
        for z in (-.23, .23):
            bracket(g, "Collar inspection fastener", (x, -.078, z), (0, 0, 1 if z > 0 else -1),
                    .133, .312, "Pale zinc", .061)
    optics("dreadnought_range", (0, .014, .163), .458, .435, .181, "Naval armor")
    g = "dreadnought_radius"
    for side in (-1, 1):
        x = side * 1.69
        shell(g, "Outboard insulated deflector", "Naval armor",
              [(-.38, -.277), (-.297, -.342), (.218, -.274), (.312, .181),
               (.151, .261), (-.267, .238)], x - .112, x + .137, .026)
        bracket(g, "Replaceable deflector face", (x + side * .156, -.03, .061),
                (side, 0, 0), .39, .31, "Trim", .043)
        tag(g, x + side * .183, -.017, .137, side, 5, .177)


FAMILIES = {
    "thresher": (thresher, (
        "turret_base", "turret_head", "thresher_mount", "thresher_left", "thresher_right",
        "thresher_cartridge", "thresher_drum_left", "thresher_drum_right",
        "thresher_drive", "thresher_sleeve", "thresher_optics", "thresher_brace",
        "thresher_dock", "turret_damage_light", "turret_damage_heavy", "thresher_wreck",
    )),
    "dragonfly": (dragonfly, (
        "dragonfly_base", "dragonfly_head", "dragonfly_guns", "dragonfly_cartridge",
        "dragonfly_servos", "dragonfly_clamps", "dragonfly_optics",
        "dragonfly_reserve", "dragonfly_skid", "dragonfly_wreck",
    )),
    "bulba": (bulba, (
        "bulba_base", "bulba_head", "bulba_pods", "bulba_cartridge", "bulba_cycling",
        "bulba_nose_armor", "bulba_optics", "bulba_reserve", "bulba_expansion",
        "bulba_salvo_cell", "bulba_wreck",
    )),
    "dreadnought": (dreadnought, (
        "dreadnought_ring", "dreadnought_housing", "dreadnought_barrels",
        "dreadnought_salvos", "dreadnought_damage", "dreadnought_range", "dreadnought_radius",
    )),
}


def authored_meshes(family):
    """Allocate editable collections for separate hi-poly and gameplay parts."""
    builder, names = FAMILIES[family]
    collection = mesh.bpy.context.scene.collection
    high = mesh.collection("01 Original geometry / high-poly", collection)
    low = mesh.collection("02 Gameplay cages", collection)
    mesh.PARTS = {name: {"high": [], "game": []} for name in names}
    mesh.COLLECTIONS = {
        (name, quality): mesh.collection(name, parent)
        for name in names for quality, parent in (("high", high), ("game", low))
    }
    builder()
    return high, low
