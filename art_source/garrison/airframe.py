"""Blender 5.3, background mode. Metric airframe geometry, X aft, Z up.
Use only materials from the project's original orbital courier.
"""
import bpy
import bmesh
import collections
import math
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree
from pathlib import Path
import numpy as np

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[1]
FLEET = PROJECT/"assets/art/models/canyon_fleet"
V = Vector


class Parts:
    def __init__(self):
        self.batches = collections.defaultdict(list)
        self.pivots = {}
        self.joint("Hull")

    def joint(self, name, origin=(0,0,0)):
        self.group = name
        self.pivots[name] = V(origin)

    def mesh(self, material, vertices, faces, bevel=0):
        self.batches[self.group, round(bevel,5)].append((material,vertices,faces))

    def rings(self, mat, sections, bevel=.01):
        count = len(sections[0])
        verts = [pt for ring in sections for pt in ring]
        faces = [list(range(count)),list(range(len(verts)-count,len(verts)))]
        for r in range(len(sections)-1):
            for j in range(count):
                a, b = r*count+j, r*count+(j+1)%count
                faces.append((a,b,b+count,a+count))
        self.mesh(mat,verts,faces,bevel)

    def panel(self, mat, points, offset, bevel=.006):
        self.rings(mat,[points,[V(x)+V(offset) for x in points]],bevel)

    def box(self, mat, center, size, bevel=.01, angles=(0,0,0)):
        x,y,z = [s*.5 for s in size]
        rot = Euler(angles).to_matrix()
        self.rings(mat,[[V(center)+rot @ V((a,b,c)) for a,b in
                          ((-x,-y),(x,-y),(x,y),(-x,y))] for c in (-z,z)],min(bevel,min(size)*.29))

    def cyl(self, mat, center, radius, length, axis='X', sides=24, bevel=.008, end_radius=None):
        axis = V({"X":(1,0,0),"Y":(0,1,0),"Z":(0,0,1)}[axis]) if isinstance(axis,str) else V(axis).normalized()
        u = axis.orthogonal().normalized()
        v = axis.cross(u)
        self.rings(mat,[[V(center)+axis*(length*t)+(u*math.cos(2*math.pi*i/sides)+v*math.sin(2*math.pi*i/sides))*r
                         for i in range(sides)] for t,r in ((-.5,radius),(.5,end_radius or radius))],
                   min(bevel,length*.24,radius*.14))

    def beam(self, mat, a, b, radius, sides=10):
        self.cyl(mat,(V(a)+V(b))*.5,radius,(V(a)-V(b)).length,V(b)-V(a),sides,0)

    def hull(self, mat, rings, bevel=.015):
        sections=[]
        for x,y,z,w,h,k in rings:
            t=1-k
            sections.append([(x,y+a*w,z+b*h) for a,b in
                             ((-t,-1),(t,-1),(1,-t),(1,t),(t,1),(-t,1),(-1,t),(-1,-t))])
        self.rings(mat,sections,bevel)

    def finish(self, palette):
        # Flatten hardware to one mesh per moving assembly. All exposed edges
        # are rounded before joining. The original courier's paint is tiled
        # in physical coordinates including the edge strips.
        groups=collections.defaultdict(list)
        for (name,width),batches in self.batches.items():
            vertices,faces,indices=[],[],[]
            mats=list(dict.fromkeys(item[0] for item in batches))
            for mat,pts,polys in batches:
                base=len(vertices)
                vertices.extend(pts)
                faces.extend([tuple(base+n for n in f) for f in polys])
                indices.extend([mats.index(mat)]*len(polys))
            mesh=bpy.data.meshes.new("frame")
            mesh.from_pydata(vertices,[],faces)
            for x in mats: mesh.materials.append(palette[x])
            mesh.polygons.foreach_set('material_index',np.array(indices,dtype=np.int32))
            bm=bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
            if width:
                edges=[e for e in bm.edges if e.is_manifold and e.calc_face_angle(0.)>.48]
                if edges:
                    bmesh.ops.bevel(bm,geom=edges,offset=width,segments=2 if width>.012 else 1,
                                    clamp_overlap=True,affect='EDGES',material=-1)
            bm.to_mesh(mesh)
            bm.free()
            mesh.update()
            obj=bpy.data.objects.new("component",mesh)
            bpy.context.collection.objects.link(obj)
            groups[name].append(obj)
        objects={}
        for name,objs in groups.items():
            bpy.ops.object.select_all(action="DESELECT")
            for obj in objs: obj.select_set(True)
            bpy.context.view_layer.objects.active=objs[0]
            if len(objs)>1: bpy.ops.object.join()
            obj=objs[0]
            obj.name=name
            mesh=obj.data
            mesh.name='Kite_'+name
            uv=mesh.uv_layers.new(name='Surface')
            coords=np.empty((len(mesh.loops),2),dtype='f')
            for poly in mesh.polygons:
                normal=poly.normal
                u,v=[(1,2),(0,2),(0,1)][max(range(3),key=lambda j:abs(normal[j]))]
                for i in poly.loop_indices:
                    p=mesh.vertices[mesh.loops[i].vertex_index].co
                    coords[i]=(p[u]*.68+.46,p[v]*.68+.31)
            uv.data.foreach_set("uv",coords.ravel())
            objects[name]=obj
        shade(objects)
        for name,obj in objects.items():
            obj.data.transform(Matrix.Translation(-self.pivots[name]))
            obj.location=self.pivots[name]
        bpy.context.view_layer.update()
        return objects


def shade(objects):
    # Short-range vertex occlusion, with the same linear lower bound as the
    # fleet baker. Only fixed parts occlude each other across joints.
    for obj in objects.values():
        mesh=obj.data
        tree=BVHTree.FromPolygons([v.co for v in mesh.vertices],[tuple(p.vertices) for p in mesh.polygons])
        dirs=[]
        for i in range(14):
            z=(2*i+1)/14-1
            r=math.sqrt(1-z*z)
            dirs.append(V((r*math.cos(i*2.399963),r*math.sin(i*2.399963),z)))
        colors=[]
        for v in mesh.vertices:
            n=v.normal
            o=v.co+n*.001
            blocked=weight=0.
            for ray in dirs:
                k=ray.dot(n)
                if k<=0:continue
                weight+=k
                dist=tree.ray_cast(o,ray,.29)[3]
                if dist is not None: blocked+=k*(1.-dist/.29)
            light=1.-.46*blocked/max(weight,.01)
            colors.extend((light,light,light,1.))
        attr=mesh.color_attributes.new(name="Ambient",type="BYTE_COLOR",domain="POINT")
        attr.data.foreach_set('color',np.asarray(colors,dtype='f'))


def make(build):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(FLEET/'04-Orbital.glb'))
    palette={m.name:m for m in bpy.data.materials}
    # Explicitly discard the carrier geometry. Its finish is the only input.
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj,do_unlink=True)
    parts=Parts()
    build(parts)
    objects=parts.finish(palette)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects.values():obj.select_set(True)
    output=FLEET/'05-Garrison.glb'
    bpy.ops.export_scene.gltf(filepath=str(output),export_format="GLB",
            use_selection=True,export_animations=False,export_vertex_color="ACTIVE",
            export_all_vertex_colors=False,export_texcoords=True,export_normals=True,
            export_materials="EXPORT",export_image_format="AUTO",export_yup=True)
    print("AIRFRAME",output,"bytes",output.stat().st_size,"joints",list(objects),
          "triangles",sum(len(o.data.loop_triangles) for o in objects.values()))
