"""Pigment, cuticle microstructure, and translucent wing venation."""
from math import sqrt

import bpy
import numpy as np


def linear(hex_color):
    values = (int(hex_color[i:i+2],16)/255 for i in (0,2,4))
    return tuple(c/12.92 if c <= .04045 else ((c+.055)/1.055)**2.4 for c in values) + (1.0,)


PALETTES = {
    # Pigment from deep to exposed; polish, matte roughness, cell scale and relief.
    "shell": ("392115","aa6632","e7b575",.30,.51,14,.00115),
    "edge": ("5c3118","bf8047","efc78e",.23,.43,17,.00086),
    "old_shell": ("23150e","704326","b4875a",.35,.61,20,.00074),
    "sinew": ("130c09","422819","6e4a32",.43,.62,34,.00115),
    "recess": ("21130c","45301f","78543a",.48,.68,39,.00075),
    "horn": ("2b190f","84542d","ce9c63",.23,.42,26,.00049),
    "eye": ("e29a03","ffdc0b","fff069",.14,.26,72,0),
    "sac": ("522715","ac622b","ce9746",.34,.51,33,.00067),
    "sac_vein": ("45241c","744020","9d693a",.44,.58,44,.00055),
    "stone": ("292623","50473d","78685a",.78,.98,32,.0030),
}


class Graph:
    def __init__(self, mat):
        self.nodes = mat.node_tree.nodes
        self.links = mat.node_tree.links
        self.shader = self.nodes["Principled BSDF"]

    def put(self, value, slot):
        if isinstance(value, bpy.types.NodeSocket):
            self.links.new(value, slot)
        else:
            slot.default_value = value

    def math(self, name, op, x, y):
        node = self.nodes.new("ShaderNodeMath")
        node.label = name
        node.operation = op
        self.put(x, node.inputs[0])
        self.put(y, node.inputs[1])
        return node.outputs[0]

    def range(self, name, value, source, target):
        node = self.nodes.new("ShaderNodeMapRange")
        node.label = name
        self.put(value,node.inputs["Value"])
        node.inputs["From Min"].default_value, node.inputs["From Max"].default_value = source
        node.inputs["To Min"].default_value, node.inputs["To Max"].default_value = target
        return node.outputs[0]

    def noise(self, name, vector, scale, detail):
        node = self.nodes.new("ShaderNodeTexNoise")
        node.label = name
        self.put(vector,node.inputs["Vector"])
        node.inputs["Scale"].default_value = scale
        node.inputs["Detail"].default_value = detail
        return node

    def tint(self, name, weight, left, right):
        mix = self.nodes.new("ShaderNodeMixRGB")
        mix.label = name
        for slot,value in zip(mix.inputs,(weight,left,right)):
            self.put(value,slot)
        return mix.outputs[0]

    def vector(self, name, operation, coord, value):
        node = self.nodes.new("ShaderNodeVectorMath")
        node.label = name
        node.operation = operation
        self.put(coord,node.inputs[0])
        self.put(value,node.inputs["Scale"] if operation=="SCALE" else node.inputs[1])
        return node.outputs[0]

    def bump(self, height, distance):
        node = self.nodes.new("ShaderNodeBump")
        node.inputs["Distance"].default_value = distance
        node.inputs["Strength"].default_value = .63
        self.put(height,node.inputs["Height"])
        return node.outputs[0]

    def place_nodes(self):
        def layout(node, depth, stacks, visited):
            if node in visited:
                return
            visited.add(node)
            index = stacks.get(depth, 0)
            node.location = (-depth*245, -index*210)
            stacks[depth] = index+1
            for port in node.inputs:
                for link in port.links:
                    layout(link.from_node,depth+1,stacks,visited)
        layout(self.nodes["Material Output"],0,{},set())


def cuticle(name, family):
    low, middle, high, rough_low, rough_high, cell_scale, relief = PALETTES[name]
    if family == "super_tank" and name in ("shell", "edge", "old_shell"):
        low, middle, high = {
            "shell": ("180f0c","623e25","ab7546"),
            "edge": ("351e10","9e6335","d9a25c"),
            "old_shell": ("100a06","472b18","8e5e3a")
        }[name]
    mat = bpy.data.materials.new("Cuticle · "+name)
    mat.use_nodes = True
    graph = Graph(mat)
    s = graph.shader
    coord = graph.nodes.new("ShaderNodeTexCoord").outputs["Object"]
    shell = name in ("shell", "edge", "old_shell", "pearl", "eggshell")
    polished = shell or name == "horn"
    anatomy_axes = (.84, .74, 1.25) if shell else (1.36, .63, 1.04)
    bands = graph.vector("Anisotropic cuticle growth", "MULTIPLY", coord, anatomy_axes)
    pigment = graph.noise("Broad honey and umber pigmentation", bands, 3.65, 2.0)
    transition = graph.range("Warm pigment depth", pigment.outputs["Fac"], (.25, .75), (.02, .98))
    tone = graph.tint("From umber to amber", transition, linear(low), linear(middle))
    exposure = graph.range("Paler areas of the cuticle", pigment.outputs["Fac"], (.46, .74), (0, .72))
    color = graph.tint("Honey-colored exposed cuticle", exposure, tone, linear(high))

    satin = graph.noise("Soft satin variation", bands, 10.5, 1.45).outputs["Fac"]
    roughness = graph.range("Broad variation in gloss", satin, (.17, .81), (rough_low, rough_high))
    if polished:
        convexity = graph.nodes.new("ShaderNodeNewGeometry").outputs["Pointiness"]
        edge = graph.range("Exposed convex ridges", convexity, (.507, .602), (0, .37))
        color = graph.tint("Pale polish over raised edges", edge, color, linear(high))
        polished_fraction = graph.math("Reduced roughness on ridges", "MULTIPLY", edge, .15)
        roughness = graph.math("Polished roughness", "SUBTRACT", roughness, polished_fraction)

    if shell:
        distortion = graph.noise("Broken polygon traces", bands, 7.7, 2.35)
        displacement = graph.vector("Softly warped borders", "SCALE", distortion.outputs["Color"], .145)
        warped = graph.vector("Irregular cuticle shapes", "ADD", bands, displacement)
        cells = graph.nodes.new("ShaderNodeTexVoronoi")
        cells.feature = "DISTANCE_TO_EDGE"
        cells.label = "Broken hairline cuticle veins"
        graph.put(warped, cells.inputs["Vector"])
        cells.inputs["Scale"].default_value = cell_scale
        trace = graph.range("Thin recessed lines", cells.outputs["Distance"], (.008, .076), (1, 0))
        coverage = graph.range("Intermittent veins", satin, (.30, .68), (.095, .92))
        veins = graph.math("Visible vein segments", "MULTIPLY", trace, coverage)
        vein_tint = graph.math("Vein pigment strength", "MULTIPLY", veins, .76)
        color = graph.tint("Subtle brown vein network", vein_tint, color, linear(low))
        height = graph.math("Incised veins in smooth chitin", "SUBTRACT", satin, veins)
        # Small dark follicles with a worn lip, concentrated in pigmented patches.
        pores = graph.noise("Raised cuticle pores",warped,66,2.4).outputs["Fac"]
        pits = graph.range("Pitted centers",pores,(.592,.73),(0,.93))
        marks = graph.math("Broken follicle groups","MULTIPLY",pits,coverage)
        color = graph.tint("Umber flecks",marks,color,linear("21140b"))
        ridges = graph.range("Raised lips",pores,(.29,.40),(.44,0))
        color = graph.tint("Satin ridges",ridges,color,linear(high))
        height = graph.math("Fine sculpt relief","SUBTRACT",height,marks)
        graph.put(graph.bump(height, relief), s.inputs["Normal"])
    elif name != "eye":
        fiber = graph.noise("Low-relief organic striae", bands, cell_scale, 1.4).outputs["Fac"]
        graph.put(graph.bump(fiber, relief), s.inputs["Normal"])
    else:
        s.inputs["IOR"].default_value = 1.50
    graph.put(color, s.inputs["Base Color"])
    graph.put(roughness,s.inputs["Roughness"])
    s.inputs["Metallic"].default_value = 0.0
    graph.place_nodes()
    return mat


def library(family):
    result = {name:cuticle(name, family) for name in PALETTES}
    result["membrane"] = bpy.data.materials.new("Wing membrane awaiting maps")
    return result


def pack_image(name, pixels, directory, data=False):
    height,width,channels = pixels.shape
    image = bpy.data.images.new(name, width, height, alpha=channels==4)
    if data:
        image.colorspace_settings.name = "Non-Color"
    else:
        # Blender byte images expect already encoded display RGB. Alpha and
        # the data maps (ORM / tangent normals) stay linear.
        pixels = pixels.copy()
        rgb = pixels[:,:,:3]
        rgb[:] = np.where(rgb <= .0031308, 12.92*rgb, 1.055*np.maximum(rgb,0)**(1/2.4)-.055)
    if channels != 4:
        pixels = np.dstack((pixels,np.ones((height,width),np.float32)))
    image.pixels.foreach_set(np.ascontiguousarray(pixels,dtype=np.float32).reshape(-1))
    image.file_format = "PNG"
    image.filepath_raw = str(directory/(name+".png"))
    image.save()
    image.pack()
    return image


def wing_material(directory):
    width,height = 1024,512
    mask = np.zeros((height,width),np.float32)

    def stroke(points, radius, value):
        for (u,v),(x,y) in zip(points,points[1:]):
            px,py = u*width, v*height
            qx,qy = x*width, y*height
            steps = max(1,int(sqrt((px-qx)**2+(py-qy)**2)*1.3))
            for k in range(steps+1):
                c = k/steps
                a,b = int(px+(qx-px)*c), int(py+(qy-py)*c)
                reach = max(1,int(radius*2.15))
                left,right = max(0,a-reach),min(width,a+reach+1)
                lo,hi = max(0,b-reach),min(height,b+reach+1)
                if left>=right or lo>=hi:
                    continue
                xx,yy = np.meshgrid(np.arange(left,right)-a,np.arange(lo,hi)-b)
                pulse = np.exp(-(xx*xx+yy*yy)/max(.4,radius**2))*value
                np.maximum(mask[lo:hi,left:right],pulse,out=mask[lo:hi,left:right])

    s = np.linspace(0,1,70)
    stroke(list(zip(s,.038+.018*np.sin(s*3))),2.1,1.0)
    stroke(list(zip(s,.94+.015*np.sin(s*8))),1.45,.82)
    n = 7
    paths=[]
    for row in range(n):
        k = (row+1)/(n+1)
        u = s*(.97-.36*k**1.65)
        v = .13 + k*.74*(1-(1-s)**(2.6+.33*row)) + s*.023*np.sin(s*4.2+row)
        path = list(zip(u,v))
        paths.append(path)
        stroke(path,2.25-row*.115,.98-row*.043)
        for t in (.36,.67,.855):
            point = path[int(t*(len(path)-1))]
            stop = min(.995, point[0]+.23-(t-.36)*.12)
            bend = point[1]+.05+(.022*(row%3))
            finish = min(.95, bend+.018+(row%2)*.012)
            stroke([(point[0],point[1]),(point[0]+(stop-point[0])*.48,bend),(stop,finish)],1.08,.71)

    rng = np.random.default_rng(591)
    for row in range(len(paths)-1):
        for step in (16,26,34,41,49,56,62):
            chosen = step + int(rng.integers(-2,3))
            p = paths[row][chosen]
            q = paths[row+1][min(chosen+int(rng.integers(1,7)),len(s)-1)]
            mid=((p[0]+q[0])*.5+.013,(p[1]+q[1])*.5)
            if p[0]>.13:
                stroke([p,mid,q],.77,.54)

    y,x = np.meshgrid(np.linspace(0,1,height),np.linspace(0,1,width),indexing="ij")
    # Thin terminal cross-veins form a stretched cell network inside the foil.
    u = 13*x + 1.9*y + .17*np.sin(21*y+13*x)
    v = 12*y - 1.7*x + .25*np.cos(17*x+9*y)
    f = np.full_like(x, 100.)
    g = f.copy()
    for px in (-1,0,1):
        for py in (-1,0,1):
            a,b=np.floor(u)+px,np.floor(v)+py
            d=(u-a-.5-.32*np.sin(8.13*a+2.18*b))**2+(v-b-.5-.35*np.cos(4.31*a-6.75*b))**2
            g=np.minimum(g,np.maximum(d,f))
            f=np.minimum(d,f)
    mask=np.maximum(mask,.32*np.maximum(0,1-(g-f)/.058)*np.sin(y*3.14)**.5)
    film = .54+.14*np.sin(x*18+y*13)*np.sin(x*7-y*11)+.13*(1-y)
    base = np.array(linear("b59d85")[:3])[None,None,:]*film[:,:,None]
    vein = np.array(linear("d39552")[:3])[None,None,:]
    albedo = base*(1-mask[:,:,None]*.86)+vein*mask[:,:,None]*.86
    alpha = np.clip(.28 + .11*(1-x) + .11*(1-y) + .57*mask -.07*np.sin(x*12+y*26)**8,.06,1)
    color = pack_image("Wing_veins_albedo", np.dstack((albedo,alpha)),directory)
    bump = (mask+.07*np.sin(x*128+y*371))*.68
    gy,gx = np.gradient(bump)
    normal = np.dstack((-.78*gx,-.78*gy,np.ones_like(mask)))
    normal /= np.linalg.norm(normal,axis=2,keepdims=True)
    pack = np.dstack((np.ones_like(mask),np.clip(.42+.23*mask+.021*np.sin(y*91+x*227),0,1),np.zeros_like(mask)))
    rough = pack_image("Wing_veins_roughness", pack,directory,True)
    detail = pack_image("Wing_veins_normal", normal*.5+.5,directory,True)
    mat = bpy.data.materials.new("Wing · translucent venation")
    mat.use_nodes = True
    mat.use_backface_culling = False
    graph = Graph(mat)
    color_node = graph.nodes.new("ShaderNodeTexImage")
    color_node.image = color
    graph.put(color_node.outputs["Color"],graph.shader.inputs["Base Color"])
    graph.put(color_node.outputs["Alpha"],graph.shader.inputs["Alpha"])
    # Backscattering through the thin membrane, only for the studio material.
    graph.put(color_node.outputs["Color"],graph.shader.inputs["Emission Color"])
    graph.shader.inputs["Emission Strength"].default_value = .21
    texture_nodes(graph,rough,detail)
    graph.shader.inputs["Metallic"].default_value = 0.0
    graph.shader.inputs["Specular IOR Level"].default_value = .14
    graph.place_nodes()
    return mat


def texture_nodes(graph, orm, detail, occlusion=False):
    packing = graph.nodes.new("ShaderNodeTexImage")
    packing.image = orm
    split = graph.nodes.new("ShaderNodeSeparateColor")
    graph.put(packing.outputs["Color"],split.inputs[0])
    graph.put(split.outputs["Green"],graph.shader.inputs["Roughness"])
    tex = graph.nodes.new("ShaderNodeTexImage")
    tex.image = detail
    normal = graph.nodes.new("ShaderNodeNormalMap")
    normal.uv_map = "UVMap"
    graph.put(tex.outputs["Color"],normal.inputs["Color"])
    graph.put(normal.outputs["Normal"],graph.shader.inputs["Normal"])
    if occlusion:
        # Blender's glTF exporter reads Ambient Occlusion from this named node group.
        settings = bpy.data.node_groups.get("glTF Material Output")
        if settings is None:
            settings = bpy.data.node_groups.new("glTF Material Output","ShaderNodeTree")
            settings.interface.new_socket(name="Occlusion",in_out="INPUT",socket_type="NodeSocketFloat")
        sink = graph.nodes.new("ShaderNodeGroup")
        sink.node_tree = settings
        graph.put(split.outputs["Red"],sink.inputs["Occlusion"])
