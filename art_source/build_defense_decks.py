"""Bake the perimeter parapets and turret positions."""

from math import cos, pi, sin

from build_fortifications import facade
from build_models import Model, approach_bastion, gate_panels, rivet


def parapet(bay):
    mesh = Model("parapet_wings" if bay else "parapet_wall", .74)
    spans = [(-1.665, .67), (1.665, .67)] if bay else [(0, 3.96)]
    for x, width in spans:
        mesh.profile("BunkerArmor", [(-.025, -.28), (.57, -.23), (1.08, -.16),
                     (1.12, .18), (.91, .35), (.13, .43), (-.035, .29)],
                     width, .062, center=(x, 0, 0))
        mesh.block("BunkerRim", (x, 1.073, .026), (width - .06, .097, .344), .028, axis=1)
        mesh.block("Graphite", (x, .135, -.275), (width - .10, .083, .036), .014, axis=2)
        for end in (-1, 1):
            rivet(mesh, (x + end * (width / 2 - .13), .81, -.206), (0, 0, -1), .041)
    return mesh


def half_deck():
    mesh = Model("thresher_half_deck", .81)
    arcs = 14
    angles = [i * pi / arcs for i in range(arcs + 1)]
    outline = [(1.60, -.51), *[(1.60 * cos(a), .31 + 1.60 * sin(a)) for a in angles], (-1.60, -.51)]
    mesh.profile("BunkerArmor", outline, .25, .062, axis=1, center=(0, -.125, 0))
    for x in (-.86, .86):
        mesh.profile("BunkerConcrete", [(-.91, -.28), (-.58, .70), (-.32, 1.17),
                    (-.15, 1.32), (-.08, -.54)], .32, .047, center=(x, 0, 0))
    for i in range(arcs):
        angle = (i + .5) * pi / arcs
        x, z = 1.465 * cos(angle), .31 + 1.465 * sin(angle)
        peak = .22 + .15 * abs(cos(angle)) ** 1.65
        mesh.block("BunkerArmor", (x, peak * .5, z), (.346, peak, .185), .032, angle=angle + pi / 2, axis=1)
        mesh.block("BunkerRim", (x, peak, z), (.335, .060, .159), .014, angle=angle + pi / 2, axis=1)
        if i in (2, 6, 7, 11):
            mesh.block("Hazard", (x, peak + .034, z), (.11, .009, .116), .003, angle=angle + pi / 2, axis=1)
    return mesh


def stinger_armor():
    mesh = Model("stinger_breastwork", .82)
    for x in (-1.63, 1.63):
        mesh.profile("BunkerArmor", [(.01, -1.59), (.55, -1.60), (.52, 1.34),
                     (.33, 1.59), (.01, 1.59)], .23, .043, center=(x, 0, 0))
        mesh.block("BunkerRim", (x, .539, -.22), (.24, .065, 2.67), .025, axis=1)
        for z in (-1.22, -.40, .44, 1.29):
            rivet(mesh, (x + .118, .272, z), (1, 0, 0), .029)
    for z, height in ((-1.60, .54), (1.64, .21)):
        mesh.block("BunkerArmor", (0, height * .50, z), (3.12, height, .21), .041, axis=0)
        mesh.block("BunkerRim", (0, height, z), (3.06, .060, .17), .020, axis=1)
    return mesh


def rocket_deck():
    mesh = Model("bulba_triple_deck", .73)
    mesh.block("BunkerArmor", (0, -.22, 0), (6.65, .44, 3.36), .098, axis=1)
    for x in (-2.12, 0, 2.12):
        for dx in (-.81, .81):
            for side in (-1, 1):
                mesh.block("Hazard", (x + dx, .008, side * 1.07), (.034, .018, .51), .003, axis=1)
                rivet(mesh, (x + dx, .009, side * 1.42), (0, 1, 0), .040)
    for x in (-2.38, 2.38):
        mesh.profile("BunkerRim", [(-.73, -.95), (-.39, -1.47), (-.21, -1.49),
                     (-.22, 1.47), (-.39, 1.30), (-.74, .82)], .28, .041, center=(x, 0, 0))
    return mesh


def dragonfly_deck():
    mesh = Model("dragonfly_roof_deck", .83)
    sectors = 16
    angles = [i * 2 * pi / sectors for i in range(sectors)]
    outline = [(1.76 * cos(a), 1.72 * sin(a)) for a in angles]
    mesh.profile("BunkerArmor", outline, .28, .063, axis=1, center=(0, -.14, 0))
    for index in (0, 4, 8, 12):
        angle = angles[index]
        x, z = 1.34 * cos(angle), 1.25 * sin(angle)
        mesh.block("Graphite", (x, -.29, z), (.41, .32, .59), .055, angle=angle, axis=1)
    for index, start in enumerate(angles):
        angle = start + pi / sectors
        x, z = 1.55 * cos(angle), 1.52 * sin(angle)
        height = .23 + .072 * abs(cos(angle))
        yaw = angle + pi / 2
        mesh.block("BunkerArmor", (x, height * .5, z), (.588, height, .19), .03, angle=yaw, axis=1)
        mesh.block("BunkerRim", (x, height, z), (.571, .052, .154), .015, angle=yaw, axis=1)
        if index % 4 == 1:
            mesh.block("Hazard", (x, height + .028, z), (.18, .008, .09), .003, angle=yaw, axis=1)
    return mesh


def corner_stile():
    mesh = Model("fortress_corner_stile", .58)
    mesh.block("BunkerConcrete", (0, 5.35, 0), (.94, 10.72, 1.08), .082, axis=1)
    mesh.block("BunkerRim", (-.38, 5.29, .49), (.24, 10.56, .20), .043, axis=2)
    mesh.block("BunkerArmor", (0, 10.71, 0), (1.03, .16, 1.15), .061, axis=1)
    return mesh


if __name__ == "__main__":
    for model in (facade(), approach_bastion(), gate_panels("perimeter_gate_leaf", (1,)),
                  parapet(False), parapet(True), half_deck(), stinger_armor(), rocket_deck(),
                  dragonfly_deck(), corner_stile()):
        model.write()
