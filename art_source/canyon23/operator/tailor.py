"""Blender adapter for the KZ-05 pattern. Uses packed Aster materials and Surface UV."""
from math import atan2, tau

import bpy
import bmesh
import numpy as np

from barkhan import draft
from fitting import arm_point, cap, deltoid, elbow, kneecap, smooth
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

    # Wind-blown streaks and small broken chips sit on independent fields.
    # Preserve the sandy ground between the larger umber and khaki lobes.
    def island(u, v, n):
        out = np.zeros_like(u)
        for k in range(10):
            a, b = rng.integers(-n, n+1, 2)
            out += np.sin(a*u+b*v+rng.random()*tau)
        return out*.45
    u, v = x+.15*field(3), y+.11*field(4)
    torn = .13*field(15)+.07*field(38)+.042*field(87)
    band = island(u,v,4)+torn
    patch = island(x+.08*band,y+.035*band,6)+torn
    trail = island(x,y+.075*field(6),9)+.21*field(22)+.04*field(80)
    dye = np.zeros((n,n,3), dtype='f')
    dye[:] = [158,132,95]
    dye[band<-.44] = [121,101,70]
    dye[(patch>.20)&(band>-.47)] = [177,151,108]
    dye[(patch<-.35)&(band<.76)] = [121,116,76]
    dye[(patch<-.94)&(band<.55)] = [92,86,57]
    dye[(trail+patch*.25>1.16)&(band<.45)] = [91,63,46]
    dye[(trail-.55*band< -1.32)] = [196,174,136]
    dye[(trail+.29*patch>1.96)] = [63,48,38]
    dye += (5.8*field(3)+3.6*field(7)+1.9*field(29))[:,:,None]
    # Dust on high threads, deeper brown on the shadowed yarns.
    dye *= np.array([.88,.907,.94], dtype='f')
    dye[trail+field(13)*.11>1.92] *= .79
    weave = .106*np.sin(270*x)*np.sin(246*y)+.034*np.sin(129*(x+y))
    weave += .033*field(42)+.04*rng.normal(size=x.shape)
    # One tiled thread normal across garment, webbing and knee cushions.
    height = weave-.075*(np.cos(21*x)**18+np.cos(21*y)**18)
    dy, dx = [(np.roll(height,1,k)-np.roll(height,-1,k))*.78 for k in (0,1)]
    vector = np.stack((dx,dy,np.ones_like(dx)),axis=2)
    normal = np.ones((n,n,4),dtype='f')
    normal[:,:,:3] = .5+.5*vector/np.linalg.norm(vector,axis=2,keepdims=True)
    thread = bpy.data.images.new('Aster ripstop',width=n,height=n,alpha=False)
    thread.colorspace_settings.name = 'Non-Color'
    thread.pixels.foreach_set(normal.ravel())
    thread.update()
    thread.file_format = 'PNG'
    thread.pack()
    for name, tint in [('fatigue', dye), ('khaki', [143, 117, 82]), ('web', [100, 79, 56])]:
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
    bs.inputs['Base Color'].default_value = (.006, .008, .009, 1.)
    bs.inputs['Metallic'].default_value = .19
    bs.inputs['Roughness'].default_value = .23
    bs.inputs['Alpha'].default_value = 1.


def replace(section, label, center):
    # Discard the whole previous torso, including its backpack and harness,
    # and both old hip bags. Keep the pelvic belt and soles.
    if section in ('Helmet', 'Cuirass'):
        return True
    if section != 'Lower body':
        return False
    if label in ('Cargo pouch', 'Pouch bellows', 'Pouch flap', 'Retainer', 'Loop',
                 'Rear guard', 'Rear guard pad', 'Guard catch', 'Pelvic guard',
                 'Guard backing', 'Pelvic panel', 'Latch recess', 'Latch'):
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
                loop.uv *= .14/.43
    elif any(key in label for key in ('French seam', 'Compression pleat', 'Glove | guard')):
        obj.data.materials[0] = bpy.data.materials['khaki']


def skin_cloth(obj, fit):
    # The loose jacket bridges pelvis and chest under the single-piece carrier.
    # Lift the strap over each clavicle while its buckle stays on the plate.
    groups = {g.name: g for g in obj.vertex_groups}
    for v in obj.data.vertices:
        x, y, z = v.co
        side = 'R' if x > 0 else 'L'
        shoulder = 'Clavicle'+side
        if fit == 'shirt':
            hem = 1.-smooth(1.047, 1.147, z)
            thorax = smooth(1.144, 1.251, z)
            chest = smooth(1.222, 1.347, z)
            neck = smooth(1.535, 1.602, z)*.9
            clavicle = smooth(1.414, 1.555, z)*smooth(.085, .234, abs(x))*.88*(1.-neck)
            weights = {'Pelvis':hem, 'Spine':(1.-hem)*(1.-thorax),
                       'Thorax':(1.-hem)*(thorax-chest), 'Chest':chest-neck-clavicle,
                       shoulder:clavicle, 'Neck':neck}
        elif fit == 'suspension':
            # Fix the top of the pouch to the carrier. The bottom sits over
            # the belt as the operator twists or folds at the waist.
            load = 1.-smooth(1.127, 1.219, z)
            weights = {'Chest':1.-load, 'Thorax':load*.70, 'Spine':load*.30}
        elif fit == 'cap':
            inner, blade, outer = cap(x, y, z)
            weights = {shoulder:inner, 'Scapula'+side:blade, 'Upper'+side:outer}
        elif fit == 'cuff':
            lip = .23*(1.-smooth(.997, 1.021, z))
            weights = {'Lower'+side:1.-lip, 'Hand'+side:lip}
        elif fit == 'straps':
            lift = .63*smooth(1.495, 1.578, z)
            weights = {'Chest':1.-lift, shoulder:lift}
        elif fit == 'collar':
            # Ease the neck into the high rear fold of the padded collar.
            neck = .28*smooth(1.532, 1.615, z)
            weights = {'Chest':1.-neck, 'Neck':neck}
        else:
            assert fit == 'hood'
            nod = smooth(1.582, 1.614, z)
            turn = smooth(1.608, 1.648, z)
            weights = {'Neck':1.-nod, 'Atlas':nod-turn, 'Head':turn}
        for key, amount in weights.items():
            if amount > 0.:
                if key not in groups:
                    groups[key] = obj.vertex_groups.new(name=key)
                groups[key].add([v.index], amount, 'REPLACE')


def flex_sole(obj, sign):
    # Insert deformation loops through the long faces of the original boot.
    # Preserve Surface UV and the bevels, including on the tread sidewalls.
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    for d in (.110, .130, .150):
        bmesh.ops.bisect_plane(bm, geom=[*bm.verts, *bm.edges, *bm.faces],
                               dist=.000005, plane_co=(sign*(.182+.19*d), .982*d, 0),
                               plane_no=(.19*sign,.982,0))
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def skin_limbs(parts):
    # Share a weight field across the joined panels, piping and embroidery.
    for obj in parts:
        if obj.name not in ('Arms','LeftSleeve','Lowerbody'):
            continue
        def split(source, target, profile):
            group = obj.vertex_groups[source]
            other = obj.vertex_groups.get(target) or obj.vertex_groups.new(name=target)
            for vertex in obj.data.vertices:
                for influence in vertex.groups:
                    if influence.group != group.index:
                        continue
                    ratio = profile(*vertex.co)
                    weight = influence.weight
                    if ratio > 0.:
                        if ratio >= 1.:
                            group.remove([vertex.index])
                        else:
                            influence.weight = weight*(1.-ratio)
                        # Both sides of the elbow contribute to one helper.
                        other.add([vertex.index], weight*ratio, 'ADD')
                    break
        if obj.name == 'Lowerbody':
            for suffix, sign in [('L',-1), ('R',1)]:
                def toe(x, y, z):
                    # The 130 mm line cuts both boots across the ball. Broaden
                    # the turn into a crease above the sole at the instep.
                    half = .019+.021*smooth(.018, .095, z)
                    return smooth(.130-half, .130+half, .19*(sign*x-.182)+.982*y)
                split('Foot'+suffix, 'Toe'+suffix, toe)
        else:
            side = 'L' if obj.name == 'LeftSleeve' else 'R'
            split('Lower'+side, 'ForearmRoll'+side,
                  lambda x,y,z: 1.-smooth(1.055, 1.238, z))
            split('Lower'+side, 'Elbow'+side, elbow)
            split('Upper'+side, 'Elbow'+side, elbow)
            split('Upper'+side, 'Clavicle'+side,
                  lambda x,y,z: smooth(1.407, 1.569, z)*(.86-.79*smooth(.218, .354, abs(x))))
            split('Upper'+side, 'Scapula'+side, deltoid)
            # Original sleeve, hand, cuff and every knuckle move together.
            sign = 1 if side == 'R' else -1
            for v in obj.data.vertices:
                v.co = arm_point(v.co, sign)
            obj.data.update()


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
            repeat = .43 if mat == 'fatigue' else .24 if mat in ('khaki', 'web') else .32
            for loop in face.loops:
                p = loop.vert.co
                if pattern.group == 'Helmet' and mat == 'fatigue':
                    # Wrap the same printed camo continuously around the nape.
                    loop[uv].uv = atan2(p.x, .005-p.y)*.105/.32, p.z/.32
                else:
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
        if fit in ('shirt', 'straps', 'collar', 'hood', 'suspension', 'cap', 'cuff'):
            skin_cloth(obj, fit)
        elif fit == 'trouser':
            side = pattern.joint[-1]
            foot = obj.vertex_groups.new(name='Foot'+side)
            thigh = obj.vertex_groups.new(name='Thigh'+side)
            pelvis = obj.vertex_groups.new(name='Pelvis')
            cup = obj.vertex_groups.new(name='Patella'+side)
            for vertex in mesh.vertices:
                z = vertex.co.z
                for a,b,hinge,span in ((foot,main,.166,.092), (main,thigh,.578,.178),
                                       (thigh,pelvis,.967,.161)):
                    if z <= hinge+span/2 or b == pelvis:
                        t = max(0.,min(1.,.5+(z-hinge)/span))
                        t = t*t*(3.-2.*t)
                        support = kneecap(vertex.co.y,z) if hinge == .578 else 0.
                        if support > 0.: cup.add([vertex.index],support,'REPLACE')
                        if t<1: a.add([vertex.index],(1.-t)*(1.-support),'REPLACE')
                        if t>0: b.add([vertex.index],t*(1.-support),'REPLACE')
                        break
        elif fit == 'patella':
            side = pattern.joint[-1]
            thigh = obj.vertex_groups.new(name='Thigh'+side)
            cup = obj.vertex_groups.new(name='Patella'+side)
            for vertex in mesh.vertices:
                # The outer foam bridges the rigid cup and the leg straps.
                d = vertex.co.z-.578
                flex = .48*smooth(.042,.095,abs(d))
                cup.add([vertex.index],1.-flex,'REPLACE')
                if flex > 0.:
                    (thigh if d > 0. else main).add([vertex.index],flex,'REPLACE')
        elif pattern.group == 'Lowerbody' and pattern.joint.startswith('Thigh'):
            belt = obj.vertex_groups.new(name='Pelvis')
            for vertex in mesh.vertices:
                z = vertex.co.z
                t = (z-.956)/.06
                t = min(max(t, 0), 1)
                t = t*t*(3-2*t)
                if t < 1:
                    main.add([vertex.index], 1-t, 'REPLACE')
                if t > 0:
                    belt.add([vertex.index], t, 'REPLACE')
        else:
            main.add(list(range(len(mesh.vertices))), 1, 'REPLACE')
        if pattern.group == 'Cuirass' and pattern.joint.startswith(('Upper','Scapula')):
            # Shoulder panels live in the third-person chest mesh.
            sign = 1 if pattern.joint.endswith('R') else -1
            for v in mesh.vertices:
                v.co = arm_point(v.co, sign)
            mesh.update()
        parts[pattern.group].append(obj)


def check_rig(parts, rig):
    expected = {'Helmet', 'Cuirass', 'Lowerbody', 'Arms', 'LeftSleeve'}
    names = {p.name for p in parts}
    assert names == expected, names ^ expected
    bones = set(rig.data.bones.keys())
    assert len(bones) == 59
    weighted = set()
    for part in parts:
        assert part.data.polygons and part.data.uv_layers.active
        for group in part.vertex_groups:
            assert group.name in bones, (part.name, group.name)
        for v in part.data.vertices:
            weighted.update(part.vertex_groups[g.group].name for g in v.groups if g.weight > .01)
            assert 0 < len(v.groups) <= 4 and abs(sum(g.weight for g in v.groups)-1) < .001, part.name
    assert bones == weighted, bones ^ weighted
    assert all(v.co.y > -.18 for p in parts if p.name == 'Cuirass'
               for v in p.data.vertices)
