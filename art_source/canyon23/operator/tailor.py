"""Blender adapter for the KZ-05 pattern. Uses packed Aster materials and Surface UV."""
from math import tau

import bpy
import bmesh
import numpy as np

from barkhan import draft
from uniform import replace_lower


def fabrics():
    # A periodic arid camouflage in the Aster palette. Coarse sand and umber
    # islands, frayed boundaries, diagonal ripstop and bleached thread tips.
    n = 1024
    y, x = np.mgrid[:n, :n].astype('f') * (tau/n)
    rng = np.random.default_rng(5205)

    def field(scale):
        wave = np.zeros_like(x)
        for k in range(8):
            a, b = rng.integers(-scale, scale+1, 2)
            wave += np.sin(a*x+b*y+rng.random()*tau)
        return wave*.5

    pattern = field(4)+.56*field(9)+.25*field(19)+.13*field(42)+.08*field(96)
    weave = .10*np.sin(270*x)*np.sin(246*y)+.035*np.sin(129*(x+y))
    weave += .055*field(42)+.045*rng.normal(size=x.shape)
    palette = np.array([[116, 87, 60], [160, 124, 84], [191, 157, 111],
                        [211, 183, 142], [142, 113, 81]], dtype='f')
    dye = palette[np.digitize(pattern, [-1.57, -.52, .66, 1.49])]
    # One tiled thread normal across garment, webbing and knee cushions.
    height = weave-.075*(np.cos(21*x)**18+np.cos(21*y)**18)
    dy, dx = [(np.roll(height,1,k)-np.roll(height,-1,k))*.58 for k in (0,1)]
    vector = np.stack((dx,dy,np.ones_like(dx)),axis=2)
    normal = np.ones((n,n,4),dtype='f')
    normal[:,:,:3] = .5+.5*vector/np.linalg.norm(vector,axis=2,keepdims=True)
    thread = bpy.data.images.new('Aster ripstop',width=n,height=n,alpha=False)
    thread.colorspace_settings.name = 'Non-Color'
    thread.pixels.foreach_set(normal.ravel())
    thread.update()
    thread.file_format = 'PNG'
    thread.pack()
    for name, tint in [('fatigue', dye), ('khaki', [176, 142, 99]), ('web', [122, 96, 68])]:
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        tree = mat.node_tree
        bs = tree.nodes.get('Principled BSDF')
        bs.inputs['Roughness'].default_value = {'web':.71,'khaki':.79,'fatigue':.86}[name]
        detail = tree.nodes.new('ShaderNodeTexImage')
        detail.image = thread
        detail.location = -790,-160
        bump = tree.nodes.new('ShaderNodeNormalMap')
        bump.location = -470,-160
        tree.links.new(detail.outputs['Color'],bump.inputs['Color'])
        tree.links.new(bump.outputs['Normal'],bs.inputs['Normal'])
        tex = tree.nodes.new('ShaderNodeTexImage')
        tex.location = -500,200
        image = bpy.data.images.new('Aster '+name, width=n, height=n, alpha=False)
        image.colorspace_settings.name = 'sRGB'
        data = np.ones((n, n, 4), dtype='f')
        data[:, :, :3] = np.clip((1+weave[:, :, None])*tint/255., 0, 1)
        image.pixels.foreach_set(data.ravel())
        image.update()
        image.file_format = 'PNG'
        image.pack()
        tex.image = image
        tree.links.new(tex.outputs['Color'], bs.inputs['Base Color'])
    # An opaque smoked polycarbonate surface. Eyes are never rendered.
    smoke = bpy.data.materials.new('smoke')
    smoke.use_nodes = True
    bs = smoke.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value = (.013, .018, .020, 1.)
    bs.inputs['Metallic'].default_value = .19
    bs.inputs['Roughness'].default_value = .32
    bs.inputs['Alpha'].default_value = 1.


def replace(section, label, center):
    # Discard the whole previous torso, including its backpack and harness,
    # and both old hip bags. Keep the pelvic belt, soles and medical rails.
    if section in ('Helmet', 'Cuirass'):
        return True
    if section != 'Lower body':
        return False
    if label in ('Cargo pouch', 'Pouch bellows', 'Pouch flap', 'Retainer', 'Loop'):
        return True
    return replace_lower(label, center)


def uniform(obj, label):
    # Dress the original articulated sleeves and trousers in the same cloth.
    if not obj.data.materials:
        return
    if any(key in label for key in ('sleeves', 'Pauldron | shell', 'Ballistic weave',
                                    'Jacket hem', 'Rear pocket', 'Bicep | pad')):
        obj.data.materials[0] = bpy.data.materials['fatigue']
        # The original weave was projected with one 14 cm repeat.
        for layer in obj.data.uv_layers:
            for loop in layer.data:
                loop.uv *= .14/.36
    elif any(key in label for key in ('French seam', 'Compression pleat', 'Glove | guard')):
        obj.data.materials[0] = bpy.data.materials['khaki']


def assemble(parts):
    for pattern in draft():
        bm = bmesh.new()
        materials = []
        for mat, pos, triangles, soft in pattern.islands:
            if mat not in materials:
                materials.append(mat)
            index = materials.index(mat)
            points = [bm.verts.new((x*.001, y*.001, z*.001)) for x, y, z in pos]
            for loop in triangles:
                face = bm.faces.new([points[k] for k in loop])
                face.material_index = index
                face.smooth = soft
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.normal_update()
        uv = bm.loops.layers.uv.new('Surface')
        for face in bm.faces:
            mat = materials[face.material_index]
            axis = max(range(3), key=lambda k: abs(face.normal[k]))
            a, b = ((1, 2), (0, 2), (0, 1))[axis]
            repeat = .36 if mat == 'fatigue' else .24 if mat in ('khaki', 'web') else .32
            for loop in face.loops:
                p = loop.vert.co
                loop[uv].uv = p[a]/repeat, p[b]/repeat
        mesh = bpy.data.meshes.new('Barkhan')
        for name in materials:
            mesh.materials.append(bpy.data.materials[name])
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        obj = bpy.data.objects.new('Barkhan', mesh)
        bpy.context.collection.objects.link(obj)
        main = obj.vertex_groups.new(name=pattern.joint)
        # Keep the jacket hem under the belt when the spine bends. Blend the
        # apron fasteners to the pelvis but allow the two leaves to split.
        fit = getattr(pattern, 'fit', None)
        if fit == 'trouser':
            side = pattern.joint[-1]
            foot = obj.vertex_groups.new(name='Foot'+side)
            thigh = obj.vertex_groups.new(name='Thigh'+side)
            pelvis = obj.vertex_groups.new(name='Pelvis')
            for vertex in mesh.vertices:
                z = vertex.co.z
                for a,b,hinge,span in ((foot,main,.166,.092), (main,thigh,.578,.178),
                                       (thigh,pelvis,.967,.161)):
                    if z <= hinge+span/2 or b == pelvis:
                        t = max(0.,min(1.,.5+(z-hinge)/span))
                        t = t*t*(3.-2.*t)
                        if t<1: a.add([vertex.index],1.-t,'REPLACE')
                        if t>0: b.add([vertex.index],t,'REPLACE')
                        break
        elif fit == 'patella':
            thigh = obj.vertex_groups.new(name='Thigh'+pattern.joint[-1])
            for vertex in mesh.vertices:
                # The cup rolls with the tibia and the fabric rim bends upwards.
                t = max(.13,min(.84,.34+(vertex.co.z-.578)*3.2))
                main.add([vertex.index],1.-t,'REPLACE')
                thigh.add([vertex.index],t,'REPLACE')
        elif pattern.group == 'Cuirass' or (pattern.group == 'Lowerbody' and pattern.joint.startswith('Thigh')):
            belt = obj.vertex_groups.new(name='Pelvis')
            for vertex in mesh.vertices:
                z = vertex.co.z
                t = (1.147-z)/.1 if pattern.group == 'Cuirass' else (z-.956)/.06
                t = min(max(t, 0), 1)
                t = t*t*(3-2*t)
                if t < 1:
                    main.add([vertex.index], 1-t, 'REPLACE')
                if t > 0:
                    belt.add([vertex.index], t, 'REPLACE')
        else:
            main.add(list(range(len(mesh.vertices))), 1, 'REPLACE')
        parts[pattern.group].append(obj)


def check_rig(parts, rig):
    expected = {'Helmet', 'Cuirass', 'Lowerbody', 'Arms', 'LeftSleeve', 'LeftGuard',
                'Balaclava', 'Seal', 'Thermal', 'WristSeal', 'ThighGuard'}
    expected.update(key+str(i) for key in ('Rank', 'Medical') for i in range(1, 6))
    names = {p.name for p in parts}
    assert names == expected, names ^ expected
    bones = set(rig.data.bones.keys())
    assert len(bones) == 43
    for part in parts:
        assert part.data.polygons and part.data.uv_layers.active
        for group in part.vertex_groups:
            assert group.name in bones, (part.name, group.name)
        for v in part.data.vertices:
            assert 0 < len(v.groups) <= 4 and abs(sum(g.weight for g in v.groups)-1) < .001, part.name
    assert all(v.co.y > -.18 for p in parts if p.name in ('Cuirass', 'Rank1', 'Rank2', 'Rank5')
               for v in p.data.vertices)
