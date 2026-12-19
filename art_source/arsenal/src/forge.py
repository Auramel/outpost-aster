"""Small modeling toolkit for the operator's equipment. Use within Blender."""
import math
from math import sin, cos, pi
import bpy
import bmesh
from mathutils import Vector, Matrix

_originals = {}
_sets = {}
_collection = None


def start(source):
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    for obj in list(bpy.context.scene.objects):
        if obj.type != 'MESH':
            continue
        _originals[obj.name] = obj
        _sets.setdefault(obj.users_collection[0].name.split()[0], []).append(obj.name)
        obj.name = 'Base.' + obj.name
        for c in list(obj.users_collection):
            c.objects.unlink(obj)
    for name, color, metal, rough, emit in [
        ('Ice', (.036, .37, .60), .51, .33, 0),
    ]:
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        mat.diffuse_color = (*color, 1.)
        p = mat.node_tree.nodes.get('Principled BSDF')
        p.inputs['Base Color'].default_value = mat.diffuse_color
        p.inputs['Metallic'].default_value = metal
        p.inputs['Roughness'].default_value = rough
        p.inputs['Emission Color'].default_value = mat.diffuse_color
        p.inputs['Emission Strength'].default_value = emit
    group('Body')


def group(name):
    global _collection
    if name not in bpy.data.collections:
        bpy.context.scene.collection.children.link(bpy.data.collections.new(name))
    _collection = bpy.data.collections[name]


def reuse(name, offset=(0, 0, 0), scale=(1, 1, 1)):
    if not isinstance(name, str):
        return [reuse(k, offset, scale) for k in name]
    src = _originals[name]
    obj = src.copy()
    obj.data = src.data.copy()
    obj.name = name
    _collection.objects.link(obj)
    obj.matrix_world = Matrix.Translation(Vector(offset)) @ Matrix.Diagonal((*scale, 1)) @ src.matrix_world
    return obj


def reuse_set(collection, offset=(0, 0, 0), scale=(1, 1, 1)):
    return reuse(_sets[collection], offset, scale)


def mesh(name, verts, faces, mat, b=0):
    data = bpy.data.meshes.new(name)
    data.from_pydata(verts, [], faces)
    bm = bmesh.new()
    bm.from_mesh(data)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    for e in bm.edges:
        e.smooth = e.calc_face_angle(0) < .51
    for f in bm.faces:
        f.smooth = True
    bm.to_mesh(data)
    bm.free()
    data.update()
    obj = bpy.data.objects.new(name, data)
    _collection.objects.link(obj)
    data.materials.append(bpy.data.materials[mat])
    if b > 0:
        edge = bpy.data.materials.get(mat+' Edge')
        if not edge and mat == 'Ice':
            edge = bpy.data.materials['Shield Edge']
        mod = obj.modifiers.new('Machined edges', 'BEVEL')
        mod.width = b
        mod.segments = 3 if b > .016 else 2
        mod.angle_limit = .51
        mod.harden_normals = True
        mod.use_clamp_overlap = True
        if edge:
            data.materials.append(edge)
            mod.material = 1
        wn = obj.modifiers.new('Face normals', 'WEIGHTED_NORMAL')
        wn.keep_sharp = True
    return obj


def panel(name, points, y, depth, mat, b=.012):
    n = len(points)
    verts = [(x, y+s*depth/2, z) for s in (-1, 1) for x,z in points]
    faces = [list(range(n)), list(range(n, 2*n))]
    faces += [(i, (i+1)%n, (i+1)%n+n, i+n) for i in range(n)]
    return mesh(name, verts, faces, mat, b)


def box(name, center, size, mat, b=.012):
    x,y,z = center
    a,d,h = (abs(k)*.5 for k in size)
    return panel(name, [(x-a,z-h),(x+a,z-h),(x+a,z+h),(x-a,z+h)], y, 2*d, mat, b)


def lathe(name, profile, mat, axis='X', center=(0,0,0), b=.006, n=40, closed=False):
    a = 'XYZ'.index(axis)
    order = [(i-a)%3 for i in range(3)]
    vertices, faces, rings = [], [], []
    for t,r in profile:
        ring = []
        for i in range(n if r else 1):
            p = (t, r*cos(2*pi*i/n), r*sin(2*pi*i/n))
            ring.append(len(vertices))
            vertices.append(tuple(p[k]+v for k,v in zip(order,center)))
        rings.append(ring)
    if closed:
        rings.append(rings[0])
    else:
        faces.extend(r for r in [rings[0],rings[-1]] if len(r)>1)
    for a0,a1 in zip(rings,rings[1:]):
        for i in range(n):
            faces.append(list(dict.fromkeys(r[j%len(r)] for r,j in
                                             [(a0,i),(a0,i+1),(a1,i+1),(a1,i)])))
    return mesh(name, vertices, faces, mat, b)


def cyl(name, center, r, length, mat, axis='X', b=.008, n=32):
    return lathe(name, [(-length/2,r),(length/2,r)], mat, axis, center, b, n)


def rod(name, p1, p2, r, mat, b=.006, n=24):
    start, end = Vector(p1), Vector(p2)
    delta = end - start
    obj = cyl(name,(0,0,0),r,delta.length,mat,'Z',b,n)
    obj.data.transform(Matrix.Translation((start+end)/2) @ delta.to_track_quat('Z','Y').to_matrix().to_4x4())
    return obj


def bolt(x, y, z, r=.05):
    s = r if y>=0 else -r
    for m,outer,half,t,segments in [('Gaps',1,.15,.02,20),('Patina',.85,.13,.11,20),
                                     ('Anodized',.66,.08,.2,16),('Gaps',.34,.04,.26,6)]:
        obj = cyl('Captive fastener',(x,y+t*s,z),outer*r,2*half*r,m,'Y',r*.045,segments)
    return obj


def logo(x, y, z, size=.16):
    s = 1 if y>=0 else -1
    for i in range(3):
        t = i*2*pi/3
        points = [(x+size*(u*cos(t)-v*sin(t)),z+size*(u*sin(t)+v*cos(t)))
                  for u,v in [(0,.06),(-.097,.164),(0,.57),(.097,.164)]]
        obj = panel('Aster',points,y+s*.0006,.002,'Paint',.00026)
    return obj


def label(text, x, y, z, height=.08, mat='Paint'):
    curve = bpy.data.curves.new('Stencil','FONT')
    curve.body, curve.align_x, curve.align_y = text, 'CENTER','CENTER'
    curve.size,curve.space_character = 1.36*height,1.11
    curve.resolution_u = 4
    curve.extrude = .00055
    tmp = bpy.data.objects.new('Lettering',curve)
    _collection.objects.link(tmp)
    dg = bpy.context.evaluated_depsgraph_get()
    data = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
    bpy.data.objects.remove(tmp,do_unlink=True)
    s = 1 if y>=0 else -1
    data.transform(Matrix.Translation((x,y+.0006*s,z)) @ Matrix.Rotation(pi if s==1 else 0,4,'Z') @ Matrix.Rotation(pi/2,4,'X'))
    obj = bpy.data.objects.new(text,data)
    data.materials.append(bpy.data.materials[mat])
    _collection.objects.link(obj)
    return obj
