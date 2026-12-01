"""Bake the original Aster fleet transport used by the orbital supply route."""

from build_models import Model


def cruiser():
    mesh = Model("aster_orbital_cruiser", 0.33)
    hull = [(-0.9, -26), (0.9, -26), (7.5, -8), (11.4, 5),
            (11.9, 14), (9.4, 19), (-9.4, 19), (-11.9, 14), (-11.4, 5), (-7.5, -8)]
    mesh.profile("BunkerArmor", hull, 2.55, 0.54, axis=1)
    trench = [(x * 0.93, z * 0.95 + 0.21) for x, z in hull]
    mesh.profile("Graphite", trench, 1.15, 0.22, axis=1, center=(0, -1.19, 0))
    keel = [(-0.65, -24.1), (0.65, -24.1), (5.4, -6), (8.3, 10),
            (6.0, 17.8), (-6.0, 17.8), (-8.3, 10), (-5.4, -6)]
    mesh.profile("Alloy", keel, 1.10, 0.33, axis=1, center=(0, -1.92, 0))
    mesh.profile("BunkerRim", [(x * 0.84, z * 0.78 + 0.2) for x, z in hull],
                 1.65, 0.42, axis=1, center=(0, 1.6, 1.8))

    mesh.block("Graphite", (0, -2.54, 5.2), (5.9, 0.16, 8.7), 0.07, axis=1)
    mesh.block("Black", (0, -2.655, 5.2), (3.7, 0.08, 7.7), 0.03, axis=1)
    for side in (-1, 1):
        mesh.block("CarbineAccent", (side * 2.24, -2.72, 5.2), (0.31, 0.16, 7.65), 0.065, axis=1)
        mesh.block("IceLamp", (side * 1.83, -2.72, 5.2), (0.09, 0.06, 6.2), 0.018, axis=1)
        for bay in range(7):
            z = 1.95 + bay * 1.02
            mesh.block("BunkerRim", (side * 2.85, -2.56, z), (0.62, 0.29, 0.27), 0.06, axis=1)

    mesh.block("Alloy", (0, 2.68, 6.0), (4.9, 1.55, 8.8), 0.31, axis=1)
    mesh.block("BunkerArmor", (0, 3.83, 8.2), (3.8, 1.22, 4.55), 0.29, axis=1)
    mesh.block("Graphite", (0, 4.38, 7.5), (4.0, 0.44, 3.05), 0.21, axis=1)
    for index in range(8):
        x = (index - 3.5) * 0.43
        mesh.block("IceLamp", (x, 4.31, 5.965), (0.28, 0.085, 0.045), 0.014, axis=2)

    for side in (-1, 1):
        shoulder = [(1.6, -16.0), (4.2, -11.8), (10.7, 9.2), (9.7, 14.7),
                    (7.5, 14.66), (3.1, 1.0)]
        mesh.profile("BunkerRim", [(x * side, z) for x, z in shoulder], 0.95, 0.28,
                     axis=1, center=(0, -2.02, 0))
        mesh.block("CarbineAccent", (side * 5.81, -2.64, 9.68), (0.42, 0.16, 8.15), 0.07,
                   angle=side * 0.26, axis=1)
        mesh.block("Alloy", (side * 10.68, -1.02, 10.38), (1.68, 1.84, 6.1), 0.23, axis=1)
        mesh.block("Graphite", (side * 10.82, -1.89, 10.38), (1.83, 0.32, 5.35), 0.13, axis=1)
        for fin in range(6):
            mesh.block("BunkerRim", (side * 10.87, -2.15, 8.48 + fin * 0.72),
                       (1.35, 0.27, 0.28), 0.064, axis=1)
    for side in (-1, 1):
        for i in range(9):
            z = -16.2 + i * 3.58
            x = (2.5 + i * 0.79) * side
            panel = "CarbineAccent" if i in (2, 3, 7) else "BunkerRim"
            mesh.block(panel, (x, -1.56, z), (1.45, 0.28, 2.72), 0.12, angle=-side * 0.22, axis=1)
            mesh.block("Graphite", (x - side * 0.65, -2.08, z + 0.36), (0.76, 0.23, 1.37), 0.07, angle=-side * 0.22, axis=1)
            for j in range(3):
                mesh.block("AmberLamp", (x - side * 0.63, -2.23, z + 0.31 + j * 0.24),
                           (0.32, 0.06, 0.082), 0.022, axis=1)
        for x, radius, length in [(3.1, 1.75, 4.8), (7.25, 1.28, 3.7)]:
            x *= side
            aft = 20.35 + (4.8 - length) * -1.25
            y = -2.15
            mesh.tube("Alloy", (x, y, aft - length), (x, y, aft + 0.64), radius * 0.81, radius, 16)
            mesh.tube("Graphite", (x, y, aft + 0.61), (x, y, aft + 1.06), radius * 0.96, radius * 0.91, 16, cap=False)
            mesh.tube("IceLamp", (x, y, aft + 0.72), (x, y, aft + 0.98), radius * 0.74, radius * 0.69, 16)
            for vent in range(3):
                mesh.block("IceLamp", (x + (vent - 1) * 0.40, y - radius * 0.90, aft - 0.59),
                           (0.14, 0.14, 1.54), 0.052, axis=1)
    return mesh


def escort():
    mesh = Model("aster_orbital_escort", .55)
    mesh.profile("BunkerArmor", [(-.8, -15), (.8, -15), (3.3, -4), (4.7, 8),
                                  (2.8, 13), (-2.8, 13), (-4.7, 8), (-3.3, -4)],
                 1.8, .23, axis=1)
    mesh.block("BunkerRim", (0, 1.02, 3.3), (3.15, 1.12, 8.91), .3, axis=1)
    for side in (-1, 1):
        wing = [(side * x, z) for x, z in [(2.8, -.1), (7.6, 3.2), (9.4, 9.2), (5.2, 7.8)]]
        mesh.profile("Alloy", wing, .8, .14, axis=1)
        x = side * 3.2
        mesh.tube("Graphite", (x, -.2, 8), (x, -.2, 13.9), 1.08, 1.09, sides=12)
        mesh.tube("IceLamp", (x, -.2, 13.85), (x, -.2, 14.1), .76, .76, sides=12)
        mesh.block("AmberLamp", (side * 7.9, -.44, 7.5), (.29, .08, 1.24), .02)
    return mesh


def carrier():
    mesh = Model("aster_orbital_carrier", .56)
    outline = [(-2, -18), (2, -18), (5.8, -9), (5.8, 13), (3.1, 17),
               (-3.1, 17), (-5.8, 13), (-5.8, -9)]
    mesh.profile("BunkerArmor", outline, 2.5, .38, axis=1)
    mesh.block("Graphite", (0, -1.1, 4.4), (9.2, 1.8, 10.8), .35, axis=1)
    mesh.block("BunkerRim", (0, 2.05, 8.5), (5.5, 2.2, 7.8), .52, axis=1)
    for side in (-1, 1):
        x = side * 9.2
        mesh.block("BunkerRim", (x, -.12, 2.8), (5.2, 2.4, 22.1), .75, axis=1)
        mesh.block("Alloy", (x * .68, -.36, 7.1), (6.7, 1.4, 8.8), .48, axis=1)
        mesh.tube("Graphite", (x, -.18, 11.4), (x, -.18, 15.25), 1.46, 1.44, sides=16)
        mesh.tube("IceLamp", (x, -.18, 15.22), (x, -.18, 15.5), 1.14, 1.14, sides=16)
        for bay in range(5):
            mesh.block("AmberLamp", (x, -1.36, -.7 + bay * 2.2), (1.86, .075, .19), .023)
    return mesh


if __name__ == "__main__":
    for ship in (cruiser(), escort(), carrier()):
        ship.write()
