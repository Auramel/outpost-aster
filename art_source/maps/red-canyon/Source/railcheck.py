"""Check the visual motion envelope of the six stylised T1 meshes in the maquette."""
import bpy, json
from pathlib import Path
from mathutils import Vector
from mathutils.bvhtree import BVHTree

root = Path(__file__).resolve().parent
graph = bpy.context.evaluated_depsgraph_get()
parapets = [ob.evaluated_get(graph) for ob in bpy.context.scene.objects if ob.name.startswith('Parapet_')]
assert len(parapets)==6
points,faces=[],[]
for rail in parapets:
    n=len(points)
    points.extend(rail.matrix_world @ v.co for v in rail.data.vertices)
    faces.extend(tuple(n+i for i in poly.vertices) for poly in rail.data.polygons)
highest=4.70+1.25
rail_tree=BVHTree.FromPolygons([Vector((p.x,p.y,4.7)) for p in points],faces)
anchors=json.loads((root/'mounts.json').read_text())['1']
assert len(anchors)==6
for k,(x,y,z,phi) in enumerate(anchors,1):
    label='T1.%02d | silhouette'%k
    ob=next(o for o in bpy.context.scene.objects if o.name.endswith(label))
    pivot=Vector((x,y,z))
    mesh=ob.evaluated_get(graph)
    pts=[mesh.matrix_world @ v.co for v in mesh.data.vertices]
    # Split the rail and figure at a common height. Only the upper ends protrude.
    # Convexity of a vertical cylinder guarantees that such faces remain
    # inside it throughout the entire half turn, including intermediate poses.
    low=[pts[i] for poly in mesh.data.polygons
         if min(pts[j].z for j in poly.vertices)<=highest
         for i in poly.vertices]
    radius=max((p-pivot).xy.length for p in low)
    nearest=rail_tree.find_nearest(pivot)[3]
    assert nearest>radius,(k,nearest,radius)
    print(label, 'continuous yaw clearance OK',round(nearest-radius,3))
    # The upper parts can extend farther. Check a second cylinder against
    # every parapet polygon that extends above the selected split plane.
    high_radius=max((p-pivot).xy.length for p in pts)
    raised=[face for face in faces if max(points[i].z for i in face)>=highest]
    projected=BVHTree.FromPolygons([Vector((p.x,p.y,z)) for p in points],raised)
    high_clearance=projected.find_nearest(pivot)[3]-high_radius
    outer=[p for p in pts if (p-pivot).xy.length>high_radius-.06]
    assert min(p.z for p in outer) > max(p.z for p in points), 'Top edge clips projected silhouette'
    print(label,'upper clearance',round(high_clearance,3))
    assert high_clearance>0
