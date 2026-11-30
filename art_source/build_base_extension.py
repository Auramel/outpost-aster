"""Bake the fort's pedestrian infrastructure and freight depot."""

from math import pi

from build_models import Model, rivet
from build_fortifications import MATERIALS


def roof_deck():
    m = Model("upper_service_deck", .54)
    m.block("Graphite", (0, -.29, 0), (3.80, .48, 4.0), .078, axis=1)
    m.block("BunkerArmor", (0, -.064, 0), (3.78, .128, 4.0), .046, axis=1)
    for side in (-1, 1):
        m.block("BunkerRim", (side * 1.81, -.17, 0), (.20, .23, 3.99), .022, axis=0)
        m.block("Graphite", (side * 1.47, .005, 0), (.21, .017, 3.78), .007, axis=1)
        for index in range(4):
            z = (index - 1.5) * .96
            m.block("OliveMetal", (side * .88, .004, z), (1.29, .014, .92), .027, axis=1)
            m.block("Hazard", (side * 1.67, .007, z), (.09, .019, .31), .004, axis=1)
            rivet(m, (side * 1.54, .014, z - .32), (0, 1, 0), .034)
            rivet(m, (side * .218, .014, z + .32), (0, 1, 0), .034)
    return m


def roof_guard():
    m = Model("upper_guardrail", .89)
    for z in (-1.06, 1.06):
        m.block("BunkerRim", (0, .043, z), (.31, .087, .30), .031, axis=1)
        m.block("BunkerArmor", (0, .76, z), (.14, 1.52, .15), .016, axis=0)
        m.block("Graphite", (0, 1.60, z), (.16, .21, .17), .019, axis=0)
        for x in (-.093, .093):
            rivet(m, (x, .091, z + .081), (0, 1, 0), .024)
    for y in (.22, .58, .91, 1.23, 1.64):
        size = .084 if y in (.22, 1.64) else .040
        m.block("Steel" if y == 1.64 else "BunkerRim", (0, y, 0), (size, size, 2.24), .011, axis=2)
    return m


def stair_tread():
    m = Model("recessed_stair_tread", .84)
    m.block("BunkerArmor", (0, -.079, 0), (2.32, .158, .352), .019, axis=1)
    m.block("BunkerRim", (0, -.026, -.165), (2.26, .056, .031), .008, axis=2)
    for x in (-.95, .95):
        m.block("Hazard", (x, .004, -.11), (.25, .012, .13), .005, axis=1)
        rivet(m, (x, .012, .089), (0, 1, 0), .023)
    for z in (-.061, .027, .109):
        m.block("Graphite", (0, .005, z), (1.54, .011, .022), .003, axis=1)
    return m


def stair_facade():
    m = Model("recessed_access_bastion", .46)
    # Local +X faces the courtyard. The opening between the cheeks is 2.76 m wide.
    for z, width in ((-7.68, 10.22), (1.22, 2.06)):
        m.block("BunkerConcrete", (-.17, 5.60, z), (.63, 11.20, width), .10, axis=0)
        m.block("SteelSkirt", (.05, 1.14, z), (.25, 2.28, width - .025), .056, axis=0)
        for height, thickness in ((5.01, .28), (9.52, .43), (10.93, .22)):
            m.block("BunkerRim", (.136, height, z), (.32, thickness, width - .03), .038, axis=0)
        for offset in range(int(width / 1.35)):
            rib = z + (offset - (int(width / 1.35) - 1) / 2) * 1.35
            m.block("BunkerArmor", (.20, 4.82, rib), (.37, 9.16, .37), .072, axis=0)
            m.block("BunkerRim", (.348, 8.30, rib), (.075, .52, .44), .013, axis=0)
            for y in (1.58, 4.11, 7.97, 9.07):
                rivet(m, (.398, y, rib), (1, 0, 0), .047)
    m.block("BunkerConcrete", (-.69, 7.29, -1.15), (1.44, 8.11, 2.80), .106, axis=0)
    for z in (-2.52, .21):
        m.block("BunkerArmor", (.25, 1.60, z), (.57, 3.20, .26), .055, axis=0)
        m.block("IceLamp", (.548, 2.12, z), (.028, .79, .073), .008, axis=0)
    m.block("BunkerRim", (.21, 3.20, -1.15), (.67, .33, 2.91), .060, axis=0)
    m.block("Graphite", (.56, 3.21, -1.15), (.055, .154, 2.45), .012, axis=0)
    return m


def firing_deck():
    m = Model("perimeter_firing_bay", .72)
    m.block("BunkerArmor", (0, -.083, .91), (3.83, .166, 2.61), .048, axis=1)
    m.profile("BunkerRim", [(-.08, .20), (.30, .33), (.30, .41), (0, .94), (-.08, .94)],
              2.56, .027)
    m.block("BunkerRim", (0, -.105, 2.142), (3.67, .15, .19), .027, axis=2)
    m.block("BunkerConcrete", (0, .34, 2.12), (3.76, .68, .37), .064, axis=2)
    m.block("SteelSkirt", (0, .70, 2.12), (3.78, .11, .41), .029, axis=1)
    for side in (-1, 1):
        x = side * 1.757
        m.block("BunkerArmor", (x, .305, 1.81), (.32, .61, .85), .048, axis=0)
        m.block("BunkerRim", (x, .627, 1.80), (.35, .091, .82), .019, axis=1)
        m.profile("BunkerArmor", [(-.61, .38), (-.19, 1.85), (-.13, 1.85), (-.13, .38)],
                  .23, .029, center=(side * .87, 0, 0))
        for z in (.33, .77, 1.21, 1.66):
            m.block("Hazard", (side * 1.47, .009, z), (.082, .015, .23), .005, axis=1)
            rivet(m, (side * 1.58, .012, z), (0, 1, 0), .030)
    return m


def wall_terminal():
    m = Model("wall_command_console", 1.23)
    m.block("BunkerRim", (0, 1.02, .005), (1.56, 1.28, .20), .065, axis=2)
    m.block("BunkerArmor", (0, 1.05, .228), (1.30, 1.15, .43), .099, axis=2)
    m.block("Graphite", (0, 1.18, .461), (1.14, .61, .09), .058, axis=2)
    m.block("Black", (0, 1.17, .516), (.96, .47, .04), .036, axis=2)
    for i in range(4):
        m.block("IceLamp", (-.20 + i * .027, 1.29 - i * .077, .543), (.54 - i * .066, .013, .012), .005, axis=2)
    for x in (-.76, .76):
        for y in (.49, 1.55):
            rivet(m, (x, y, .12), (0, 0, 1), .042)
    for x in (-.42, -.21, 0, .21, .42):
        m.block("Steel", (x, .733, .471), (.147, .079, .048), .018, axis=2)
    m.block("AmberLamp", (.53, .823, .494), (.067, .024, .028), .008, axis=2)
    return m


def freight_portal():
    m = Model("logistics_portal", .48)
    m.profile("BunkerConcrete", [(4.2, .42), (7, .10), (9.9, -.67), (11.52, -1.19),
                                 (11.61, -4.78), (4.20, -4.78)], 6.64, .092)
    for side in (-1, 1):
        m.profile("BunkerConcrete", [(0, .48), (4.22, .45), (4.22, -4.78), (0, -4.78)],
                  1.46, .080, center=(side * 2.59, 0, 0))
        m.block("SteelSkirt", (side * 2.36, 2.10, .465), (.79, 4.20, .31), .039, axis=2)
        m.block("IceLamp", (side * 2.04, 2.73, .646), (.090, 1.20, .045), .013, axis=2)
        for y in (1.15, 2.39, 4.76, 8.70):
            rivet(m, (side * 2.58, y, .64 - max(0.0, y - 4.4) * .123), (0, 0, 1), .054)
    m.block("BunkerRim", (0, 4.39, .519), (5.63, .39, .40), .050, axis=2)
    m.block("BunkerArmor", (0, 9.48, -.44), (6.66, .49, .48), .048, axis=2)
    for z in (-4.48, -2.38, -.57):
        m.block("IceLamp", (0, 4.177, z), (2.78, .043, .095), .009, axis=1)
    return m


def freight_frame():
    m = Model("vehicle_gate_gantry", .46)
    m.block("BunkerConcrete", (0, 12.58, -.62), (20.6, 8.56, 5.23), .23, axis=1)
    m.block("BunkerArmor", (0, 9.16, 2.08), (19.65, 1.22, .69), .11, axis=2)
    m.block("BunkerRim", (0, 16.81, 1.62), (20.1, .36, .81), .072, axis=1)
    for side in (-1, 1):
        x = side * 8.62
        m.profile("BunkerConcrete", [(0, 2.94), (3.02, 2.44), (12.68, 1.40), (13.89, -.33), (13.89, -4.65), (0, -4.65)],
                  3.62, .15, center=(x, 0, 0))
        m.block("BunkerArmor", (side * 7.14, 4.07, 1.20), (.64, 8.15, .81), .08, axis=2)
        m.block("Graphite", (side * 7.14, 4.20, 1.65), (.23, 6.3, .15), .045, axis=2)
        for y in (1.12, 3.22, 5.32, 7.42):
            m.block("AmberLamp", (side * 7.14, y, 1.748), (.103, .405, .047), .016, axis=2)
            rivet(m, (side * 9.42, y, 2.17 - y * .084), (0, 0, 1), .090)
    for i in range(7):
        x = (i - 3) * 2.6
        m.block("SteelSkirt", (x, 14.60, 2.01), (2.46, 2.88, .33), .06, axis=2)
        m.block("Graphite", (x, 14.62, 2.207), (2.0, .51, .15), .025, axis=2)
        for step in range(5):
            m.block("BunkerRim", (x + (step - 2) * .33, 14.62, 2.30), (.102, .42, .045), .008, axis=2)
    return m


def freight_leaf():
    m = Model("vehicle_gate_lift_panel", .53)
    m.block("Graphite", (0, 4.05, 0), (13.58, 8.10, .74), .11, axis=2)
    for row in range(4):
        y = (row + .5) * 2.012
        for side in (-1, 1):
            x = side * 3.36
            m.block("BunkerArmor", (x, y, .355), (6.66, 1.94, .21), .060, axis=2)
            m.block("SteelSkirt", (x, y - .62, .481), (5.85, .34, .11), .027, axis=2)
            for dx in (-2.76, 2.76):
                rivet(m, (x + dx, y + .63, .514), (0, 0, 1), .076)
    for i in range(15):
        m.block("Hazard", ((i - 7) * .81, .36, .514), (.48, .14, .040), .012, angle=.38, axis=2)
    return m


def service_hangar():
    m = Model("freight_service_hangar", .42)
    m.block("BunkerArmor", (0, 6.65, -.48), (19.8, .72, 13.6), .28, axis=1)
    m.block("SteelSkirt", (0, 2.91, -6.88), (19.36, 5.82, .56), .117, axis=2)
    for side in (-1, 1):
        x = side * 9.35
        m.block("BunkerConcrete", (x, 3.04, -.50), (1.05, 6.08, 12.60), .15, axis=0)
        for z in (-4.8, -1.6, 1.6, 4.8):
            m.block("BunkerArmor", (x + side * .49, 3.15, z), (.29, 5.92, .47), .062, axis=0)
        m.block("Graphite", (side * 4.65, 2.98, 5.99), (8.65, 5.96, .63), .18, axis=2)
        m.block("SteelSkirt", (side * 4.65, 2.57, 6.34), (7.48, 4.93, .17), .064, axis=2)
        for row in range(13):
            m.block("BunkerRim", (side * 4.65, .35 + row * .371, 6.43), (7.40, .090, .051), .014, axis=2)
        m.block("AmberLamp", (side * 4.65, 5.64, 6.39), (2.20, .107, .105), .018, axis=2)
    for x in (-5.0, 5.0):
        m.block("Graphite", (x, 7.10, -3.1), (5.3, .63, 3.21), .091, axis=1)
        for n in range(12):
            m.block("BunkerRim", (x + (n - 5.5) * .395, 7.452, -3.1), (.16, .09, 2.77), .009, axis=1)
    return m


def oil_tank():
    m = Model("orbital_fuel_reservoir", .52)
    for grade, radius, floor, top in (("Graphite", 3.58, 0, .38), ("BunkerArmor", 3.38, .38, 5.70),
                                       ("SteelSkirt", 3.46, 5.70, 5.92), ("BunkerRim", 3.34, 5.92, 6.35)):
        m.tube(grade, (0, floor, 0), (0, top, 0), radius, 2.92 if top > 6 else radius, sides=40)
    for y in (.56, 2.12, 4.78, 5.56):
        m.tube("SteelSkirt", (0, y, 0), (0, y + .13, 0), 3.44, 3.44, sides=32, cap=False)
    m.tube("Graphite", (.82, 5.92, 0), (.82, 6.81, 0), .74, .58, sides=16)
    m.tube("BunkerRim", (-.86, 0, 3.42), (-.86, 5.85, 3.42), .11, .11, sides=12)
    m.tube("BunkerRim", (.86, 0, 3.42), (.86, 5.85, 3.42), .11, .11, sides=12)
    for y in range(15):
        m.tube("Steel", (-.86, .33 + y * .381, 3.43), (.86, .33 + y * .381, 3.43), .048, sides=10)
    return m


def cargo_apron():
    m = Model("orbital_freight_apron", .39)
    m.block("Graphite", (0, -.10, 0), (28, .20, 27), .083, axis=1)
    for row in range(6):
        for lane in range(7):
            x, z = (lane - 3) * 3.985, (row - 2.5) * 4.48
            m.block("BunkerArmor" if (row * 5 + lane) % 6 else "SteelSkirt", (x, .005, z), (3.94, .052, 4.43), .041, axis=1)
    for side in (-1, 1):
        m.block("Hazard", (side * 12.40, .043, 0), (.19, .018, 24.3), .006, axis=1)
        for j in range(12):
            coord = (j - 5.5) * 2
            m.block("IceLamp", (side * 13.0, .062, coord), (.24, .091, .19), .018, axis=1)
        for x in (-7.6, 7.6):
            m.block("Ceramic", (x, .036, side * 7.84), (4.5, .017, .23), .008, axis=1)
            m.block("Ceramic", (x + (1 if x > 0 else -1) * 2.1, .036, side * 6.40),
                    (.25, .017, 3.0), .007, axis=1)
    return m


if __name__ == "__main__":
    for model in (roof_deck(), roof_guard(), stair_tread(), stair_facade(), firing_deck(),
                  wall_terminal(), freight_portal(), freight_frame(), freight_leaf(), service_hangar(),
                  oil_tank(), cargo_apron()):
        model.write()
