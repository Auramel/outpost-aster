"""Surface modelling tools for the hand-authored fauna sectional drawings.

Units match the game in meters. X is lateral, +Y is the forward axis, +Z is up.
Profile control points and shapes belong to the individual species designs.
"""
from collections import defaultdict
from math import cos, pi, sin, tau

import bmesh
import bpy
from mathutils import Vector


def interpolate(a, b, t):
    return a + (b - a) * t


def profile(rows, subdivisions):
    """Sample a series of authored cross sections with continuous tangents."""
    for index in range(len(rows) - 1):
        a, b = rows[index:index + 2]
        lo = rows[max(0, index - 1)]
        hi = rows[min(len(rows) - 1, index + 2)]
        for step in range(subdivisions):
            t = step / subdivisions
            yield tuple(
                .5 * ((2 * v) + (w - u) * t
                      + (2*u - 5*v + 4*w - x)*t*t + (3*v - u - 3*w + x)*t*t*t)
                for u, v, w, x in zip(lo, a, b, hi)
            )
    yield rows[-1]


def chain_at(points, t):
    scaled = min(max(t, 0), 1) * (len(points) - 1)
    index = min(int(scaled), len(points) - 2)
    return points[index].lerp(points[index + 1], scaled - index)


class Sculpt:
    def __init__(self, library, master, cage):
        self.library = library
        self.master = master
        self.cage = cage
        self.parts = defaultdict(lambda: ([], []))

    def add(self, part, label, material, builder, density=(11, 2), *, solid=True):
        """Keep a single editing cage per sculpted patch and a high-res projection source."""
        for index, collection in enumerate((self.master, self.cage)):
            major, intervals = density
            if index == 0:
                major = major * 2 + 3
                intervals = intervals * 4
            vertices, faces, coords = builder(major, intervals, index == 0)
            mesh = bpy.data.meshes.new(label)
            mesh.from_pydata(vertices, (), faces)
            mesh.update()
            if solid:
                editable = bmesh.new()
                editable.from_mesh(mesh)
                bmesh.ops.recalc_face_normals(editable, faces=list(editable.faces))
                editable.to_mesh(mesh)
                editable.free()
            for face in mesh.polygons:
                face.use_smooth = True
            if coords:
                uv = mesh.uv_layers.new(name="UVMap")
                for loop in mesh.loops:
                    uv.data[loop.index].uv = coords[loop.vertex_index]
            mesh.materials.append(self.library[material])
            obj = bpy.data.objects.new(label, mesh)
            collection.objects.link(obj)
            self.parts[part][index].append(obj)

    @staticmethod
    def _skin_faces(rings, count):
        faces = [tuple(reversed(range(count)))]
        for row in range(rings - 1):
            start = row * count
            for column in range(count):
                end = (column + 1) % count
                faces.append((start + column, start + end,
                              start + count + end, start + count + column))
        faces.append(tuple(range((rings - 1) * count, rings * count)))
        return faces

    def shield(self, part, label, rows, material="shell", *, keel=.20, scallop=.06, density=(15, 2)):
        """Rows carry forward station, lateral shift, edge height, half-width,
        upper crown and underside. The ridge is modelled into the volume."""
        def surface(count, intervals, master):
            rings = list(profile(rows, intervals))
            out = []
            for index, (y, x, height, half_width, crown, lip) in enumerate(rings):
                progress = index / (len(rings) - 1)
                for n in range(count):
                    angle = tau*n/count
                    lateral = cos(angle)
                    vertical = sin(angle)
                    shoulder = abs(lateral)**.83
                    asymmetry = 1 + .015 * sin(progress*12 + lateral*2.7 + y*4)
                    edge_wave = sin(progress * pi) * sin(progress*25 + lateral * 1.7)
                    px = x + max(.002, half_width)*lateral*asymmetry*(1 + scallop*edge_wave*shoulder**6)
                    py = y + max(.0, half_width)*scallop*edge_wave*lateral**4
                    if vertical >= 0:
                        arch = (1-keel)*vertical**1.25 + keel*max(0, 1 - shoulder)**.58
                        relief = (.004 if master else .0012) * sin(progress * 44-shoulder*8) * vertical*shoulder
                        pz = height + max(.001, crown)*arch + relief
                    else:
                        pz = height - max(.001, lip)*(-vertical)**.73
                    out.append((px, py, pz))
            return out, self._skin_faces(len(rings), count), None
        self.add(part, label, material, surface, density)

    def tendon(self, part, label, rows, material="sinew", *,
               up=(0, 0, 1), grain=.12, rib=0.0, keel=0.0, density=(11, 2)):
        """A continuous loft of elliptic anatomical sections in a transported frame."""
        def surface(count, intervals, master):
            rings = list(profile(rows, intervals))
            centers = [Vector(r[:3]) for r in rings]
            out = []
            for index, (_, _, _, lateral, height) in enumerate(rings):
                tangent = (centers[min(index+1, len(centers)-1)] - centers[max(0, index-1)]).normalized()
                axis_x = tangent.cross(Vector(up))
                if axis_x.length_squared < .012:
                    axis_x = tangent.cross(Vector((1, 0, 0)))
                axis_x.normalize()
                axis_y = axis_x.cross(tangent).normalized()
                progress = index / (len(rings) - 1)
                for j in range(count):
                    angle = tau*j/count
                    ridge = 1 + grain * sin(angle*3 + progress*2) * sin(pi * progress)
                    ridge += rib * sin(progress*tau*6 - .7*cos(2*angle)) * sin(pi*progress)
                    a = cos(angle)
                    b = sin(angle)
                    vertex = centers[index] + axis_x*(a*max(.001,lateral)*ridge)
                    vertex += axis_y*(b*max(.001,height)*ridge*(1+keel*max(0,b)**3))
                    out.append(vertex)
            return out, self._skin_faces(len(rings), count), None
        self.add(part, label, material, surface, density)

    def scutes(self, part, title, path, count, width, material="shell", *, up=(0, 0, 1)):
        """Small overlapping scales follow a drawn joint or abdomen curve."""
        samples = list(profile(path, 3))
        centers = [Vector(row[:3]) for row in samples]
        for index in range(count):
            t = .08 + .84 * (index + .2) / count
            a = chain_at(centers, t-.07)
            b = chain_at(centers, t+.06)
            tip = chain_at(centers, min(t+.19, 1))
            length_axis = (b-a).normalized()
            normal = Vector(up) - length_axis*length_axis.dot(Vector(up))
            if normal.length_squared < .025:
                normal = length_axis.cross(Vector((1,0,0)))
            normal.normalize()
            taper = 1.0 - t*.57
            w = width * taper
            a += normal*w*.41
            b += normal*w*.56
            tip += normal*w*.83
            self.tendon(part, f"{title} {index+1:02d}", [
                (*a, w*.65, w*.28), (*b, w, w*.47), (*(tip-length_axis*.027), w*.39, w*.26),
                (*tip, .004, .003)
            ], material, up=up, grain=.10, keel=.36, density=(8, 1))

    def wing(self, part, label, rows):
        """Camber and swept outlines are geometry. Vein channels use span/chord UVs."""
        def surface(chords, intervals, _master):
            sections = list(profile(rows, intervals))
            out, faces, coords = [],[],[]
            for index, (x, lead, back, rise, bow) in enumerate(sections):
                span = sections[index][0] / sections[-1][0]
                for n in range(chords+1):
                    t = n / chords
                    z = rise + sin(pi*t)*bow - .075*t*span
                    z += .012 * sin(t*18.5 + span*3)*sin(pi*t)*sin(pi*span)
                    out.append((x, interpolate(lead, back, t), z))
                    coords.append((max(.006, min(.994, span)), .006 + .988*t))
                    if index and n:
                        pen = index*(chords+1) + n
                        faces.append((pen-chords-2, pen-1, pen, pen-chords-1))
            return out, faces, coords
        self.add(part, label, "membrane", surface, (8, 3), solid=False)
