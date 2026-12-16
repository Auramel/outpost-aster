"""Geometric checks for the joined outworks and both wall flights, in metres."""
import json
from math import ceil
from pathlib import Path
import sys
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

root = Path(__file__).resolve().parent
sys.path.insert(0, str(root))
import skirts

flights = json.loads((root / 'flights.json').read_text(encoding='utf-8'))
assert len(flights) == 2
graph = bpy.context.evaluated_depsgraph_get()
objects = [ob.evaluated_get(graph) for ob in bpy.context.scene.objects
           if ob.type == 'MESH' and not ob.hide_render and not ob.name.endswith(' • air')]


def tree(selected):
    """Use evaluated meshes so bevels, trim, and treads count as seen in Blender."""
    points, faces = [], []
    for ob in selected:
        offset = len(points)
        mesh = ob.data
        matrix = ob.matrix_world
        points.extend(matrix @ v.co for v in mesh.vertices)
        faces.extend(tuple(offset + i for i in p.vertices) for p in mesh.polygons)
    assert faces, 'No geometry selected'
    return BVHTree.FromPolygons(points, faces)


def enters_corridor(ob):
    corners = [ob.matrix_world @ Vector(p) for p in ob.bound_box]
    (x0, x1), (y0, y1), (z0, z1) = [(min(a), max(a)) for a in zip(*corners)]
    return any(x0 <= f['x'] + 1.4 and x1 >= f['x'] - 1.4 and
               y0 <= f['top'] + 2.4 and y1 >= f['bottom'] - 2.0 and
               z0 <= f['z'] + 2.4 and z1 >= f['base'] - .3 for f in flights)


def check_joints():
    panels = tree(ob for ob in objects if ob.name.startswith('Outwork_'))
    # Only structural cores count as an abutment. A rail, lamp, decorative
    # brace, or turret spanning a gap cannot pass the check.
    core = tree(ob for ob in objects if (ob.name.endswith(' | body') and
                ob.name.startswith(('West •', 'East •'))) or
                ob.name.startswith(('Rock • West escarpment', 'Rock • Eastern shoulder',
                                    'MainLine_04', 'Wedge •', 'Bored transit •', 'Breakwater •')))
    bays = list(skirts.bays())
    assert len(bays) == 6 and (bays[0][1], bays[2][2], bays[3][1], bays[5][2]) == (-82., -14.08, -1.92, 83.)
    for j in (0, 1, 3, 4):
        assert bays[j][2] == bays[j+1][1], ('Missing bay connection', j)
    section_z = 4.68
    lines, tests = 0, 0
    worst = (float('inf'), None)
    for k, lo, hi, y0, slope in bays:
        n = ceil((hi-lo)/.04)
        samples = [lo+(hi-lo)*i/n for i in range(1, n)] + [lo+.001, hi-.001]
        # Include the inner wedge joints at each bend of the high wall.
        for joint, _ in skirts.mating_edges(int(k >= 3)):
            if lo < joint < hi:
                samples.extend((joint-.001, joint, joint+.001))
        if k in (0, 1, 3, 4):
            samples.append(hi)  # On the joint as well as either side.
        for x in samples:
            lines += 1
            y = y0 + (x-lo)*slope
            limit = core.ray_cast((x, -65., section_z), (0, 1, 0), 80.)[0]
            rear = panels.ray_cast((x, 15., section_z), (0, -1, 0), 80.)[0]
            assert limit is not None and rear is not None, ('Missing wall or backing', k, x, limit, rear)
            # Even a sub-grid gap at the rear edge is visible to this ray pair.
            overlap = rear.y - limit.y
            assert overlap >= -.001, ('Gap behind low wall', k, x, rear.y, limit.y)
            if overlap < worst[0]:
                worst = (overlap, x)
            distance = max(0., limit.y - y)
            count = max(1, ceil(distance/.04))
            for i in range(count):
                u = y + distance*i/count
                hit = panels.ray_cast((x, u, 4.82), (0, 0, -1), .141)[0]
                assert hit is not None and hit.z >= section_z-1e-4, ('Missing deck', k, x, u, hit)
                tests += 1
    print('Both wings', lines, 'cross sections,', tests, 'floor probes, least backing overlap', worst)


def check_flights():
    space = tree(ob for ob in objects if enters_corridor(ob))
    for f in flights:
        top, bottom, high, low = (f[k] for k in ('top', 'bottom', 'z', 'base'))
        count = f['steps']
        run, rise = (top-bottom)/count, (high-low)/count
        assert run > .25 and 0 < rise <= .19 and f['width'] >= 2.44
        largest_error, highest_riser = 0., 0.
        for dx in (-1.22, -.61, 0., .61, 1.22):
            x = f['x']+dx

            def check(y):
                t = max(0., min(1., (top-y)/(top-bottom)))
                expected = high+(low-high)*t
                hit = space.ray_cast((x, y, expected+.26), (0, 0, -1), .47)[0]
                assert hit is not None and abs(hit.z-expected) <= .19, ('Floor error', x, y, expected, hit)
                above = space.ray_cast((x, y, hit.z+.003), (0, 0, 1), 2.097)[0]
                assert above is None, ('Obstruction above stair', x, y, hit.z, above)
                return hit.z, abs(hit.z-expected)

            # Tread centres give actual riser heights without sampling a nosing.
            levels = [check(top+.10)[0]]
            levels.extend(check(top-(i+.5)*run)[0] for i in range(count))
            levels.append(check(bottom-.10)[0])
            deltas = [a-b for a, b in zip(levels, levels[1:])]
            risers = [d for d in deltas if d > .08]
            assert len(risers) == count and min(deltas) > -.04, ('Riser sequence', x, deltas)
            assert all(abs(d-rise) < .035 for d in risers), ('Riser height', x, risers)
            highest_riser = max(highest_riser, max(risers))
            # Include both landings and the full usable width of the preview.
            length = top+2.25 - (bottom-1.90)
            n = ceil(length/.018)
            for i in range(n+1):
                _, error = check(top+2.25 - length*i/n)
                largest_error = max(largest_error, error)
        print('Flight', f['x'], count, 'steps, max riser', round(highest_riser, 4),
              'max surface deviation', round(largest_error, 4), 'clearance >= 2.10')


check_joints()
check_flights()
