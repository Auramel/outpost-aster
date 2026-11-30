"""Bake the base deck, maintenance buildings and mounted lights."""

from math import cos, pi, sin

from build_fortifications import facade, hospital
from build_models import Model, rivet, wall


def deck():
    mesh = Model("courtyard_deck", .43)
    mesh.block("Graphite", (0, -.092, 0), (27.98, .18, 22.9), .014, axis=1)
    for i in range(8):
        x = (i - 3.5) * 3.496
        for j in range(10):
            z = (j - 4.5) * 2.286
            material = "BunkerArmor" if (i * 7 + j * 3) % 11 > 1 else "OliveMetal"
            mesh.block(material, (x, -.052, z), (3.473, .104, 2.264), .016, axis=1)
            if (i + j) % 3 == 0:
                for side in (-1, 1):
                    for end in (-1, 1):
                        rivet(mesh, (x + side * 1.55, -.003, z + end * .94), (0, 1, 0), .038)
    for side in (-1, 1):
        for j in range(13):
            z = (j - 6) * 1.63
            mesh.block("Graphite", (side * 13.20, -.003, z), (.38, .012, 1.35), .003, axis=1)
            for grate in range(6):
                mesh.block("BunkerRim", (side * 13.20, .005, z + (grate - 2.5) * .196),
                           (.31, .011, .071), .002, axis=1)
    return mesh


def spotlight():
    mesh = Model("wall_searchlight", 1.2)
    mesh.block("Graphite", (0, 0, .26), (1.07, .73, .69), .12, axis=2)
    mesh.block("BunkerArmor", (0, 0, .02), (1.18, .75, .47), .096, axis=2)
    mesh.block("BunkerRim", (0, 0, -.238), (1.14, .66, .11), .095, axis=2)
    mesh.block("Black", (0, -.003, -.287), (.96, .498, .05), .057, axis=2)
    mesh.block("BunkerArmor", (0, .321, -.238), (1.18, .155, .48), .042, angle=.17, axis=0)
    for side in (-1, 1):
        mesh.tube("BunkerRim", (side * .52, 0, .13), (side * .66, 0, .13), .187, .167, sides=16)
        rivet(mesh, (side * .66, 0, .13), (side, 0, 0), .066)
        for fin in range(4):
            mesh.block("Graphite", (side * .522, (fin - 1.5) * .102, .32), (.15, .048, .38), .015, axis=1)
    for x in (-.305, -.102, .102, .305):
        mesh.block("BunkerArmor", (x, -.006, -.327), (.020, .49, .073), .006, axis=2)
    return mesh


def wall_mount():
    mesh = Model("fixture_wall_mount", 1.55)
    mesh.block("BunkerArmor", (0, 0, -.055), (.66, .73, .25), .069, axis=2)
    mesh.block("Graphite", (0, 0, .234), (.46, .43, .49), .063, axis=2)
    for side in (-1, 1):
        mesh.profile("BunkerArmor", [(-.32, -.07), (-.15, .48), (.16, .48), (.32, .02)],
                     .16, .025, center=(.315 * side, 0, 0))
        for y in (-.22, .22):
            rivet(mesh, (side * .235, y, .084), (0, 0, 1), .048)
    return mesh


def garage():
    mesh = Model("engineer_garage", .61)
    mesh.block("BunkerArmor", (0, 2.18, 0), (4.50, .34, 3.56), .10, axis=1)
    mesh.block("BunkerConcrete", (0, 1.07, -1.64), (4.30, 2.14, .28), .07, axis=2)
    for side in (-1, 1):
        x = side * 2.04
        mesh.profile("BunkerArmor", [(0, -1.75), (2.04, -1.75), (2.14, 1.73), (.21, 1.75)],
                     .35, .046, center=(x, 0, 0))
        mesh.block("BunkerRim", (x, 1.05, 1.77), (.46, 2.13, .17), .055, axis=2)
        mesh.block("IceLamp", (x - side * .15, 1.73, 1.865), (.089, .44, .048), .012, axis=2)
        mesh.block("OliveMetal", (x - side * .28, .45, -.90), (.28, .80, 1.31), .055, axis=0)
        for y in (.28, .76, 1.23, 1.84):
            rivet(mesh, (x + side * .12, y, 1.861), (0, 0, 1), .034)
    for x in (-1.56, -.82, 0, .82, 1.56):
        mesh.block("Graphite", (x, 2.19, 1.805), (.34, .16, .12), .021, axis=2)
        mesh.block("Hazard", (x, 2.19, 1.876), (.22, .065, .02), .007, axis=2)
    for x in (-1, 1):
        mesh.block("IceLamp", (x, 2.008, 0), (.16, .055, 2.70), .016, axis=1)
    return mesh


def airstrip():
    mesh = Model("roof_drone_deck", .64)
    mesh.block("BunkerArmor", (0, -.256, .455), (5.92, .46, 4.32), .11, axis=1)
    for side in (-1, 1):
        mesh.block("BunkerRim", (side * 2.93, -.12, .455), (.14, .265, 4.12), .026, axis=0)
        mesh.profile("BunkerArmor", [(-1.10, -1.53), (-.24, -1.59), (-.24, 2.55), (-.53, 1.78)],
                     .31, .047, center=(side * 2.32, 0, 0))
    for row in range(4):
        for lane in range(6):
            x, z = (lane - 2.5) * .9, (row - 1) * .91
            mesh.block("Graphite", (x, -.020, z), (.77, .060, .78), .048, axis=1)
            for side in (-1, 1):
                mesh.block("Hazard", (x + side * .288, .017, z + .17), (.044, .02, .32), .009, axis=1)
    for x in (-2.83, 2.83):
        for z in (-1.50, -.48, .48, 1.50, 2.37):
            mesh.block("IceLamp", (x, .029, z), (.12, .053, .13), .013, axis=1)
    return mesh


def cargo_pad():
    mesh = Model("warehouse_cargo_pad", .88)
    mesh.block("BunkerArmor", (0, .067, 0), (3.31, .135, 3.12), .065, axis=1)
    mesh.block("Graphite", (0, .141, 0), (2.82, .041, 2.64), .047, axis=1)
    for side in (-1, 1):
        mesh.block("Hazard", (side * 1.29, .169, 0), (.094, .021, 1.91), .009, axis=1)
        for x in (-1.36, 1.36):
            mesh.block("IceLamp", (x, .18, side * 1.12), (.15, .063, .13), .020, axis=1)
        for step in range(5):
            angle = (step - 2) * .19 + pi * (.5 if side > 0 else 1.5)
            mesh.block("BunkerRim", (.65 * cos(angle), .164, .65 * sin(angle)),
                       (.15, .024, .06), .003, axis=1)
    return mesh


def cargo_drone():
    mesh = Model("orbital_cargo_drone", .95)
    mesh.profile("BunkerArmor", [(.31, -1.02), (.64, -1.08), (.98, -.70), (1.05, .56),
                                 (.91, .99), (.54, 1.05), (.35, .55)], 1.27, .096)
    mesh.block("Graphite", (0, .51, -.835), (.88, .26, .34), .061, axis=2)
    mesh.block("IceLamp", (0, .535, -1.012), (.63, .076, .03), .016, axis=2)
    mesh.block("BunkerRim", (0, .941, -.16), (.92, .15, 1.12), .062, axis=1)
    for side in (-1, 1):
        for end in (-1, 1):
            x, z = side * .98, end * .62
            mesh.block("BunkerArmor", (side * .64, .61, z), (.74, .23, .31), .048, axis=0)
            mesh.tube("BunkerRim", (x, .36, z), (x, .703, z), .30, .28, sides=16, cap=False)
            mesh.tube("Black", (x, .33, z), (x, .73, z), .222, .22, sides=16, cap=False)
            mesh.tube("IceLamp", (x, .38, z), (x, .408, z), .168, .161, sides=12)
            for blade in range(8):
                angle = blade * pi / 4
                mesh.block("Steel", (x + .11 * cos(angle), .66, z + .11 * sin(angle)),
                           (.175, .033, .060), .009, angle=-angle + .29, axis=1)
            mesh.tube("BunkerArmor", (side * .61, .46, z), (side * .79, .105, z * 1.31),
                      .063, .056, sides=10)
            mesh.block("Graphite", (side * .81, .047, z * 1.32), (.24, .093, .32), .036, axis=1)
            rivet(mesh, (side * .785, .49, z), (side, 0, 0), .051)
        mesh.block("Hazard", (side * .575, .389, 0), (.046, .093, .77), .014, axis=0)
        mesh.block("IceLamp", (side * .96, .57, .989), (.15, .073, .034), .009, axis=2)
    return mesh


if __name__ == "__main__":
    for model in (deck(), spotlight(), wall_mount(), hospital(), garage(), airstrip(), cargo_pad(), cargo_drone(), facade(), wall()):
        model.write()
