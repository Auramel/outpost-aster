"""Bake the authored Stinger, Dragonfly and Bulba assemblies for Godot."""

from math import cos, pi, sin

from build_models import Model, OUTPUT, add, mean, mul, sub, turret_base, turret_cartridge, turret_emitters, turret_head, turret_wreck


def fastener(model, center, axis=2, radius=0.026):
    direction = -1 if center[axis] < 0 else 1
    offset = tuple(direction * 0.018 if i == axis else 0 for i in range(3))
    model.tube("Black", sub(center, offset), center, radius * 1.22, sides=16)
    model.tube("ScuffedEdge", center, add(center, offset), radius, radius * 0.78, sides=8, smooth=False)
    slot = (0.028, 0.009, 0.005) if axis == 2 else (0.005, 0.009, 0.028)
    model.block("Black", add(center, mul(offset, 1.02)), slot, 0.002)


def louver(model, x, y, z, width, rows, axis=2):
    if axis == 2:
        model.block("Black", (x, y, z), (width + 0.065, rows * 0.057 + 0.035, 0.045), 0.018)
        for index in range(rows):
            offset = (index - (rows - 1) / 2) * 0.057
            model.block("TurretForged", (x, y + offset, z - 0.024), (width, 0.023, 0.028), 0.008)
    else:
        side = 1 if x > 0 else -1
        model.block("Black", (x, y, z), (0.045, rows * 0.057 + 0.035, width + 0.065), 0.018)
        for index in range(rows):
            offset = (index - (rows - 1) / 2) * 0.057
            model.block("TurretForged", (x + side * 0.024, y + offset, z), (0.028, 0.023, width), 0.008)


def optic(model, x, y, face, radius):
    model.tube("TurretForged", (x, y, face + 0.08), (x, y, face), radius * 1.31, radius * 1.18, 32)
    model.tube("Black", (x, y, face), (x, y, face - 0.038), radius * 1.10, radius, 32)
    model.ellipsoid("TurretScanLamp", (x, y, face - 0.032), (radius * 0.78, radius * 0.78, radius * 0.25), 28, 10)


def bearing(model, radius):
    for finish, start, end, lower, upper in [
        ("Black", 0.00, 0.068, radius * 0.97, radius),
        ("TurretForged", 0.066, 0.14, radius, radius),
        ("TurretPlate", 0.14, 0.25, radius, radius * 0.91),
        ("ScuffedEdge", 0.25, 0.272, radius * 0.91, radius * 0.89),
        ("Black", 0.272, 0.322, radius * 0.86, radius * 0.86),
        ("TurretForged", 0.322, 0.365, radius * 0.86, radius * 0.83),
    ]:
        model.tube(finish, (0, start, 0), (0, end, 0), lower, upper, 48)
    for index in range(10):
        angle = (index + 0.5) * 2 * pi / 10
        x, z = sin(angle) * radius * 0.965, cos(angle) * radius * 0.965
        model.block("TurretForged", (x, 0.145, z), (0.20, 0.255, 0.18), 0.035, angle, 1)
        model.tube("Black", (x, 0.266, z), (x, 0.285, z), 0.039, sides=8, smooth=False)
        model.tube("ScuffedEdge", (x, 0.285, z), (x, 0.298, z), 0.026, sides=8, smooth=False)
    for x in [-0.115, 0.0, 0.115]:
        model.block("Black", (x, 0.174, -radius * 0.975), (0.086, 0.105, 0.052), 0.010)
        model.block("AmberLamp", (x, 0.174, -radius), (0.052, 0.043, 0.021), 0.007)


def dock(model, radius):
    angle = -0.61
    radial = (cos(angle), 0, sin(angle))
    x, _, z = mul(radial, radius + 0.145)
    model.block("TurretForged", (x, 0.095, z), (0.53, 0.17, 0.42), 0.034, angle, 1)
    model.profile("TurretArmor", [(-0.233, -0.19), (0.17, -0.19), (0.26, -0.116), (0.26, 0.123),
                                  (0.175, 0.198), (-0.20, 0.198), (-0.258, 0.109), (-0.258, -0.112)],
                  0.054, 0.019, 1, (x, 0.166, z), angle)
    for side in (-1, 1):
        across = mul((-radial[2], 0, radial[0]), 0.139 * side)
        for column in range(3):
            offset = add(across, mul(radial, (column - 1) * 0.103))
            center = add((x, 0.197, z), offset)
            model.block("Hazard", center, (0.06, 0.012, 0.038), 0.004, angle - 0.32, 1)


def hollow_barrel(model, x, y, front, inner, outer, length=0.22, sides=24):
    back = front + length
    model.tube("BarrelSteel", (x, y, back), (x, y, front + 0.045), outer * 0.96, outer, sides, cap=False)
    model.tube("ScuffedEdge", (x, y, front + 0.045), (x, y, front), outer, outer * 0.91, sides, cap=False)
    for index in range(sides):
        a = 2 * pi * index / sides
        b = 2 * pi * (index + 1) / sides

        def point(angle, radius, z):
            return (x + cos(angle) * radius, y + sin(angle) * radius, z)

        model.face("TurretForged", [point(a, outer * 0.91, front), point(b, outer * 0.91, front),
                                  point(b, inner, front), point(a, inner, front)], (0, 0, -1))
        model.face("Black", [point(a, inner, front), point(b, inner, front),
                             point(b, inner * 0.89, back), point(a, inner * 0.89, back)], (-cos((a + b) / 2), -sin((a + b) / 2), 0))
    model.tube("Black", (x, y, back + 0.018), (x, y, back), inner * 0.93, sides=sides)


def pod_cell(model, x, y, front):
    radius = 0.108
    hollow_barrel(model, x, y, front, 0.075, radius, 0.124, 16)
    for index in range(16):
        square = []
        circle = []
        for angle in (2 * pi * index / 16, 2 * pi * (index + 1) / 16):
            dx, dy = cos(angle), sin(angle)
            edge = 0.12 / max(abs(dx), abs(dy))
            square.append((x + dx * edge, y + dy * edge, front + 0.025))
            circle.append((x + dx * radius, y + dy * radius, front + 0.025))
        model.face("TurretForged", [square[0], square[1], circle[1], circle[0]], (0, 0, -1))


def insignia(model, x, y, z, side):
    for direction in (-1, 1):
        for row in range(3):
            start = z + direction * (0.035 + row * 0.023)
            tip = z + direction * (0.175 - row * 0.018)
            height = y - row * 0.036
            model.face("Ceramic", [(x, height + 0.016, start), (x, height + 0.076, tip),
                                    (x, height + 0.035, tip), (x, height - 0.012, start)], (side, 0, 0))


def stinger_muzzle(model):
    # A machined octagonal housing wraps the bore without a solid panel across it.
    y = 0.015
    front = -2.605
    rings = [(-2.01, 0.158, 0.139), (-2.15, 0.218, 0.204),
             (-2.549, 0.208, 0.190), (-2.598, 0.163, 0.151)]

    def octagon(z, x_radius, y_radius):
        profile = [(1, 0.55), (0.56, 1), (-0.56, 1), (-1, 0.55),
                   (-1, -0.55), (-0.56, -1), (0.56, -1), (1, -0.55)]
        return [(x * x_radius, y + height * y_radius, z) for x, height in profile]

    rows = [octagon(*ring) for ring in rings]
    for index, (lower, upper) in enumerate(zip(rows, rows[1:])):
        for i in range(8):
            j = (i + 1) % 8
            points = [lower[i], lower[j], upper[j], upper[i]]
            center = mean(points)
            model.face("ScuffedEdge" if index == 2 else "TurretPlate",
                       points, (center[0], center[1] - y, 0))
    outer = rows[-1]
    inner = octagon(front + 0.012, 0.098, 0.100)
    for i in range(8):
        j = (i + 1) % 8
        model.face("TurretForged", [outer[i], outer[j], inner[j], inner[i]], (0, 0, -1))
    hollow_barrel(model, 0, y, front, 0.064, 0.110, 0.187)


def stinger():
    base = Model("stinger_base", 2.40)
    bearing(base, 0.72)
    for index in range(4):
        angle = pi * 0.25 + index * pi * 0.5
        x, z = cos(angle), sin(angle)
        base.profile("TurretPlate", [(-0.36, -0.10), (-0.21, -0.18), (0.33, -0.17), (0.46, -0.10), (0.46, 0.10),
                                      (0.33, 0.17), (-0.21, 0.18), (-0.36, 0.10)],
                     0.125, 0.025, 1, (x * 0.99, 0.145, z * 0.99), angle)
        base.block("TurretForged", (x * 1.39, 0.066, z * 1.39), (0.32, 0.118, 0.40), 0.044, angle, 1)
        base.tube("TurretForged", (x * 1.37, 0.12, z * 1.37), (x * 1.13, 0.37, z * 1.13), 0.064, 0.079, 24)
        base.tube("ScuffedEdge", (x * 1.13, 0.37, z * 1.13), (x * 1.01, 0.45, z * 1.01), 0.041, sides=24)
    base.tube("Black", (0, 0.35, 0), (0, 0.84, 0), 0.39, sides=48)
    for index in range(7):
        y = 0.385 + index * 0.065
        base.tube("TurretForged", (0, y, 0), (0, y + 0.036, 0), 0.45, 0.44, 48)
    base.tube("TurretPlate", (0, 0.83, 0), (0, 0.94, 0), 0.53, 0.56, 48)
    base.tube("ScuffedEdge", (0, 0.94, 0), (0, 0.991, 0), 0.56, 0.53, 48)
    dock(base, 0.78)

    head = Model("stinger_head", 2.7)
    head.profile("TurretPlate", [(-0.27, -0.53), (-0.34, 0.25), (-0.24, 0.61), (0.018, 0.71),
                                  (0.37, 0.62), (0.52, 0.33), (0.52, -0.20), (0.30, -0.55)],
                 1.06, 0.094)
    head.profile("TurretForged", [(0.07, 0.47), (0.0, 0.65), (0.07, 0.74), (0.35, 0.70), (0.42, 0.47)], 0.96, 0.041)
    head.block("TurretForged", (0, 0.541, 0.17), (0.96, 0.106, 0.70), 0.038)
    head.block("TurretPlate", (0, 0.589, 0.26), (0.58, 0.065, 0.37), 0.024)
    for side in [-1, 1]:
        x = side * 0.532
        louver(head, x, 0.26, 0.24, 0.31, 4, axis=0)
        for z in [-0.26, 0.50]:
            fastener(head, (x, 0.12, z), axis=0)
        optic(head, side * 0.35, 0.28, -0.54, 0.074)
        head.block("TurretScanLamp", (side * 0.34, 0.405, -0.499), (0.095, 0.019, 0.024), 0.005)
    head.tube("Black", (0, 0.015, 0.38), (0, 0.015, -0.61), 0.29, 0.25, 40)
    barrel = Model("stinger_barrel", 3.2)
    barrel.profile("TurretPlate", [(-0.16, -1.12), (-0.19, -0.43), (-0.16, -0.29), (0.17, -0.29),
                                    (0.25, -0.49), (0.22, -0.85), (0.12, -1.12)], 0.55, 0.052)
    barrel.block("TurretForged", (0, 0.22, -0.71), (0.48, 0.12, 0.66), 0.04)
    barrel.block("BarrelSteel", (0, 0.015, -1.65), (0.295, 0.25, 1.34), 0.034)
    stinger_muzzle(barrel)
    for side in [-1, 1]:
        for index in range(3):
            barrel.block("Black", (side * 0.212, 0.037, -2.23 - index * 0.104), (0.017, 0.089, 0.024), 0.006, -0.44)
        for z in [-0.51, -0.87]:
            fastener(barrel, (side * 0.278, 0.055, z), axis=0)
    return base, head, barrel


def dome(model, finish, scale, start, end, samples):
    # Each skirt panel is curved on both axes with a gap revealing the dark inner liner.
    sections = [(-0.303, 0.650), (-0.209, 0.638), (-0.052, 0.583),
                (0.10, 0.497), (0.247, 0.390), (0.363, 0.253), (0.422, 0.102)]
    rings = []
    for height, radius in sections:
        rings.append([(sin(start + (end - start) * i / samples) * radius * scale, height,
                       cos(start + (end - start) * i / samples) * radius * scale * 1.10)
                      for i in range(samples + 1)])
    for lower, upper in zip(rings, rings[1:]):
        for i in range(samples):
            face = [lower[i], lower[i + 1], upper[i + 1], upper[i]]
            center = mean(face)
            normals = [(x, (y + 0.125) * 0.92, z / 1.21) for x, y, z in face]
            model.face(finish, face, (center[0], center[1] + 0.125, center[2]), normals)


def dragonfly():
    base = Model("dragonfly_base", 2.60)
    bearing(base, 0.97)
    base.tube("TurretForged", (0, 0.36, 0), (0, 0.50, 0), 0.62, 0.59, 48)
    base.tube("Black", (0, 0.50, 0), (0, 0.64, 0), 0.59, 0.54, 48)
    dock(base, 0.97)

    head = Model("dragonfly_head", 2.95)
    head.tube("TurretForged", (0, -0.44, 0), (0, -0.30, 0), 0.61, 0.66, 32)
    head.tube("ScuffedEdge", (0, -0.32, 0), (0, -0.275, 0), 0.67, 0.64, 32)
    dome(head, "Black", 0.975, 0.0, 2 * pi, 32)
    for sector in range(8):
        start = (sector - 0.5) * pi / 4
        finish = "TurretArmor" if sector in (0, 4) else "TurretPlate"
        dome(head, finish, 1.0, start + 0.018, start + pi / 4 - 0.018, 5)
    head.tube("TurretForged", (0, 0.405, 0), (0, 0.435, 0), 0.123, 0.117, 24)
    for side in (-1, 1):
        for depth, radius, finish in [(0.54, 0.24, "Black"), (0.636, 0.225, "TurretForged"),
                                      (0.69, 0.172, "ScuffedEdge")]:
            head.tube(finish, (side * depth, 0.05, 0), (side * (depth + 0.057), 0.05, 0),
                      radius, radius * 0.90, 24)
        head.profile("TurretForged", [(-0.305, 0.52), (-0.317, 0.30), (-0.12, 0.26),
                                    (0.00, 0.44), (-0.14, 0.61)], 0.12, 0.024,
                     center=(side * 0.42, 0, 0))
        fastener(head, (side * 0.415, -0.216, -0.482), radius=0.020)
    head.block("TurretForged", (0, 0.27, -0.50), (0.51, 0.23, 0.27), 0.045)
    optic(head, -0.085, 0.281, -0.637, 0.070)
    optic(head, 0.14, 0.24, -0.64, 0.039)
    guns = Model("dragonfly_guns", 3.12)
    for side in [-1, 1]:
        x = side * 0.72
        guns.profile("TurretPlate", [(-0.06, -0.62), (-0.103, 0.25), (0.05, 0.45), (0.32, 0.39),
                                      (0.49, 0.19), (0.49, -0.39), (0.35, -0.68), (0.06, -0.70)],
                     0.36, 0.043, center=(x, 0, 0))
        guns.profile("TurretArmor", [(-0.028, -0.635), (0.049, -0.70), (0.32, -0.70),
                                     (0.48, -0.44), (0.42, 0.13), (0.315, 0.20), (0.05, 0.125)],
                     0.055, 0.015, center=(x + side * 0.178, 0, 0))
        guns.block("Black", (x, 0.276, -0.676), (0.27, 0.47, 0.087), 0.036)
        louver(guns, x + side * 0.208, 0.233, -0.42, 0.23, 3, axis=0)
        for z in [-0.60, 0.05]:
            fastener(guns, (x + side * 0.208, 0.149, z), axis=0, radius=0.020)
        for row in range(3):
            y = 0.12 + row * 0.16
            front = -1.678 + row * 0.06
            guns.tube("TurretForged", (x, y, -0.69), (x, y, -0.91), 0.081, 0.064, 32)
            guns.tube("BarrelSteel", (x, y, -0.86), (x, y, front + 0.16), 0.051, 0.040, 32, cap=False)
            hollow_barrel(guns, x, y, front, 0.028, 0.056, 0.19)
        insignia(guns, x + side * 0.183, 0.25, 0.06, side)
        for index in range(3):
            guns.block("Hazard", (x + side * 0.207, 0.080, -0.22 + index * 0.12), (0.012, 0.063, 0.047), 0.005, 0.41)
    return base, head, guns


def bulba():
    base = Model("bulba_base", 2.58)
    bearing(base, 1.00)
    base.tube("TurretForged", (0, 0.36, 0), (0, 0.49, 0), 0.63, 0.62, 48)
    base.tube("Black", (0, 0.49, 0), (0, 0.56, 0), 0.57, 0.55, 48)
    dock(base, 1.0)

    head = Model("bulba_head", 2.82)
    for side in [-1, 1]:
        head.profile("TurretForged", [(-0.46, 0.47), (-0.44, -0.33), (-0.26, -0.45), (-0.025, -0.26),
                                    (0.29, -0.08), (0.35, 0.18), (0.08, 0.37)],
                     0.20, 0.055, center=(side * 0.345, 0, 0))
        head.tube("Black", (side * 0.41, 0.0, 0.0), (side * 0.70, 0.0, 0.0), 0.23, 0.21, 40)
        head.tube("TurretForged", (side * 0.69, 0.0, 0.0), (side * 0.75, 0.0, 0.0), 0.205, 0.172, 40)
    head.profile("TurretPlate", [(-0.29, 0.25), (-0.26, -0.48), (-0.12, -0.57), (0.30, -0.55),
                                  (0.46, -0.31), (0.39, 0.22), (0.24, 0.40)],
                 0.65, 0.062)
    head.block("TurretForged", (0, 0.08, -0.554), (0.45, 0.47, 0.114), 0.032)
    head.block("Black", (0, 0.11, -0.62), (0.11, 0.38, 0.031), 0.021)
    head.block("TurretScanLamp", (0, 0.14, -0.639), (0.035, 0.24, 0.019), 0.008)
    for x in [-0.20, 0.20]:
        for y in [-0.08, 0.24]:
            fastener(head, (x, y, -0.615))
    pods = Model("bulba_pods", 3.08)
    outline = [(-0.33, -0.59), (-0.34, 0.54), (-0.24, 0.71), (0.14, 0.70),
               (0.44, 0.55), (0.53, 0.20), (0.53, -0.57), (0.39, -0.71), (-0.19, -0.71)]
    for side in [-1, 1]:
        x = side * 0.61
        pods.profile("TurretPlate", outline, 0.61, 0.055, center=(x, 0, 0))
        pods.block("Black", (x, 0.13, -0.704), (0.56, 0.78, 0.024), 0.030)
        for column in [-1, 1]:
            pods.block("TurretForged", (x + column * 0.277, 0.125, -0.706), (0.089, 0.79, 0.144), 0.025)
            for row in range(3):
                pod_cell(pods, x + column * 0.12, 0.37 - row * 0.24, -0.784)
        for y in [-0.26, 0.515]:
            pods.block("TurretForged", (x, y, -0.710), (0.57, 0.090, 0.144), 0.025)
            pods.block("Black", (x, y, -0.784), (0.23, 0.053, 0.025), 0.009)
            pods.block("TurretScanLamp", (x, y, -0.795), (0.16, 0.022, 0.019), 0.007)
        pods.profile("TurretArmor", [(-0.251, -0.64), (-0.283, 0.41), (-0.13, 0.63),
                                      (0.09, 0.59), (0.29, 0.35), (0.41, -0.31),
                                      (0.33, -0.62), (0.19, -0.68)],
                     0.077, 0.022, center=(x + side * 0.283, 0, 0))
        louver(pods, x + side * 0.322, 0.16, -0.03, 0.67, 4, axis=0)
        pods.block("Black", (x + side * 0.325, -0.055, 0.08), (0.029, 0.061, 0.89), 0.009)
        pods.block("Hazard", (x + side * 0.341, -0.055, 0.04), (0.011, 0.028, 0.72), 0.004)
        insignia(pods, x + side * 0.343, 0.31, 0.38, side)
        for index in range(4):
            pods.block("Hazard", (x + side * 0.326, -0.15, -0.36 + index * 0.15), (0.014, 0.096, 0.071), 0.005, side * 0.46)
        for z in [-0.52, 0.52]:
            fastener(pods, (x + side * 0.329, 0.07, z), axis=0)
        pods.block("TurretForged", (x, 0.49, 0.20), (0.40, 0.081, 0.63), 0.026)
        pods.block("Black", (x, 0.04, 0.655), (0.43, 0.54, 0.11), 0.028)
    return base, head, pods


def sensor_bank(model, mounts):
    for x, y, z, radius in mounts:
        model.profile("TurretArmor", [(-0.02, -0.02), (-radius * 1.36, 0.11), (-radius * 1.27, 0.22),
                                       (radius * 0.89, 0.18), (radius * 1.46, 0.08), (radius * 1.39, -0.03)],
                      radius * 2.98, 0.023, center=(x, y, z))
        optic(model, x, y, z - 0.10, radius)
        model.block("TurretForged", (x, y - radius, z + 0.12), (radius * 1.58, radius, 0.32), 0.022)
        model.block("TurretScanLamp", (x, y + radius * 1.31, z + 0.08),
                    (radius * 1.61, 0.012, 0.039), 0.004)


def damper(model, lower, upper, radius):
    mid = add(lower, mul(sub(upper, lower), 0.64))
    model.tube("TurretForged", lower, mid, radius, radius * 0.89, 16)
    model.tube("ScuffedEdge", mid, upper, radius * 0.56, sides=14)
    for x, y, z in (lower, upper):
        model.tube("Black", (x - 0.063, y, z), (x + 0.063, y, z), radius * 1.13, sides=16)
        model.tube("TurretArmor", (x - 0.069, y, z), (x + 0.069, y, z), radius * 0.65, sides=14)


def side_rack(model, x, y, z, side, height=0.28, length=0.36):
    c = (x, y, z)
    model.block("Black", c, (0.32, height, length), 0.047)
    model.block("TurretArmor", (x, y + height * 0.04, z), (0.34, height * 0.83, length * 0.91), 0.037)
    model.block("TurretForged", (x, y + height * 0.43, z + 0.015), (0.35, 0.073, length * 0.76), 0.018)
    model.block("Hazard", (x + side * 0.169, y, z + length * 0.21), (0.015, height * 0.55, 0.037), 0.006)
    for end in (-1, 1):
        fastener(model, (x + side * 0.174, y - height * 0.23, z + end * length * 0.27), axis=0, radius=0.014)
    model.tube("Black", (x - 0.072, y + height * 0.53, z), (x + 0.072, y + height * 0.53, z), 0.016, sides=10)


def thresher_upgrades():
    drive = Model("thresher_drive", 2.8)
    for side in (-1, 1):
        x = side * 0.423
        drive.profile("TurretArmor", [(-0.047, 0.16), (-0.028, -0.16), (0.039, -0.24), (0.106, -0.16),
                                      (0.131, 0.065), (0.082, 0.164)],
                      0.216, 0.026, center=(x, 0, 0))
        drive.block("Black", (x, 0.109, 0.005), (0.13, 0.027, 0.232), 0.008)
        for i in range(3):
            drive.block("TurretForged", (x, 0.127, 0.051 + i * 0.029), (0.115, 0.020, 0.016), 0.003)
    sleeve = Model("thresher_sleeve", 3.2)
    for i in range(5):
        angle = pi * (i * 2 / 5 + 0.5)
        sleeve.block("TurretArmor", (cos(angle) * 0.101, sin(angle) * 0.101, 0),
                     (0.056, 0.036, 0.22), 0.011, angle - pi / 2, 2)
    for z in (-0.105, 0.097):
        sleeve.tube("TurretForged", (0, 0, z - 0.021), (0, 0, z + 0.022), 0.122, 0.119, 20, cap=False)
    optics = Model("thresher_optics", 3.3)
    sensor_bank(optics, [(0, 0.059, -0.069, 0.085), (0.157, 0.025, -0.024, 0.046)])
    brace = Model("thresher_brace", 2.8)
    for side in (-1, 1):
        damper(brace, (side * 0.70, -0.14, 0.12), (side * 0.56, 0.195, -0.05), 0.067)
    service = Model("thresher_dock", 2.12)
    service.profile("TurretArmor", [(-0.26, -0.18), (-0.17, -0.235), (0.17, -0.235), (0.26, -0.18),
                                    (0.236, 0.16), (0.156, 0.225), (-0.16, 0.225), (-0.236, 0.16)],
                    0.071, 0.021, axis=1)
    service.block("Black", (0, 0.036, 0), (0.396, 0.017, 0.302), 0.007)
    service.block("TurretForged", (0, -0.16, 0.044), (0.26, 0.29, 0.211), 0.035)
    for x in (-0.213, 0.213):
        service.block("Hazard", (x, 0.04, 0.119), (0.043, 0.010, 0.107), 0.004)
    drums = []
    for side, label in [(-1, "left"), (1, "right")]:
        drum = Model(f"thresher_drum_{label}", 2.8)
        x, y, z = side * 0.731, -0.103, 0.227
        for reach, r0, r1, finish in [(0.078, 0.248, 0.254, "TurretPlate"),
                                      (0.168, 0.254, 0.214, "TurretArmor"),
                                      (0.214, 0.128, 0.106, "TurretForged")]:
            depth = max(-0.075, reach - 0.10)
            drum.tube(finish, (x + side * depth, y, z), (x + side * reach, y, z), r0, r1, 24)
        for i in range(6):
            angle = i * pi / 3
            fastener(drum, (x + side * 0.195, y + 0.163 * cos(angle), z + 0.163 * sin(angle)),
                     axis=0, radius=0.014)
        # Repeated links follow the curved return path toward the cradle.
        for i in range(10):
            t = i / 9
            y = -0.293 - sin(t * pi) * 0.073 + 0.248 * t
            z = 0.176 - t * 0.426
            x = side * (0.739 - t * 0.152)
            drum.block("Black", (x, y, z), (0.116, 0.044, 0.061), 0.011, 0.67 * (1 - 2 * t))
            drum.block("TurretForged", (x, y - 0.018, z), (0.077, 0.019, 0.038), 0.005)
        drums.append(drum)
    return drive, sleeve, optics, brace, service, *drums


def stinger_upgrades():
    coils = Model("stinger_coils", 2.7)
    for side in (-1, 1):
        x = side * 0.569
        coils.profile("TurretArmor", [(-0.20, -0.38), (-0.20, 0.35), (-0.097, 0.59), (0.22, 0.50),
                                      (0.38, 0.29), (0.40, -0.19), (0.28, -0.46), (0.02, -0.51)],
                      0.245, 0.048, center=(x, 0, 0))
        louver(coils, side * 0.693, 0.19, 0.20, 0.40, 4, axis=0)
        optic(coils, x, 0.171, -0.484, 0.057)
        coils.block("SignalLamp", (x, 0.048, -0.515), (0.087, 0.017, 0.010), 0.005)
        for z in (-0.28, 0.44):
            fastener(coils, (side * 0.69, -0.048, z), axis=0, radius=0.019)
    casing = Model("stinger_jacket", 3.0)
    for side in (-1, 1):
        casing.profile("TurretForged", [(-0.107, -2.52), (-0.073, -1.26), (0.111, -1.19),
                                       (0.157, -1.40), (0.158, -2.33), (0.084, -2.50)],
                       0.138, 0.024, center=(side * 0.185, 0, 0))
        casing.block("Black", (side * 0.255, 0.041, -1.774), (0.022, 0.077, 0.74), 0.012)
        for index in range(3):
            casing.block("TurretScanLamp", (side * 0.267, 0.043, -1.89 + index * 0.12),
                         (0.009, 0.026, 0.082), 0.004)
    optics = Model("stinger_optics", 2.9)
    sensor_bank(optics, [(0.0, 0.671, -0.09, 0.115), (0.187, 0.592, -0.018, 0.058)])
    bank = Model("stinger_reserve", 2.6)
    for side in (-1, 1):
        side_rack(bank, side * 0.35, 0.035, 0.666, side, 0.32, 0.40)
    mount = Model("stinger_dampers", 2.75)
    for side in (-1, 1):
        damper(mount, (side * 0.655, 0.326, 0.08), (side * 0.506, 0.824, -0.022), 0.086)
        mount.block("TurretArmor", (side * 0.48, 0.75, 0.15), (0.13, 0.15, 0.36), 0.026)
    return coils, casing, optics, bank, mount


def dragonfly_upgrades():
    servos = Model("dragonfly_servos", 2.9)
    clamps = Model("dragonfly_clamps", 3.1)
    reserve = Model("dragonfly_reserve", 2.8)
    skid = Model("dragonfly_skid", 2.7)
    optics = Model("dragonfly_optics", 3.0)
    sensor_bank(optics, [(-0.157, 0.475, -0.18, 0.083), (0.158, 0.467, -0.198, 0.073),
                         (0.0, 0.552, 0.193, 0.054)])
    optics.profile("TurretForged", [(0.307, 0.13), (0.325, 0.46), (0.438, 0.43),
                                   (0.524, 0.319), (0.514, 0.20)], 0.103, 0.018)
    for side in (-1, 1):
        x = side * 0.72
        servos.profile("TurretArmor", [(-0.04, 0.09), (0.02, 0.45), (0.219, 0.51), (0.33, 0.30),
                                        (0.36, -0.02), (0.28, -0.15), (0.066, -0.13)],
                       0.139, 0.024, center=(x + side * 0.16, 0, 0))
        louver(servos, x + side * 0.233, 0.184, 0.23, 0.33, 4, axis=0)
        for y in (0.107, 0.429):
            clamps.block("TurretArmor", (x, y, -1.01), (0.199, 0.073, 0.44), 0.021)
        for xoff in (-0.084, 0.084):
            clamps.block("TurretForged", (x + xoff, 0.26, -1.24), (0.066, 0.449, 0.096), 0.020)
        side_rack(reserve, side * 0.37, -0.052, 0.618, side, 0.28, 0.39)
        damper(skid, (side * 0.839, 0.159, 0.28), (side * 0.534, 0.489, 0.264), 0.071)
        skid.block("TurretArmor", (side * 0.744, 0.225, 0.356), (0.18, 0.115, 0.33), 0.025)
    return servos, clamps, optics, reserve, skid


def bulba_upgrades():
    cycling = Model("bulba_cycling", 2.86)
    noses = Model("bulba_nose_armor", 3.10)
    optics = Model("bulba_optics", 2.98)
    reserve = Model("bulba_reserve", 2.67)
    radius = Model("bulba_expansion", 2.90)
    sensor_bank(optics, [(0, 0.51, -0.233, 0.085), (0.137, 0.458, -0.133, 0.046)])
    for side in (-1, 1):
        x = side * 0.61
        cycling.profile("TurretForged", [(-0.23, 0.36), (-0.16, 0.74), (0.01, 0.83), (0.27, 0.70),
                                        (0.39, 0.49), (0.34, 0.35)],
                        0.52, 0.047, center=(x, 0, 0))
        for index in range(4):
            cycling.block("TurretArmor", (x, 0.39 - 0.016 * index, 0.49 + 0.047 * index),
                          (0.354, 0.027, 0.029), 0.007)
        for xoff in (-0.282, 0.282):
            noses.profile("TurretArmor", [(-0.27, -0.758), (-0.26, -0.55), (-0.042, -0.44),
                                            (0.40, -0.48), (0.53, -0.60), (0.477, -0.77)],
                          0.083, 0.021, center=(x + xoff, 0, 0))
        side_rack(reserve, side * 0.37, -0.222, 0.676, side, 0.31, 0.45)
        guard_x = x + side * 0.33
        radius.profile("TurretArmor", [(-0.278, -0.39), (-0.27, 0.37), (-0.141, 0.52),
                                         (0.006, 0.41), (0.094, 0.12), (0.051, -0.48)],
                       0.122, 0.025, center=(guard_x, 0, 0))
        radius.block("Black", (guard_x + side * 0.065, -0.135, -0.022), (0.020, 0.126, 0.52), 0.008)
        for i in range(3):
            radius.block("Hazard", (guard_x + side * 0.077, -0.135, -0.15 + i * 0.116),
                         (0.012, 0.074, 0.037), 0.005, -0.35)
    cell = Model("bulba_salvo_cell", 3.1)
    cell.profile("TurretArmor", [(-0.174, -0.282), (-0.151, 0.165), (-0.058, 0.211),
                                  (0.133, 0.158), (0.171, -0.124), (0.082, -0.278)],
                 0.266, 0.027)
    cell.block("TurretForged", (0, 0, 0.13), (0.276, 0.253, 0.097), 0.022)
    cell.profile("TurretForged", [(-0.221, -0.212), (-0.231, 0.168), (-0.175, 0.195),
                                 (-0.114, 0.06), (-0.137, -0.199)], 0.242, 0.019)
    pod_cell(cell, 0, 0, -0.29)
    cell.block("AmberLamp", (0, 0.135, -0.13), (0.09, 0.021, 0.029), 0.007)
    return cycling, noses, optics, reserve, radius, cell


if __name__ == "__main__":
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for model in (turret_base(), turret_head(), turret_cartridge(), turret_wreck(),
                  *(turret_emitters(section) for section in ("complete", "mount", "left", "right")),
                  *stinger(), *dragonfly(), *bulba(), *thresher_upgrades(),
                  *stinger_upgrades(), *dragonfly_upgrades(), *bulba_upgrades()):
        model.write()
