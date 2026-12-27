"""KZ-05 gloves, drafted in millimetres from the wrist of the Sand armature.
Local X goes from index to little finger, Y out of the palm, Z down the fingers.
"""
from math import copysign, cos, sin, tau

import bpy
import bmesh
import numpy as np
from mathutils import Vector


# Name, metacarpal centre, length, radius, splay, relaxed closing distance.
DIGITS = (('Index', -34, 3, 95, 93, 11.6, -4, 6),
          ('Middle', -11, 1, 99, 101, 12, -1, 9),
          ('Ring', 12, 2, 96, 93, 11, 2, 13),
          ('Little', 33, 5, 89, 76, 9.9, 5, 16))
THUMB = [(-31, 9, 36), (-51, 32, 63), (-59, 49, 94)]
TWILL, HIDE, GRIP, RUBBER = range(4)


def world(p, side, offset):
    x, y, z = p
    return Vector((side*(offset+.351+.000665*x-.0007468*y),
                   .032-.0007468*x-.000665*y, 1.01-.001*z))


def finger_axis(digit, f):
    _, x, y, z, length, _, splay, bend = digit
    return Vector((x+f*splay, y+f*f*bend, z+length*f))


def articulate(bone, side, sign, offset):
    for digit in DIGITS:
        a, b, c, d = [world(finger_axis(digit, t), sign, offset) for t in (0, .43, .73, 1)]
        key = digit[0]+side
        bone(key, 'Hand'+side, a, b)
        bone('Pip'+key, key, b, c)
        bone('Tip'+key, 'Pip'+key, c, d)
    a, b, c = [world(p, sign, offset) for p in THUMB]
    bone('Thumb'+side, 'Hand'+side, a, b)
    bone('TipThumb'+side, 'Thumb'+side, b, c)


def material():
    # Four swatches on one atlas. Each covers 140 mm of glove in bind pose.
    # Same relief drives microscopic contact polish, roughness and normal map.
    n = 512
    y, x = np.mgrid[:n, :n].astype('f') * (tau/n)
    rng = np.random.default_rng(60852)
    maps = [np.ones((2*n, 2*n, 4), dtype='f') for _ in range(3)]

    def grain(freq):
        a = rng.integers(1, freq+1, 12)
        b = rng.integers(-freq, freq+1, 12)
        return sum(np.sin(x*i+y*j+rng.random()*tau) for i, j in zip(a, b))*.34

    for idx, (dye, rough) in enumerate([((139,110,77),.82), ((51,48,44),.62),
                                         ((41,39,36),.53), ((67,61,51),.72)]):
        dust = np.maximum(0, .55*grain(6)+.25*grain(24)+.18*grain(72)-.22)
        fleck = rng.normal(size=x.shape)
        if idx == TWILL:
            relief = .46*np.sin(115*x)*np.sin(123*y)+.26*np.sin(54*x+48*y)+.1*fleck
            relief -= .24*(np.cos(21*x)**18+np.cos(21*y)**18)
        elif idx == HIDE:
            relief = .19*grain(67)+.18*grain(137)+.08*fleck
            relief -= np.exp(-14*grain(35)**2)*.46
        elif idx == GRIP:
            relief = np.tanh(3*(np.cos(43*x+29*y)+np.cos(43*x-29*y)-.42))*.38+.06*fleck
        else:
            relief = .10*grain(45)+.16*fleck
        dy, dx = [(np.roll(relief, 1, k)-np.roll(relief, -1, k))*.42 for k in (0, 1)]
        norm = np.stack((dx, dy, np.ones_like(dx)), axis=2)
        zone = np.s_[idx//2*n:(idx//2+1)*n, idx%2*n:(idx%2+1)*n, :3]
        maps[0][zone] = ((1+.23*relief+.04*fleck)[:,:,None]*dye + dust[:,:,None]*[26,21,15])/255
        maps[1][zone] = norm/np.linalg.norm(norm, axis=2, keepdims=True)*.5+.5
        maps[2][zone] = np.stack((np.ones_like(x), rough+.08*dust-.16*relief, np.zeros_like(x)), axis=2)
    mat = bpy.data.materials.new('KZ-05 technical glove')
    mat.use_nodes = True
    tree = mat.node_tree
    bs = tree.nodes.get('Principled BSDF')
    for i, (name, data) in enumerate(zip(('Glove', 'GloveNormal', 'GloveORM'), maps)):
        img = bpy.data.images.new(name, width=2*n, height=2*n, alpha=False)
        img.colorspace_settings.name = 'Non-Color' if i else 'sRGB'
        img.pixels.foreach_set(np.clip(data, 0, 1).ravel())
        img.update()
        img.file_format = 'PNG'
        img.pack()
        node = tree.nodes.new('ShaderNodeTexImage')
        node.image = img
        node.location = -750, 350-400*i
        color = node.outputs['Color']
        if i == 0:
            tree.links.new(color, bs.inputs['Base Color'])
        elif i == 1:
            normal = tree.nodes.new('ShaderNodeNormalMap')
            normal.location = -420, -100
            tree.links.new(color, normal.inputs['Color'])
            tree.links.new(normal.outputs['Normal'], bs.inputs['Normal'])
        else:
            split = tree.nodes.new('ShaderNodeSeparateColor')
            split.location = -420, -460
            tree.links.new(color, split.inputs['Color'])
            tree.links.new(split.outputs['Green'], bs.inputs['Roughness'])
            tree.links.new(split.outputs['Blue'], bs.inputs['Metallic'])
    return mat


def power(v, exp):
    return copysign(abs(v)**exp, v)


def ring(x, y, z, a, b, exp=.82, steps=24):
    return [Vector((x+a*power(cos(t), exp), y+b*power(sin(t), exp), z))
            for t in (i*tau/steps for i in range(steps))]


def weights(p, joints):
    # Adjacent loops share influence over a band centered on each hinge.
    prev = 'Hand'
    for name, pos, feather in joints:
        t = (p.z-pos)/feather+.5
        if t <= 0:
            break
        if t < 1:
            t = t*t*(3-2*t)
            return {prev: 1-t, name: t}
        prev = name
    return {prev: 1}


class Pattern:
    def __init__(self):
        self.bm = bmesh.new()
        self.skin = self.bm.verts.layers.deform.new()
        self.groups = []
        self.bind = lambda p: {'Hand': 1.}

    def loft(self, rows, fabric):
        bm = self.bm
        last = None
        for row in rows:
            verts = [bm.verts.new(p) for p in row]
            for v in verts:
                for key, w in self.bind(v.co).items():
                    if key not in self.groups:
                        self.groups.append(key)
                    v[self.skin][self.groups.index(key)] = w
            if last:
                for j, v in enumerate(verts):
                    face = bm.faces.new([last[j-1], last[j], v, verts[j-1]])
                    face.material_index = fabric(j) if callable(fabric) else fabric
                    face.smooth = True
            else:
                bm.faces.new(verts[::-1]).material_index = fabric(0) if callable(fabric) else fabric
            last = verts
        bm.faces.new(last).material_index = fabric(0) if callable(fabric) else fabric

    def piping(self, points, radius, fabric):
        rows = []
        points = list(map(Vector, points))
        for i, p in enumerate(points):
            along = (points[min(i+1, len(points)-1)]-points[max(i-1, 0)]).normalized()
            a = along.cross(Vector((0, 1, 0))).normalized()
            b = along.cross(a)
            rows.append([p+radius*(a*cos(t)+b*sin(t)) for t in (j*tau/6 for j in range(6))])
        self.loft(rows, fabric)

    def patch(self, x, z, width, length, base, lift, fabric, slant=0, angle=0):
        # Curved bevel, asymmetric clipped corners and a convex contact bed.
        def contour(k, height):
            result = []
            for j in range(16):
                t = j*tau/16
                u = power(cos(t), .53)*width*k
                v = power(sin(t), .61)*length*k
                result.append((x+u+slant*v, base+angle*v+height, z+v))
            return result
        self.loft([contour(.9, -lift*.46), contour(1, lift*.45),
                   contour(.92,lift*.84), contour(.71,lift)], fabric)

    def finish(self, name, sign, offset, mat):
        bm = self.bm
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.normal_update()
        uv = bm.loops.layers.uv.new('Surface')
        for face in bm.faces:
            idx = face.material_index
            axis = max(range(3), key=lambda k: abs(face.normal[k]))
            a,b = ((1,2), (0,2), (0,1))[axis]
            center = face.calc_center_median()
            u,v = round(center[a]/100), round(center[b]/100)
            # Leave a gutter, even on the end faces spanning the palm.
            if any(abs(q.co[a]-u*100)>61 for q in face.verts):
                u = center[a]/100
            if any(abs(q.co[b]-v*100)>61 for q in face.verts):
                v = center[b]/100
            for loop in face.loops:
                p = loop.vert.co
                loop[uv].uv = (.25+idx%2*.5+(p[a]-u*100)/280,
                               .25+idx//2*.5+(p[b]-v*100)/280)
            face.material_index = 0
        for vert in bm.verts:
            vert.co = world(vert.co, sign, offset)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.normal_update()
        assert all(e.is_manifold for e in bm.edges)
        mesh = bpy.data.meshes.new(name)
        mesh.materials.append(mat)
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        for group in self.groups:
            obj.vertex_groups.new(name=group+('R' if sign > 0 else 'L'))
        return obj


def hand():
    glove = Pattern()
    # Sleeve overlap and knitted cuff. Allow the hand to pivot inside the cinch.
    def wrist(p):
        return weights(Vector((p.x,p.y,-p.z)), [('ForearmRoll',3,49)])
    glove.bind = wrist
    glove.loft([ring(0,0,z,a,b) for z,a,b in [
        (-47,30,29),(-40,37,35),(-28,39,35),(-20,37,32),(-14,38,33),
        (-7,39,32),(-2,37,32),(2,37,31),(6,36,31),(11,35,29),(18,36,29),
        (23,39,28),(29,40,28),(41,43,27),(53,44,25),(65,46,24),(76,46,22),
        (85,46,21),(91,45,19),(97,43,16),(101,40,12),(104,31,9)]],
        lambda j: HIDE if 0 < j <= 12 else TWILL)
    glove.loft([ring(0,0,z,a,b) for z,a,b in [
        (-9,37,32),(-7,42,36),(-5,43,37),(0,42,36),(5,42,35),
        (10,41,34),(14,41,34),(16,39,32),(17,36,28)]], RUBBER)
    glove.patch(-4, 5, 28, 10, -33, -4.4, HIDE, -.3)
    glove.patch(-11, 5, 15, 7, -37, -2.3, TWILL, -.28)
    for i in range(3):
        glove.patch(-19+i*7, 5, 1.25, 4.7, -39, -1.3, RUBBER, -.24)
    glove.bind = lambda p: {'Hand': 1.}
    # Cupped heel, thenar pad and a separate strip along the finger roots.
    glove.patch(21, 47, 17, 26, 22, 6, GRIP, .19, -.10)
    glove.patch(-16, 43, 20, 27, 24, 6, HIDE, -.31, -.09)
    glove.patch(-2, 80, 36, 10, 19, 5, GRIP, -.18, -.07)
    for side in (-1, 1):
        for j in (0, 1):
            glove.piping([(side*(19+j*3),-25,20),(side*(23+j*3),-23,35),
                          (side*(28+j*3),-20,49),(side*(33+j*3),-17,67),
                          (side*(34+j*3),-14,84)], .85 if j else 1.15,
                         TWILL if j else HIDE)
    # Tapered seams for the flexible back panel. Follow the actual
    # superellipse of each leather ring from the cuff to the knuckles.
    for side in (-1, 1):
        for inset, fabric in [(0, HIDE), (2.5, TWILL)]:
            run = []
            for z,a,b,x in [(18,36,29,21),(23,39,28,21),(29,40,28,20),
                            (41,43,27,17),(53,44,25,14),(65,46,24,10),
                            (76,46,22,6)]:
                u = x+inset
                y = -b*(1-(u/a)**(2/.82))**(.82/2)
                run.append((side*u,y-.18,z))
            glove.piping(run, 1.38 if not inset else .87, fabric)
    # Opposed thumb. A broad saddle convex on the inside, oblique nail bed
    # and grippy fingertip. Cross sections follow its oblique centreline.
    glove.bind = lambda p: weights(p, [('Thumb',36,32),('TipThumb',63,24)])
    rows = []
    seam = []
    for x,y,z,r in [(-24,4,19,10),(-27,6,25,17),(-31,9,36,22),(-37,17,45,20),
                     (-43,23,52,17),(-48,28,58,16),(-51,32,63,15.7),(-53,34,67,14),
                     (-54,36,70,14.4),(-55,39,76,13.3),(-57,44,84,12.6),
                     (-58,46,88,11),(-59,48,92,8),(-59,49,94,5),(-59,50,95,2)]:
        row = [Vector((x+u,y+v,z+.26*u-.44*v)) for u,v,_ in ring(0,0,0,r,r*.87,.92,16)]
        rows.append(row)
        seam.append(row[9])
    glove.loft(rows, lambda j: GRIP if 1 <= j <= 6 else HIDE if j in (0,7,8,9) else TWILL)
    glove.piping(seam[2:-1], .85, HIDE)
    for digit in DIGITS:
        name, x, y, z, length, radius, splay, bend = digit
        glove.bind = lambda p: weights(p, [(name,z,27),('Pip'+name,z+.43*length,21),
                                            ('Tip'+name,z+.73*length,17)])
        rows, seam = [], []
        for f, r in [(-.20,.7),(-.12,1.10),(-.055,1.15),(0,1.12),(.055,1.07),
                     (.13,1.01),(.22,.97),(.32,.94),(.37,.95),(.41,.98),(.43,1.),
                     (.46,.94),(.5,.91),(.58,.88),(.65,.86),(.69,.85),(.73,.89),
                     (.77,.83),(.81,.82),(.88,.85),(.92,.81),(.96,.72),(.986,.55),
                     (1,.31),(1.004,.12)]:
            center = finger_axis(digit,f)
            row = []
            for u,v,_ in ring(0,0,0,r*radius,r*radius*1.04,.83,16):
                # A shallow gathering of the leather on the flexor side.
                tuck = max(0, v/radius)*sum(max(0,1-abs(f-t)/.043) for t in (.43,.73))
                row.append(center+Vector((u,v-1.6*tuck,-v*f*2*bend/length)))
            rows.append(row)
            seam.append(row[7])
        glove.loft(rows, lambda j: GRIP if 1 <= j <= 8 else HIDE if j in (0,9,10,15) else TWILL)
        glove.piping(seam[4:-2], .67, HIDE)
        # Separate knuckle cups and low-profile pads leave each hinge clear.
        for f, half, rise in [(-.015,.145,-8),(.235,.116,-3.5),(.57,.085,-2.5)]:
            u,v,t = finger_axis(digit,f)
            h = v-radius*(1.15 if f < 0 else .92 if f < .4 else .82)
            glove.patch(u,t,radius*(.92 if f < 0 else .66),length*half,
                        h,rise,RUBBER,splay/length,2*f*bend/length)
            if f < 0:
                for q in (-1,1):
                    glove.patch(u,t+q*3,radius*.57,1.2,h+rise,-1.2,HIDE)
    return glove


def fit_gloves(parts, offset):
    mat = material()
    for sign, part in ((-1, 'LeftSleeve'), (1, 'Arms')):
        glove = hand()
        parts[part].append(glove.finish('KZ-05 glove', sign, offset, mat))
