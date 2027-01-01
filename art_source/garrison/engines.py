"""Upper cruise engines for the garrison transport. Blender metres, nose at -X."""

from math import cos, pi, sin, tau


def build_engines(parts):
    for y in (-.82, .82):
        _engine(parts, y, 3.08)


def _engine(parts, y, z):
    def shell(material, stations):
        # The eight flats provide a seat for the removable panels.
        parts.hull(material, [(x, y, z, r, r, .586) for x, r in stations], bevel=.009)

    def collar(material, start, end, radius, aft=None, sides=24, bevel=.004):
        parts.cyl(material, ((start + end) / 2, y, z), radius, end - start,
                  axis='X', sides=sides, bevel=bevel, end_radius=aft)

    def panel(material, x, angle, radius, size, offset=0., bevel=.005):
        # Local Y is tangential and Z is outward. Angle zero is the roof.
        point = (x, y + radius*sin(angle) + offset*cos(angle),
                 z + radius*cos(angle) - offset*sin(angle))
        parts.box(material, point, size, bevel=bevel, angles=(-angle, 0., 0.))

    # A recessed impeller behind an interrupted intake lip. The blades are
    # staggered tangentially so each one sweeps back towards the outer race.
    collar('metal', -1.150, -.964, .306, .326)
    collar('steel', -1.169, -1.142, .301, .306)
    collar('rubber', -1.176, -1.151, .271)
    collar('black', -1.181, -1.166, .249)
    for i in range(16):
        a = i*tau/16
        panel('metal', -1.188, a, .157, (.019, .040, .158), offset=.034, bevel=.003)
        panel('steel', -1.198, a, .159, (.007, .011, .146), offset=.048, bevel=.002)
    collar('dark', -1.204, -1.171, .076, .098, sides=16)
    collar('bronze', -1.212, -1.198, .057, .070, sides=16)
    collar('black', -1.220, -1.208, .032, .044, sides=16)
    for i in range(12):
        panel('sand_light' if i % 3 else 'edge', -1.127, i*tau/12,
              .289, (.182, .140, .044), bevel=.007)

    # Narrow forebody, dark expansion joints and a raised service band.
    shell('dark', [(-1.015, .304), (-.47, .366), (.21, .386), (1.84, .386), (2.12, .349)])
    shell('sand', [(-.974, .319), (-.91, .340), (-.472, .377)])
    shell('edge', [(-.467, .381), (-.413, .384)])
    shell('sand_light', [(-.376, .383), (.141, .408)])
    shell('amber', [(.145, .407), (.195, .407)])
    shell('metal', [(.199, .405), (.264, .405)])
    shell('sand_light', [(.292, .404), (.368, .413), (1.218, .413), (1.269, .401)])
    shell('sand_dark', [(1.305, .400), (1.380, .410)])
    shell('sand', [(1.392, .408), (1.864, .408), (1.975, .372)])
    shell('edge', [(1.980, .371), (2.071, .369)])

    # Matched side armour, cooling slots, band latches and exposed hard lines.
    for side in (-1, 1):
        a = side*pi/2
        panel('dark', -.114, a, .396, (.361, .125, .032), bevel=.013)
        for i in range(4):
            panel('edge', -.244 + i*.082, a, .416, (.035, .108, .014), bevel=.004)
        panel('metal', .777, a, .412, (.789, .265, .023), bevel=.011)
        panel('sand', .771, a, .424, (.744, .228, .021), bevel=.010)
        for x in (.438, 1.104):
            panel('steel', x, a, .433, (.042, .172, .017))
        panel('edge', 1.331, a, .408, (.196, .116, .037), bevel=.008)
        panel('black', 1.331, a, .427, (.117, .057, .011), bevel=.003)
        panel('amber', 1.331, a, .434, (.073, .021, .007), bevel=.002)
        panel('dark', 1.668, a, .407, (.346, .233, .023), bevel=.010)
        for i in range(4):
            panel('metal', 1.535 + i*.082, a, .420, (.035, .207, .022))
        a = side*pi/4
        panel('sand_dark', .861, a, .412, (1.042, .190, .021))
        for dz, material in ((.036, 'bronze'), (-.036, 'metal')):
            start = (.350, y + side*(.306 - dz), z + .306 + dz)
            end = (1.438, start[1], start[2])
            parts.beam(material, start, end, .013, sides=8)
        for x in (.374, .914, 1.389):
            panel('edge', x, a, .436, (.056, .175, .025))
    panel('edge', .747, 0., .415, (.768, .252, .025))
    panel('sand_light', .747, 0., .430, (.711, .218, .022))
    panel('dark', 1.612, 0., .413, (.385, .157, .025))
    for i in range(4):
        panel('steel', 1.475 + i*.089, 0., .427, (.029, .146, .018))

    # The hot section tapers inside the armoured tail. Alternating flutes
    # stand proud of the casing and extend past the luminous annulus.
    collar('black', 2.035, 2.487, .349, .315)
    for i in range(4):
        r = .384 - i*.010
        collar('metal' if i % 2 else 'edge', 2.087+i*.089, 2.142+i*.089, r, r-.009)
    collar('bronze', 2.434, 2.510, .343, .361)
    collar('dark', 2.491, 2.841, .362, .391)
    collar('rubber', 2.831, 2.907, .393)
    collar('steel', 2.897, 2.928, .382, .373)
    collar('black', 2.920, 2.937, .351)
    collar('cyan', 2.931, 2.947, .299, bevel=.002)
    collar('dark', 2.942, 2.955, .280, bevel=.002)
    collar('metal', 2.951, 2.964, .223, .198, bevel=.002)
    collar('black', 2.960, 2.970, .179, bevel=.002)
    for i in range(16):
        panel('metal' if i % 2 else 'sand_dark', 2.746, i*tau/16,
              .389, (.468, .107, .052), bevel=.009)
