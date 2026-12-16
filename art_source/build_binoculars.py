"""Build the handheld range binoculars in the same coordinates as the operator's gloves."""

from math import cos, pi, sin
from build_models import MATERIALS, Model

MATERIALS.update({
    "OpticalCoating": ("163750", .55, .13),
    "OpticalEdge": ("327290", .43, .22),
    "OpticalGlint": ("84c4d6", .25, .16, .20),
})


def eyecup(model, x):
    # Section from the sprung rubber boot to the recessed, coated ocular.
    section = [
        (.034, .013, "GripPolymer"), (.036, .020, "GripPolymer"), (.036, .025, "Graphite"),
        (.030, .028, "Black"), (.030, .031, "Black"), (.036, .033, "GripPolymer"),
        (.036, .037, "GripPolymer"), (.031, .040, "Black"), (.032, .043, "Black"),
        (.039, .048, "GripPolymer"), (.039, .055, "GripPolymer"), (.037, .058, "GripPolymer"),
        (.032, .058, "Black"), (.029, .055, "Black"), (.028, .043, "Graphite"),
        (.026, .041, "Steel"), (.025, .039, "Black"), (.024, .038, "OpticalEdge"),
        (.022, .040, "OpticalCoating"), (.015, .042, "OpticalCoating"), (.008, .043, "OpticalCoating"),
    ]
    circle = [(cos(i * pi / 24), sin(i * pi / 24)) for i in range(48)]
    for (r, z, finish), (next_r, next_z, _) in zip(section, section[1:]):
        for i, (a, b) in enumerate(circle):
            u, v = circle[i - 1]
            color = finish
            if r == .024 and 13 <= i <= 18:
                color = "OpticalGlint"
            points = [(x + a*r, b*r, z), (x + u*r, v*r, z),
                      (x + u*next_r, v*next_r, next_z), (x + a*next_r, b*next_r, next_z)]
            model.face(color, points, (a*(next_z-z), b*(next_z-z), r-next_r))
    model.face("OpticalCoating", [(x + .008*a, .008*b, .043) for a, b in circle], (0, 0, 1))


def binoculars():
    m = Model("aster_binoculars", 5.2)
    m.block("Graphite", (0, 0, -.046), (.190, .071, .122), .014, axis=2)
    for side in (-1, 1):
        x = side * .058
        m.block("Cowl", (x, .003, -.048), (.100, .091, .124), .016, axis=2)
        m.block("GripPolymer", (side * .111, -.006, -.049), (.026, .079, .114), .010)
        m.tube("Graphite", (x, 0, -.101), (x, 0, -.134), .047, .044, 32)
        m.tube("GripPolymer", (x, 0, -.123), (x, 0, -.145), .046, sides=32)
        m.tube("OpticalCoating", (x, 0, -.144), (x, 0, -.146), .038, sides=32)
        m.tube("Graphite", (x, 0, .009), (x, 0, .019), .045, .041, 32)
        eyecup(m, x)
        # Recessed top pads, ribs, fasteners and tactile diopter scales.
        m.block("Black", (x, .048, -.050), (.063, .007, .096), .004, axis=1)
        for i in range(7):
            m.block("GripPolymer", (x, .052, -.082 + .010*i), (.056, .005, .006), .0015, axis=1)
        for dx in [-.037, .037]:
            for z in [-.086, -.009]:
                u = x + dx
                m.tube("Steel", (u, .047, z), (u, .050, z), .003, sides=12)
                m.tube("Black", (u, .050, z), (u, .0503, z), .0018, sides=6)
        for i in range(-4, 5):
            angle = i * .135
            m.block("Hazard" if i == 0 else "Steel", (x + .040*sin(angle), .040*cos(angle), .019),
                    (.0014, .005 if i % 2 else .009, .0014), .0003, -angle, axis=2)
    m.block("Graphite", (0, .037, -.045), (.049, .029, .087), .005, axis=1)
    m.tube("Black", (0, .047, -.075), (0, .047, -.033), .018, sides=32)
    for i in range(-7, 8):
        angle = i * pi / 16
        m.block("GripPolymer", (.018*sin(angle), .047 + .018*cos(angle), -.054),
                (.0022, .003, .035), .0006, -angle, axis=2)
    m.block("CarbineAccent", (0, .052, -.018), (.028, .004, .008), .001)
    m.block("Black", (0, -.005, .016), (.029, .031, .011), .003, axis=2)
    m.block("AmberLamp", (0, .003, .022), (.012, .0024, .001), .0004, axis=2)
    return m


if __name__ == "__main__":
    binoculars().write()
