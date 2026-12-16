"""Blender layout regression, run against a saved scene. Does not rebuild the model."""
import math
from pathlib import Path
import json

import bpy
from mathutils import Vector

scene = bpy.context.scene
graph = bpy.context.evaluated_depsgraph_get()
mounts = json.loads(Path(__file__).with_name('mounts.json').read_text(encoding='utf-8'))
problems = []


def expect(ok, details):
    if not ok:
        problems.append(details)


def location(obj):
    # Packed meshes have baked coordinates. Read the centre of the base footprint.
    points = [obj.matrix_world @ v.co for v in obj.data.vertices]
    z = min(p.z for p in points)
    rim = [p for p in points if abs(p.z - z) < .001]
    x, y = (sum(p[k] for p in rim) / len(rim) for k in (0, 1))
    return x, y, z


def places(kind, count):
    rows = mounts[str(kind)]
    assert len(rows) == count, (kind, len(rows), count)
    actual = []
    for i, row in enumerate(rows, 1):
        obj = scene.objects[f'T{kind}.{i:02} | plinth']
        centre = location(obj)
        expect(math.dist(centre, row[:3]) < .02, (obj.name, centre, row))
        actual.append(centre)
    return sorted(actual)


def top(x, y):
    hit, p, _, _, obj, _ = scene.ray_cast(graph, (x, y, 65.), (0, 0, -1))
    assert hit, ('Missing deck', x, y)
    return p.z, obj.name


# A low roof with panel seams. Sample the old stepped block and aerial locations.
obsolete = [o.name for o in scene.objects if o.name.startswith(('Upper terrace', 'Signal house'))]
expect(not obsolete, ('Obsolete geometry', obsolete))
expect(sum(o.name.startswith('Terminal_') for o in scene.objects) == 3, 'Bridge terminals')
roof = [top(x, y) for x in range(19, 30) for y in range(-10, 7)]
low, high = min(roof), max(roof)
print('Central roof, range of sampled heights', low, high)
expect(low[0] >= 36.50 and high[0] < 37.10, ('Bridge roof', low, high))

# Verify the symmetry against the actual centre of the entrance roof.
lower = places(1, 6)
gate = places(2, 3)
left, mid, right = gate
expect(abs(mid[0] + 8.) < .02 and abs(left[0] + right[0] + 16.) < .03, ('Gate symmetry', gate))
expect(5.5 < mid[0] - left[0] < 8.25, ('Gate edges', gate))
expect(max(p[1] for p in gate) - min(p[1] for p in gate) < .03, ('Gate alignment', gate))
expect(all(-17.2 < y < -6.3 and abs(z - 18.525) < .03 for _, y, z in gate), ('Gate deck', gate))
print('Gate row', [tuple(round(c, 3) for c in p) for p in gate])

# No changes in plan, only a decrease in height compared with the previous edition.
old_xy = sorted([(-25.05, 7.21), (11.77, -8.07), (-54., 7.76),
                 (-4.9, 36.73), (36.23, -8.07), (56., 28.08)])
crowns = places(3, 6)
for pos, xy in zip(crowns, old_xy):
    expect(math.dist(pos[:2], xy) < .02 and 38.5 <= pos[2] <= 46.5, ('Tower', pos, xy))
print('Crown elevations', [round(p[2], 2) for p in crowns])

# Each wing follows its own curve. Compare the planar spacing within each trio.
large = places(5, 6)
all_steps=[]
for name, wing in [('West', large[:3]), ('East', large[3:])]:
    expect(all(x < -18 if name == 'West' else x > 2 for x, _, _ in wing), (name, wing))
    gaps = [math.dist(a[:2], b[:2]) for a, b in zip(wing, wing[1:])]
    all_steps.extend(gaps)
    print(name, 'plan distances', *(round(d, 3) for d in gaps))
    expect(min(gaps) > 0 and max(gaps) <= 1.05 * min(gaps), ('Uneven spacing', name, gaps))

expect(max(all_steps)-min(all_steps)<.002, ('Both wings',all_steps))
from mathutils.bvhtree import BVHTree
def bounds(obj):
    points = [obj.matrix_world @ Vector(p) for p in obj.bound_box]
    return [(min(axis), max(axis)) for axis in zip(*points)]


def intersects(box, other):
    return all(a <= d and c <= b for (a, b), (c, d) in zip(box, other))


def world_tree(obj):
    if obj.matrix_world.is_identity:
        return BVHTree.FromObject(obj, graph)
    mesh = obj.evaluated_get(graph).data
    return BVHTree.FromPolygons([obj.matrix_world @ v.co for v in mesh.vertices],
                                [tuple(f.vertices) for f in mesh.polygons])


# Retain the full overlap test, skipping distant meshes by their world bounds.
# Linked swarm meshes have object transforms, unlike the baked fort geometry.
meshes = [o for o in scene.objects if o.type == 'MESH' and not o.name.endswith(' • air')]
fixed = [(o, bounds(o)) for o in meshes
         if not o.name.removeprefix('MaxOnly_').startswith(('T1.', 'T2.', 'T3.', 'T4.', 'T5.'))]
trees = {}
tested = 0
for obj in meshes:
    if obj.name.endswith(' | silhouette') and obj.name.removeprefix('MaxOnly_').startswith(('T1.', 'T2.', 'T3.', 'T5.')):
        moving = world_tree(obj)
        box = bounds(obj)
        intersections = []
        for body, other in fixed:
            if not intersects(box, other):
                continue
            if body.name not in trees:
                trees[body.name] = world_tree(body)
            if moving.overlap(trees[body.name]):
                intersections.append(body.name)
        expect(not intersections, ('Overlap', obj.name, intersections))
        tested += 1
expect(tested==21,('count',tested))
print('Checked silhouettes against buildings',tested)
if problems:
    raise AssertionError('\n'.join(map(str, problems)))
print('Layout OK')
