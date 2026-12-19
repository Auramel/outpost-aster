"""Model the five cumulative rangefinder assemblies in the Aster-02 frame.

Run with Blender 5.3 --background --factory-startup --python rangefinder.py --
<destination.blend>. Each rank remains a collection of editable machined parts.
The numbered stages fit the exposed left rail above the moving magazine well.
"""
import math
from pathlib import Path
import sys

import bpy

# Design coordinates are thousandths of the normalized glTF length. The
# receiver runs along X, with +Y up, +Z outboard and the muzzle toward -X.
SCALE = 11.368824005126953 / 1000
# Translate the side pod outboard to clear the R5 cooling lines and leave
# a clear beam through the entire 14-unit objective aperture at every rank.
STANDOFF = 12
SHELL = "Parker"
DARK = "Midnight"
STEEL = "Machined"
BRASS = "Brown metal"
TAN = "Desert ceramic"
BLACK = "Ink"
GLASS = "Blue glass"
LIGHT = "Ice light"
RIM = "Decor chrome"
BRONZE = "Pale Bronze"


def new_rank(rank):
    global collection
    collection = bpy.data.collections.new(f"Range_R{rank}")
    bpy.context.scene.collection.children.link(collection)


def part(name, vertices, faces, finish, bevel):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([(x * SCALE, -(z + STANDOFF) * SCALE, y * SCALE) for x, y, z in vertices], [], faces)
    mesh.update()
    mesh.materials.append(bpy.data.materials[finish])
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    if bevel:
        edge = obj.modifiers.new("Edge break", "BEVEL")
        edge.width = bevel * SCALE
        edge.segments = 3
        edge.angle_limit = math.radians(31)
        edge.harden_normals = True
        edge.use_clamp_overlap = True
        obj.modifiers.new("Panel normals", "WEIGHTED_NORMAL")
    return obj


def panel(name, profile, near, far, finish, bevel=.35, top=False):
    """Extrude a side or roof profile with closed bevelled edges."""
    n = len(profile)
    if sum(x * v - y * u for (x, y), (u, v) in zip(profile, profile[1:] + profile[:1])) < 0:
        profile = profile[::-1]
    vertices = [(x, y, z) for z in (near, far) for x, y in profile]
    if top:
        vertices = [(x, z, y) for x, y, z in vertices]
    faces = [list(reversed(range(n))), list(range(n, 2 * n))]
    faces += [(i, (i+1) % n, (i+1) % n+n, i+n) for i in range(n)]
    if top:
        faces = [tuple(reversed(face)) for face in faces]
    part(name, vertices, faces, finish, bevel)


def turned(name, x, y, z, sections, finish, segments=32, side=False):
    """Turn a radial profile including any bore, stepped lip and undercuts."""
    vertices, faces = [], []
    for dx, radius in sections:
        for i in range(segments):
            theta = math.tau * i / segments
            along, a, b = dx, radius * math.cos(theta), radius * math.sin(theta)
            vertices.append((x + a, y + b, z + along) if side else (x + along, y + a, z + b))
    for j in range(len(sections)):
        k = (j + 1) % len(sections)
        for i in range(segments):
            n = (i + 1) % segments
            faces.append((j*segments+i, j*segments+n, k*segments+n, k*segments+i))
    obj = part(name, vertices, faces, finish, 0)
    if segments > 8:
        for face in obj.data.polygons:
            face.use_smooth = True
        # Smooth around each ring, preserving the turned steps.
        for edge in obj.data.edges:
            edge.use_edge_sharp = edge.vertices[0] // segments == edge.vertices[1] // segments


def disk(name, x, y, z, radius, length, finish, side=False, sides=32):
    # Centred cap for a lens, fastener or indicator.
    vertices = []
    for dx in (0, length):
        for i in range(sides):
            theta = math.tau * i / sides
            a, b = radius * math.cos(theta), radius * math.sin(theta)
            vertices.append((x+a,y+b,z+dx) if side else (x+dx,y+a,z+b))
    faces = [list(reversed(range(sides))), list(range(sides, sides*2))]
    faces += [(i, (i+1) % sides, (i+1) % sides+sides, i+sides) for i in range(sides)]
    part(name, vertices, faces, finish, min(radius*.12, length*.23))


def bolt(x, y, z):
    disk("Counterbore", x, y, z-.25, 2.15, .55, BLACK, True, 20)
    disk("Allen bolt", x, y, z+.15, 1.63, .52, STEEL, True, 20)
    disk("Hex socket", x, y, z+.57, .81, .22, DARK, True, 6)


def model():
    new_rank(1)
    # Forked rail clamp, two jaws below the sensor, grounded in the receiver
    # at z=19. The lowest outboard edge clears the magazine collar at y=75.26.
    for x in (29, 68):
        panel("Dovetail", [(x,82), (x+5,77), (x+16,77), (x+16,93), (x+12,97), (x,97)],
              19-STANDOFF, 38-STANDOFF, DARK, .8)
        panel("Saddle", [(x+2,83), (x+6,79), (x+14,79), (x+14,94), (x+2,94)], 35-STANDOFF, 37, STEEL, .65)
    panel("Receiver", [(22,88), (29,81), (71,81), (84,86), (84,99), (80,103),
                       (36,103), (33,100), (24,100), (22,98)], 32, 54, SHELL, 1.2)
    panel("Insulator", [(26,90), (32,84), (69,84), (80,88), (80,98), (28,98)], 53, 55, DARK, .52)
    panel("Lid", [(28,91), (33,86), (69,86), (78,89), (78,96), (28,96)], 54.6, 55.8, STEEL)
    bolt(33, 91, 55.8)
    bolt(74, 92, 55.8)
    for x in range(40, 65, 5):
        panel("Baffle", [(x,88), (x+2,88), (x+4,94), (x+2,94)], 55.5, 56.4, BLACK, .21)
    # Rear-facing power indicator stays visible beside the later focus dial.
    disk("Pilot ferrule", 83, 91, 36, 2.5, 1.6, DARK)
    disk("Pilot lens", 84.4, 91, 36, 1.4, .55, LIGHT)
    disk("Objective", 21.3, 94, 48, 5, 4, GLASS)

    new_rank(2)
    turned("Objective barrel", 0, 94, 48, [(6,8), (7,9), (24,9), (26,7), (26,5), (6,5)], DARK)
    turned("Lens hood", 0, 94, 48, [(2,9), (3,10), (8,10), (9,9), (9,7), (2,7)], SHELL)
    turned("Focus collar", 0, 94, 48, [(11,9), (12,10), (17,10), (18,9), (18,8), (11,8)], BRASS)
    for x in (10, 19, 21):
        turned("Field stop", x, 94, 48, [(0,9), (.25,9.5), (.95,9.5), (1.2,9), (1.2,8.5), (0,8.5)], STEEL)
    disk("Anti-reflective coating", 4, 94, 48, 7.3, 3.2, GLASS)

    new_rank(3)
    panel("Cheek shield", [(24,87), (32,79), (70,79), (86,85), (86,99), (79,105),
                           (62,105), (59,102), (35,102), (24,98)], 50, 57, TAN, 1.0)
    panel("Thermal break", [(28,89), (35,82), (69,82), (82,87), (82,98), (75,102),
                            (63,102), (60,99), (29,97)], 56.5, 57.8, DARK, .45)
    panel("Fluted guard", [(36,85), (66,85), (74,88), (74,96), (36,96)], 57.5, 58.6, SHELL, .34)
    for x in range(39, 68, 5):
        panel("Flute", [(x,87), (x+2,87), (x+5,94), (x+3,94)], 58.25, 59.4, STEEL, .28)
    bolt(32, 92, 57.8)
    bolt(78, 93, 57.8)

    new_rank(4)
    turned("Ocular", 0, 94, 49, [(82,9), (85,10), (93,10), (95,8), (95,5), (82,5)], DARK, 40)
    turned("Detent", 0, 94, 49, [(86,9.8), (86.5,10.6), (90,10.6), (90.5,9.8),
                                (90.5,9), (86,9)], BRONZE, 40)
    turned("Bezel", 0, 94, 49, [(94,7.8), (95,7.8), (95.6,7.2), (95.6,6), (94,6)], STEEL, 40)
    disk("Rear optic", 92, 94, 49, 5.35, 2, GLASS)
    disk("Pupil", 93.8, 94, 49, 3.8, .48, BLACK)
    disk("Return indicator", 94.2, 94, 49, 2.75, .44, LIGHT)
    for i in range(16):
        phi = math.tau * i / 16
        disk("Dial notch", 94.65, 94+8*math.cos(phi), 49+8*math.sin(phi), .49, .6, RIM, sides=8)

    new_rank(5)
    panel("Crash hood", [(14,43), (28,31), (74,31), (83,40), (83,56), (76,61),
                         (41,61), (37,57), (17,57), (14,54)], 100, 107, DARK, 1.05, True)
    panel("Ceramic spine", [(21,44), (31,34), (72,34), (80,42), (80,53), (73,58),
                            (42,58), (38,54), (21,54)], 106.3, 108.4, TAN, .68, True)
    panel("Datum", [(28,44), (34,38), (70,38), (75,43), (75,52), (28,52)],
          108, 109.2, SHELL, .42, True)
    for x in (34, 41, 48, 55, 62):
        panel("Cooling rib", [(x,40), (x+3,40), (x+6,50), (x+3,50)],
              108.9, 110.6, STEEL, .42, True)
    for x in (58, 64, 70):
        panel("Warning dash", [(x,53), (x+3,53), (x+4.4,56.5), (x+1.4,56.5)],
              108.1, 108.85, BRASS, .16, True)


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    source = Path(__file__).resolve().parents[1] / "art" / "Aster-02-Ranks.blend"
    with bpy.data.libraries.load(str(source)) as (src, dst):
        dst.materials = src.materials
    model()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=sys.argv[sys.argv.index("--") + 1], compress=True)
