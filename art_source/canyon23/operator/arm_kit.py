"""Articulated Aster-Sand arm guards, fitted to the upgraded shells in bind space."""
from math import cos, sin, tau

import bpy
import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree


class Guard:
    """Project millimetre-scale hardware onto either side of the fitted plate."""

    def __init__(self, shell):
        mesh = shell.data
        self.shell = shell
        self.side = 1 if mesh.vertices[0].co.x > 0 else -1
        self.surface = BVHTree.FromPolygons(
            [v.co for v in mesh.vertices], [p.vertices[:] for p in mesh.polygons])
        self.bm = bmesh.new()
        self.materials = []
        self.face = 0

    def point(self, u, z, depth):
        # The outer edge of the gauntlet sweeps forward towards the wrist.
        if self.face:
            axis = Vector((0, self.face, 0))
            p = Vector((u*self.side, 0, z))
        else:
            axis = Vector((self.side, 0, 0))
            center = 4 if z > 1300 else 8 + (1170-z)*.26
            p = Vector((0, u + center, z))
        hit = self.surface.ray_cast(p*.001 + axis*.7, -axis)[0]
        if hit is None:
            raise ValueError(f'{self.shell.name}: missing surface at {u}, {z}')
        return self.bm.verts.new(hit + axis*(depth*.001))

    def tile(self, outline, bottom, top, material, bevel=1.2):
        """A closed, chamfered plate. Follow the ridge even across long edges."""
        if material not in self.materials:
            self.materials.append(material)

        def polygon(verts):
            self.bm.faces.new(verts).material_index = self.materials.index(material)

        contour = []
        for i, a in enumerate(outline):
            b = outline[(i+1) % len(outline)]
            contour.append(a)
            if abs(a[0]-b[0]) > 33:
                contour.append(((a[0]+b[0])*.5, (a[1]+b[1])*.5))
        u, z = (sum(x)/len(x) for x in zip(*outline))
        coords = [Vector(x) for x in contour]
        # Miter the bevel in the drafting plane, then project its two edges.
        inset = []
        for i, v in enumerate(coords):
            a = (coords[i-1]-v).normalized()
            b = (coords[(i+1) % len(coords)]-v).normalized()
            if (a+b).length < .001:
                d = Vector((-b.y, b.x))
                if d.dot(Vector((u,z))-v) < 0:
                    d = -d
            else:
                d = (a+b)/abs(a.cross(b))
            inset.append(v+d*bevel)
        rings = [[self.point(*v, depth) for v in points] for points, depth in
                 ((coords, bottom), (coords, top-bevel), (inset, top))]
        for lower, upper in zip(rings, rings[1:]):
            for i in range(len(contour)):
                polygon((lower[i-1], lower[i], upper[i], upper[i-1]))
        for ring, depth in [(rings[0], bottom), (rings[-1], top)]:
            center = self.point(u, z, depth)
            for i in range(len(ring)):
                polygon((ring[i-1], ring[i], center))

    def panel(self, u, z, w, h, cut, lo, hi, mat, bevel=1.2, slant=0):
        a, b = w/2, h/2
        corners = [(-a+cut,-b), (a-cut,-b), (a,-b+cut), (a,b-cut),
                   (a-cut,b), (-a+cut,b), (-a,b-cut), (-a,-b+cut)]
        self.tile([(u+x+slant*y,z+y) for x,y in corners], lo, hi, mat, bevel)

    def stud(self, u, z, depth):
        # Captive socket screws, dark hex drive in bead-blasted steel.
        for n, r, h, mat in [(10,4.0,1.9,'steel'), (6,2.,2.25,'black')]:
            ring = [(u+r*cos(i*tau/n), z+r*sin(i*tau/n)) for i in range(n)]
            self.tile(ring, depth-1, depth+h, mat, .5 if n == 10 else .22)

    def shoulder(self):
        # A floating outer saddle, two sliding side leaves and protected vents.
        self.panel(0,1498,146,78,13,-3,4,'rubber')
        for side in (-1, 1):
            wing = [(25,1464), (55,1464), (71,1478), (71,1524),
                    (60,1535), (37,1535), (25,1520)]
            self.tile([(side*u,z) for u,z in wing], 2,12,'sand',2.4)
            self.panel(49*side,1497,27,30,5,10,14,'sand_dark',1.3)
            for z in (1491,1498,1505):
                self.panel(49*side,z,18,3.8,1.2,13,15,'black',.55)
            self.stud(50*side,1474,12)
            self.stud(50*side,1523,12)
        self.panel(0,1498,42,72,8,2,8,'metal')
        self.panel(0,1498,32,55,6,6,9,'black')
        for z in (1479,1491,1503,1515):
            self.panel(0,z,28,7,2,8,13,'metal',1.5)
        # Both facets stay legible in shoulder and inspection cameras.
        for face in (-1, 1):
            self.face = face
            self.tile([(277,1544),(284,1550),(347,1550),(372,1525),
                       (372,1492),(362,1482),(331,1482),(304,1504)],
                      -3,5,'dark',1.6)
            self.tile([(285,1542),(290,1546),(345,1546),(366,1523),
                       (366,1495),(358,1487),(332,1487),(308,1507)],
                      3,10,'sand',1.8)
            self.panel(337,1521,41,26,6,8,12,'rubber',1.2)
            for u in (326,337,348):
                self.panel(u,1521,6,16,1.3,11,13,
                           'steel' if u == 326 else 'sand_light',.55,.29)
            self.stud(307,1536,10)
            self.stud(352,1498,10)

    def vambrace(self):
        # Sliding forearm scales partly overlap the dark wrist splint.
        self.panel(0,1117,81,118,12,-4,5,'rubber',1.8)
        for i, z in enumerate((1076,1114,1152)):
            w = 67+i*5
            self.panel(0,z,w,33,7,1,13+i,'sand_light',2.4)
            self.panel(-5,z,w-28,15,4,11+i,15+i,'metal',1.2)
            self.panel(-5,z,w-37,6,2,14+i,16+i,'black',.7)
            self.stud(w/2-9,z,13+i)
        # An outboard retention rail on the leading surface of the bracer.
        self.face = 1
        self.panel(437,1116,35,111,8,-4,5,'dark',1.5,-.27)
        for z in (1081,1116,1151):
            x = 437-(z-1116)*.27
            self.panel(x,z,29,30,5,2,10,'sand',1.9,-.27)
            self.stud(x,z,10)

    def finish(self):
        bm = self.bm
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.normal_update()
        # Match the source's box-projected, tileable Surface texture coordinates.
        uv = bm.loops.layers.uv.new('Surface')
        for face in bm.faces:
            axis = max(range(3), key=lambda k: abs(face.normal[k]))
            a,b = ((1,2),(0,2),(0,1))[axis]
            for loop in face.loops:
                p = loop.vert.co
                loop[uv].uv = p[a]/.32, p[b]/.32
        mesh = bpy.data.meshes.new('Guard')
        for name in self.materials:
            mesh.materials.append(bpy.data.materials[name])
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        obj = bpy.data.objects.new('Guard', mesh)
        bpy.context.collection.objects.link(obj)
        bone = self.shell.vertex_groups[0].name
        obj.vertex_groups.new(name=bone).add(list(range(len(mesh.vertices))), 1, 'REPLACE')
        return obj


def fit_arms(parts):
    for rank, fit in [('Rank3', Guard.shoulder), ('Rank4', Guard.vambrace)]:
        for shell in tuple(parts[rank]):
            kit = Guard(shell)
            fit(kit)
            parts[rank].append(kit.finish())
