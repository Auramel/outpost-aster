"""Rebuild and check all supports and views without a second copy of the full valley."""
import json
import math
from pathlib import Path
import sys
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

source = Path(__file__).resolve().parent
sys.path.insert(0, str(source))
from main import setup, views

setup()
bpy.context.view_layer.update()
assert len(views) == 26 and views[0][0] == 'Долина' and views[9][0] == 'Каньон'
mounts = json.loads((source / 'mounts.json').read_text())
assert [len(mounts[str(k)]) for k in range(1, 6)] == [6, 3, 6, 6, 6]
probes = {}
for kind, pts in mounts.items():
    radius = [0, .92, 1.04, .79, 1.2, 1.55][int(kind)] * 1.72
    for i, (x, y, z, _) in enumerate(pts, 1):
        for j in range(13):
            r = radius if j < 12 else 0
            point = Vector((x + r * math.cos(j*math.pi/6), y + r * math.sin(j*math.pi/6), z + .066))
            probes[kind, i, j] = point

cameras = [(title, Vector(p), (Vector(q)-Vector(p)).normalized()) for title, p, q, _ in views]
support = {key: (5., None) for key in probes}
nearest = {title: math.inf for title, _, _ in cameras}
aim = {title: (math.inf, 'background') for title, _, _ in cameras}
vertices = faces = 0
for ob in bpy.context.scene.objects:
    if ob.type != 'MESH' or ob.name.startswith(('MaxOnly_', 'T1.', 'T2.', 'T3.', 'T4.', 'T5.')):
        continue
    mesh = ob.data
    vertices += len(mesh.vertices)
    faces += len(mesh.polygons)
    # Stream one mesh at a time. Preserve raw polygon geometry and world transforms.
    tree = BVHTree.FromPolygons([ob.matrix_world @ v.co for v in mesh.vertices],
                                [tuple(p.vertices) for p in mesh.polygons])
    for key, point in probes.items():
        d = tree.ray_cast(point, (0, 0, -1), support[key][0])[3]
        if d is not None:
            support[key] = (d, ob.name)
    for title, eye, direction in cameras:
        distance = tree.find_nearest(eye)[3]
        if distance is not None:
            nearest[title] = min(distance, nearest[title])
        d = tree.ray_cast(eye, direction)[3]
        if d is not None and d < aim[title][0]:
            aim[title] = (d, ob.name)
    del tree

for kind, pts in mounts.items():
    for i in range(1, len(pts) + 1):
        samples = [support[kind, i, j] for j in range(13)]
        ds = [round(d, 3) for d, _ in samples]
        assert max(ds) < .128, (kind, i, ds)
        print('plinth', kind, i, 'coverage 13/13', min(ds), max(ds), {name for _, name in samples})
for title, distance in nearest.items():
    assert .2 < distance < math.inf, (title, distance)
    print(title, 'clearance', round(distance, 2), 'aim', aim[title][1], aim[title][0])
print('totals', vertices, faces, len(bpy.context.scene.objects))
