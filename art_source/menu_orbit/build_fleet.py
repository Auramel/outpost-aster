"""Model the close orbital views of the existing Aster fleet."""

from pathlib import Path

import build_models
from build_cruiser import carrier, cruiser, escort
from build_models import rivet


def bridge(ship):
    ship.block("BunkerRim", (0, 4.65, 7.95), (4.72, .62, 3.94), .25, axis=1)
    ship.block("Graphite", (0, 5.02, 7.94), (3.80, .41, 3.18), .12, axis=1)
    ship.block("TurretPlate", (0, 5.29, 8.44), (4.02, .30, 2.98), .11, axis=1)
    ship.block("BunkerRim", (.0, 5.68, 8.59), (1.84, .59, 1.77), .19, axis=1)
    ship.block("Graphite", (.0, 5.99, 8.54), (1.37, .25, 1.42), .08, axis=1)
    ship.block("TurretForged", (-.76, 5.64, 10.02), (1.43, .32, .94), .08, axis=1)
    for side in (-1, 1):
        ship.block("Black", (side * 1.93, 5.0, 7.65), (.12, .26, 2.25), .055)
        for bay in range(7):
            ship.block("AmberLamp", (side * 2.0, 5.04, 6.77 + bay * .29),
                       (.04, .073, .16), .013)
        ship.block("BunkerRim", (side * 2.25, 4.00, 9.02), (.80, .34, 1.37), .12)
        ship.block("Black", (side * 2.44, 4.09, 8.46), (.25, .20, .58), .07)
        ship.block("TurretForged", (side * 2.30, 3.03, 10.72), (.81, .63, 2.32), .14, axis=1)
    for x, z, height in [(-.55, 8.27, 8.12), (.65, 8.89, 7.28), (-1.35, 9.70, 6.92)]:
        ship.tube("BarrelSteel", (x, 5.51, z), (x, height - .25, z + .07), .09, .043, 8)
        ship.tube("Steel", (x, height - .49, z + .05), (x, height, z + .08), .044, .017, 8)
        ship.block("TurretForged", (x, height - .62, z + .07), (.29, .20, .14), .025)
    ship.block("AmberLamp", (-.55, 8.05, 8.35), (.12, .16, .12), .032)
    ship.block("Graphite", (0, 6.30, 8.87), (1.91, .21, .29), .057, axis=1)


def radiator(ship, side):
    x = side * 8.0
    ship.block("Graphite", (x, 1.64, 7.26), (3.20, .56, 10.4), .25, axis=1)
    for z, count in [(4.42, 8), (9.35, 10)]:
        length = count * .41 + .18
        ship.block("TurretForged", (x, 1.93, z), (2.84, .42, length), .13, axis=1)
        ship.block("Black", (x, 2.16, z), (2.38, .08, length - .37), .032, axis=1)
        for fin in range(count):
            at = z + (fin - (count - 1) / 2) * .34
            ship.block("BarrelSteel", (x, 2.225, at), (2.34, .12, .18), .032, axis=1)
        for edge in (-1, 1):
            ship.block("Steel", (x + edge * 1.29, 2.13, z), (.10, .09, length - .40), .021, axis=1)
    ship.tube("BarrelSteel", (x - side * 1.70, 1.93, 2.24),
              (x - side * 1.70, 1.93, 12.47), .18, .18, 8)
    for z in [3.1, 6.2, 8.3, 10.0, 11.6]:
        ship.block("TurretPlate", (x - side * 1.70, 2.0, z), (.42, .28, .40), .06, axis=1)


def cruiser_close():
    ship = cruiser()
    ship.name = "aster_menu_cruiser"
    spine = [(-.62, -24.8), (.62, -24.8), (2.9, -17.7), (4.7, -7.0), (6.2, 6.0),
             (5.8, 15.1), (3.5, 17.6), (-3.5, 17.6), (-5.8, 15.1), (-6.2, 6.0),
             (-4.7, -7.0), (-2.9, -17.7)]
    ship.profile("Graphite", spine, .94, .36, axis=1, center=(0, 2.55, 0))
    for z, width, length in [(-20.94, 2.28, 4.64), (-15.35, 3.79, 5.71), (-8.58, 5.04, 6.23),
                             (-2.05, 6.34, 5.61), (13.16, 5.91, 4.52)]:
        ship.block("BunkerArmor", (0, 3.06, z), (width, .63, length), .29, axis=1)
        ship.block("TurretForged", (0, 3.43, z + .4), (width * .53, .24, length - 1.52), .095, axis=1)
        ship.block("Black", (0, 3.56, z - .12), (width * .37, .056, .73), .022, axis=1)
        for hatch in (-1, 1):
            ship.block("BunkerRim", (hatch * width * .32, 3.39, z + length * .35),
                       (width * .19, .23, .79), .078, axis=1)
    bridge(ship)
    for side in (-1, 1):
        radiator(ship, side)
        for z, x, width, length, height in [(-19.1, 1.78, 1.65, 3.22, 1.30),
                                            (-15.0, 2.97, 2.10, 4.20, 1.72),
                                            (-10.0, 4.36, 2.70, 4.52, 1.85),
                                            (-4.95, 5.77, 3.13, 4.46, 1.95),
                                            (.02, 7.38, 3.55, 4.73, 1.92),
                                            (5.14, 9.12, 3.95, 4.58, 1.10),
                                            (10.02, 10.03, 3.35, 4.26, 1.04),
                                            (15.13, 9.45, 3.21, 4.70, 1.21)]:
            ship.block("TurretForged", (side * x, height - .20, z), (width + .34, .69, length + .13),
                       .29, angle=side * .19, axis=1)
            ship.block("BunkerRim", (side * x, height + .27, z - .24), (width, .69, length - .13),
                       .30, angle=side * .19, axis=1)
            ship.block("BunkerArmor", (side * (x - .35), height + .67, z + .22),
                       (width * .60, .31, length * .72), .12, angle=side * .19, axis=1)
            ship.block("Black", (side * (x + width * .29), height + .61, z - length * .22),
                       (.30, .08, .68), .024, angle=side * .19, axis=1)
            ship.block("AmberLamp", (side * (x + width * .28), height + .66, z - length * .22),
                       (.10, .046, .42), .02, angle=side * .19, axis=1)
            for offset in (-.26, .26):
                rivet(ship, (side * (x - width * .47), height + .58, z + length * offset), (0, 1, 0), .086, "TurretPlate")
        for z, x in [(-10.5, 5.8), (-4.1, 7.95), (1.7, 9.94), (7.4, 11.48), (12.9, 11.53)]:
            ship.block("Graphite", (side * x, -.72, z), (1.37, 1.24, 4.58), .33, axis=0)
            ship.block("Black", (side * (x + .66), -.73, z), (.12, .68, 3.09), .051, axis=0)
            for light in range(5):
                ship.block("AmberLamp", (side * (x + .73), -.57, z - 1.15 + light * .57),
                           (.049, .095, .25), .018, axis=0)
            ship.block("TurretPlate", (side * (x + .49), -1.35, z + .04), (.29, .35, 3.37), .09, axis=0)
        for x, radius, lip in [(3.1, 1.75, 21.30), (7.25, 1.28, 19.93)]:
            x *= side
            ship.tube("BarrelSteel", (x, -2.15, lip - .46), (x, -2.15, lip + .31),
                      radius * 1.06, radius * .93, 24, cap=False)
            for shutter in (-1, 1):
                ship.block("Graphite", (x, -2.15 + shutter * radius * .32, lip + .07),
                           (radius * 1.34, .12, .21), .049, axis=2)
    return ship


def escort_close():
    ship = escort()
    ship.name = "aster_menu_escort"
    ship.block("Graphite", (0, 1.20, -4.01), (3.02, .87, 11.62), .36, axis=1)
    ship.block("TurretForged", (0, 1.68, -3.64), (2.28, .31, 8.12), .13, axis=1)
    ship.block("BunkerRim", (0, 2.13, 3.91), (2.31, .75, 3.16), .23, axis=1)
    ship.block("TurretPlate", (0, 2.52, 4.39), (1.83, .28, 1.72), .11, axis=1)
    ship.tube("BarrelSteel", (.4, 2.53, 4.52), (.4, 3.71, 4.61), .066, .027, 8)
    for side in (-1, 1):
        for x, z, width, length in [(2.8, -1.9, 1.44, 4.01), (4.71, 3.71, 2.80, 5.87),
                                     (6.70, 6.49, 2.14, 2.94), (3.13, 9.10, 1.85, 4.26)]:
            ship.block("BunkerRim", (side * x, .82, z), (width, .88, length), .29,
                       angle=side * .18, axis=1)
            ship.block("TurretForged", (side * x, 1.35, z - .12), (width * .74, .29, length * .71), .12,
                       angle=side * .18, axis=1)
            ship.block("AmberLamp", (side * x, 1.51, z + length * .22), (.16, .08, .36), .018)
        ship.tube("BarrelSteel", (side * 3.2, -.20, 13.72), (side * 3.2, -.20, 14.39),
                  1.13, .94, 16, cap=False)
    return ship


def carrier_close():
    ship = carrier()
    ship.name = "aster_menu_carrier"
    ship.block("BunkerRim", (0, 1.71, -4.69), (6.61, 1.29, 17.02), .55, axis=1)
    ship.block("Graphite", (0, 2.47, -3.75), (4.26, .54, 14.13), .22, axis=1)
    ship.block("TurretPlate", (0, 3.32, 8.45), (4.79, .69, 5.46), .24, axis=1)
    ship.block("BunkerRim", (0, 3.82, 9.23), (2.54, .45, 2.65), .18, axis=1)
    ship.tube("BarrelSteel", (.60, 3.84, 9.59), (.60, 5.29, 9.68), .073, .027, 8)
    for side in (-1, 1):
        for z in (-5.3, .40, 6.06, 11.2):
            x = side * 9.21
            ship.block("TurretForged", (x, 1.24, z), (5.44, 1.10, 4.72), .4, axis=1)
            ship.block("BunkerArmor", (x, 1.91, z - .10), (4.17, .51, 3.60), .21, axis=1)
            ship.block("Black", (side * 11.98, 1.02, z - .1), (.18, .77, 2.82), .058)
            ship.block("AmberLamp", (side * 12.1, 1.14, z - .15), (.092, .16, .89), .039)
        ship.tube("BarrelSteel", (side * 9.2, -.18, 14.92), (side * 9.2, -.18, 15.84),
                  1.53, 1.30, 20, cap=False)
    return ship


if __name__ == "__main__":
    build_models.OUTPUT = Path(__file__).resolve().parents[2] / "assets/art/menu"
    for detail in (cruiser_close(), escort_close(), carrier_close()):
        detail.write()
