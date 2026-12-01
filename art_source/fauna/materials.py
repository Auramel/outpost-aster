"""Pigment, cuticle microstructure, and translucent wing venation."""
from math import sqrt

import bpy
import numpy as np


def linear(hex_color):
    values = (int(hex_color[i:i+2],16)/255 for i in (0,2,4))
    return tuple(c/12.92 if c <= .04045 else ((c+.055)/1.055)**2.4 for c in values) + (1.0,)


PALETTES = {
    # Low, middle and high pigmentation; roughness range, micro-scale and relief.
    "shell": ("503620","85572f","b28755",.53,.71,47,.00145),
    "edge": ("594022","89592f","ad804a",.48,.67,51,.00130),
    "old_shell": ("3c291f","6c4a34","ac8157",.50,.77,43,.0016),
    "sinew": ("241409","4d301c","765739",.46,.69,74,.0011),
    "recess": ("1d120b","3e291b","6d492d",.52,.75,66,.0012),
    "horn": ("271810","704525","b78551",.40,.61,89,.00125),
    "eye": ("120d07","57330a","9b641b",.14,.28,215,.0005),
    "sac": ("522715","ac622b","c99242",.37,.57,73,.00091),
    "sac_vein": ("45241c","744020","94612f",.47,.61,102,.00072),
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


def cuticle(name):
    low, middle, high, rough_low, rough_high, size, relief = PALETTES[name]
    mat = bpy.data.materials.new("Cuticle · "+name)
    mat.use_nodes = True
    graph = Graph(mat)
    s = graph.shader
    coord = graph.nodes.new("ShaderNodeTexCoord").outputs["Object"]
    elongation = (.8,2.0,.62) if name in ("sinew","sac","sac_vein","horn") else (.92,1.10,1.36)
    bands = graph.vector("Oriented growth strata","MULTIPLY",coord,elongation)
    marbling = graph.noise("Pigment follows the growth strata",bands,5.9,3.8)
    fine = graph.noise("Cuticle grain",bands,size*3,2.5).outputs["Fac"]
    displaced = graph.vector("Irregular cell boundaries","SCALE",marbling.outputs["Color"],.042)
    warped = graph.vector("Distorted cell field","ADD",bands,displaced)
    cells = graph.nodes.new("ShaderNodeTexVoronoi")
    cells.feature = "DISTANCE_TO_EDGE"
    cells.label = "Cuticle microplates"
    graph.put(warped,cells.inputs["Vector"])
    cells.inputs["Scale"].default_value = size
    furrow = graph.range("Hairline channels",cells.outputs["Distance"],(.007,.065),(0.0,1.0))
    transitions = graph.range("Localized changes in pigmentation",marbling.outputs["Fac"],(.24,.75),(.01,.95))
    wet = name in ("sac","sac_vein","eye")
    tint = graph.tint("Deep and exposed pigmentation",transitions,linear(low),linear(middle))
    polish = graph.range("Mottling within the material",fine,(.47,.80),(0,.19 if not wet else .12))
    highlight = graph.tint("Fine color on exposed cuticle",polish,tint,linear(high))
    channels = graph.range("Contrast at cuticle seams",furrow,(0,1),(.61 if wet else .88,1))
    color = graph.tint("Partly obscured pigment in thick seams",channels,linear(low),highlight)
    roughness = graph.range("Microstructure roughness",fine,(.16,.83),(rough_low,rough_high))
    if name=="eye":
        s.inputs["IOR"].default_value = 1.50
        graph.put(highlight,s.inputs["Base Color"])
    else:
        graph.put(color,s.inputs["Base Color"])
        grain = graph.math("Skin micro-grain","MULTIPLY",fine,.075)
        step = graph.math("Recesses between plates","ADD",furrow,grain)
        graph.put(graph.bump(step,relief),s.inputs["Normal"])
    graph.put(roughness,s.inputs["Roughness"])
    s.inputs["Metallic"].default_value = 0.0
    graph.place_nodes()
    return mat


def library():
    result = {name:cuticle(name) for name in PALETTES}
    result["membrane"] = bpy.data.materials.new("Wing membrane awaiting maps")
    return result


def pack_image(name, pixels, directory, data=False):
    height,width,channels = pixels.shape
    image = bpy.data.images.new(name, width, height, alpha=channels==4)
    if data:
        image.colorspace_settings.name = "Non-Color"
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
    film = .54+.14*np.sin(x*18+y*13)*np.sin(x*7-y*11)+.13*(1-y)
    base = np.array(linear("987040")[:3])[None,None,:]*film[:,:,None]
    vein = np.array(linear("533218")[:3])[None,None,:]
    albedo = base*(1-mask[:,:,None]*.61)+vein*mask[:,:,None]*.61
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
