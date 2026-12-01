"""Surface materials for the base T-1 review in Blender Cycles."""
import bpy


def rgb(code):
    values = (int(code[i:i+2],16)/255 for i in (0,2,4))
    return (*(v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4 for v in values),1)


class Surface:
    def __init__(self, name, color, metal, rough, coat=0):
        self.material = bpy.data.materials.new(name)
        self.material.use_nodes = True
        self.material.diffuse_color = rgb(color)
        self.material.metallic = metal
        self.material.roughness = rough
        self.nodes = self.material.node_tree.nodes
        self.links = self.material.node_tree.links
        self.shader = self.nodes["Principled BSDF"]
        self.shader.location = (1120,340)
        self.nodes["Material Output"].location = (1480,340)
        self.shader.inputs["Base Color"].default_value = rgb(color)
        self.shader.inputs["Metallic"].default_value = metal
        self.shader.inputs["Roughness"].default_value = rough
        self.shader.inputs["Coat Weight"].default_value = coat
        self.shader.inputs["Coat Roughness"].default_value = .25
        self.coord = self.node("ShaderNodeTexCoord","Local part coordinates",(-1430,380)).outputs["Object"]

    def node(self, kind, label, position):
        n = self.nodes.new(kind)
        n.label = label
        n.location = position
        return n

    def assign(self, dst, val):
        if isinstance(val,bpy.types.NodeSocket):
            self.links.new(val,dst)
        elif dst.type == "RGBA" and isinstance(val, (float, int)):
            dst.default_value = (val,val,val,1.0)
        else:
            dst.default_value = val

    def multiply(self, a, b, label, at):
        n = self.node("ShaderNodeMath",label,at)
        n.operation = "MULTIPLY"
        self.assign(n.inputs[0],a)
        self.assign(n.inputs[1],b)
        return n.outputs[0]

    def range(self, value, bounds, limits, label, at):
        n = self.node("ShaderNodeMapRange",label,at)
        self.assign(n.inputs["Value"],value)
        n.inputs["From Min"].default_value,n.inputs["From Max"].default_value = bounds
        n.inputs["To Min"].default_value,n.inputs["To Max"].default_value = limits
        return n.outputs[0]

    def noise(self, coord, scale, detail, label, at):
        n = self.node("ShaderNodeTexNoise",label,at)
        self.assign(n.inputs["Vector"],coord)
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        return n.outputs["Fac"]

    def color(self, a, b, mask, label, at):
        n = self.node("ShaderNodeMixRGB",label,at)
        self.assign(n.inputs[0],mask)
        self.assign(n.inputs[1],a)
        self.assign(n.inputs[2],b)
        return n.outputs[0]

    def micro_finish(self, amount, brushed, grain_distance):
        grain = self.noise(self.coord,420,1.9,"Coating or steel micrograin",(-1120,580))
        base_bump = self.node("ShaderNodeBump","Normal · fine grain",(-520,560))
        base_bump.inputs["Strength"].default_value = .20
        base_bump.inputs["Distance"].default_value = grain_distance
        self.links.new(grain,base_bump.inputs["Height"])
        if not amount:
            return grain,base_bump.outputs[0],0.0
        stretch = self.node("ShaderNodeVectorMath","Stretch along machining direction",(-1160,230))
        stretch.operation = "MULTIPLY"
        self.links.new(self.coord,stretch.inputs[0])
        stretch.inputs[1].default_value = (146,10,113) if brushed else (132,17,172)
        line = self.noise(stretch.outputs[0],1.0,1.5,"Hairline surface abrasion",(-945,230))
        short = self.noise(self.coord,47,1.2,"Broken scratch lengths",(-945,-105))
        length = self.range(short,(.52,.68),(.0,1.0),"Cut individual lines into short marks",(-700,-85))
        peak = self.range(line,(.66,.758),(.0,amount),"Select sparse fine scratches",(-700,242))
        scratch = self.multiply(length,peak,"Sparse scratches",(-470,190))
        relief = self.node("ShaderNodeBump","Normal · shallow cut lines",(-205,490))
        relief.invert = True
        relief.inputs["Strength"].default_value = .37
        relief.inputs["Distance"].default_value = .0020
        self.links.new(base_bump.outputs[0],relief.inputs["Normal"])
        self.links.new(scratch,relief.inputs["Height"])
        return grain,relief.outputs[0],scratch

    def dust(self, grain, strength):
        occlusion = self.node("ShaderNodeAmbientOcclusion","Short-range cavity mask",(-1080,-495))
        occlusion.samples = 8
        occlusion.inputs["Distance"].default_value = .085
        density = self.range(occlusion.outputs["AO"],(.27,.79),(strength,0),"Dust only in joints and recesses",(-810,-500))
        particulate = self.range(grain,(.30,.72),(.72,1.0),"Fine dust grains",(-810,-755))
        return self.multiply(density,particulate,"Localized accumulation",(-535,-520))

    def apply(self, color, rough, metal, normal):
        for socket,val in (("Base Color",color),("Roughness",rough),("Metallic",metal),("Normal",normal)):
            self.assign(self.shader.inputs[socket],val)
        return self.material


def paint(name, color, edge=False, marking=None):
    s = Surface(name,color,.035,.54,.07)
    grain, normal, scratches = s.micro_finish(.37,False,.0011)
    base = s.color(rgb(color),rgb("55534d"),scratches,"Subtle cut highlights",(-163,272))
    if marking:
        base = stripes(s, base, *marking)
    metal = .035
    rough = s.range(grain,(.16,.83),(.49,.61),"Paint roughness variation",(-155,17))
    if edge:
        fractured_noise = s.noise(s.coord,162,2.1,"Fractures within machined chamfers",(-1160,-945))
        local = s.range(s.noise(s.coord,11,2,"Local contact zones",(-1160,-1208)),(.39,.66),(.04,.95),
                        "Wear gathers at individual corners",(-903,-1201))
        fractures = s.range(fractured_noise,(.568,.735),(0,.96),"Breaks along the chamfer",(-905,-938))
        fractures = s.multiply(fractures,local,"Isolated edge loss",(-654,-938))
        base = s.color(base,rgb("847d6e"),fractures,"Exposed metal within chips",(106,310))
        metal = s.range(fractures,(0,.91),(.035,.83),"Metal revealed beneath paint",(103,-934))
        # A stripped chip is rough with oxidation and slightly raised at its boundary.
        chip = s.node("ShaderNodeBump","Normal · minute lip at paint loss",(113,573))
        chip.invert = True
        chip.inputs["Strength"].default_value = .30
        chip.inputs["Distance"].default_value = .0011
        s.links.new(normal,chip.inputs["Normal"])
        s.links.new(fractures,chip.inputs["Height"])
        normal = chip.outputs[0]
    dust = s.dust(grain,.39)
    base = s.color(base,rgb("81705a"),dust,"Dust retained in recesses",(606,312))
    rough = s.color(rough,.84,dust,"Dust raises roughness",(606,20))
    metal = s.color(metal,.0,dust,"Dust masks metallic response",(605,-244))
    return s.apply(base,rough,metal,normal)


def steel(name, color, metal, rough, edge=False):
    s = Surface(name,color,metal,rough,.04)
    grain, normal, scratches = s.micro_finish(.50,True,.00085)
    base = s.color(rgb(color),rgb("827c71"),scratches,"Exposed hairlines",(-165,272))
    if edge:
        base = s.color(base,rgb("8d8377"),.20,"Tool-worn contact rim",(120,310))
    dust = s.dust(grain,.29)
    base = s.color(base,rgb("776757"),dust,"Seal and joint dust",(590,305))
    roughness = s.range(grain,(.18,.88),(rough-.045,rough+.095),"Metal roughness",(-120,25))
    roughness = s.color(roughness,.78,dust,"Dust raises roughness",(590,20))
    metallic = s.color(metal,0,dust,"Dust masks metallic response",(590,-260))
    return s.apply(base,roughness,metallic,normal)


def stripes(s, base, y_bounds, z_bounds, minimum_side, pitch):
    split = s.node("ShaderNodeSeparateXYZ","Face coordinates",(-1410,-1575))
    s.links.new(s.coord,split.inputs[0])
    x,y,z = split.outputs
    def math(operation,a,b,label,at):
        node = s.node("ShaderNodeMath",label,at)
        node.operation = operation
        s.assign(node.inputs[0],a)
        if b is not None:
            s.assign(node.inputs[1],b)
        return node.outputs[0]
    def in_range(v,bounds,row):
        lo = math("GREATER_THAN",v,bounds[0],"Stencil lower limit",(-1188,row))
        hi = math("LESS_THAN",v,bounds[1],"Stencil upper limit",(-1188,row-170))
        return s.multiply(lo,hi,"Stencil bounds",(-935,row))
    side = math("ABSOLUTE",x,None,"Mirror to opposite cheek",(-1188,-1575))
    sides = math("GREATER_THAN",side,minimum_side,"Paint only on the outward armor",(-940,-1575))
    yz = s.multiply(in_range(y,y_bounds,-1760),in_range(z,z_bounds,-2110),"Rectangular stencil",(-655,-1840))
    clipped = s.multiply(sides,yz,"Front stencil panel only",(-440,-1770))
    slant = math("MULTIPLY",z,.61,"Diagonal stroke",(-1188,-2460))
    stagger = math("ADD",y,slant,"Stroke phase",(-970,-2460))
    wrapped = math("PINGPONG",stagger,pitch*.5,"Repeat at technical stripe pitch",(-740,-2455))
    bar = math("GREATER_THAN",wrapped,pitch*.235,"Individual yellow stripes",(-520,-2455))
    mask = s.multiply(clipped,bar,"Masked technical yellow",(-235,-1860))
    speck = s.noise(s.coord,270,1.1,"Tiny transfer wear within paint",(-710,-2640))
    erosion = s.range(speck,(.36,.74),(.99,.52),"Sparse rubbed stencil edges",(-442,-2630))
    amount = s.multiply(mask,erosion,"Worn stencil coverage",(-20,-1860))
    return s.color(base,rgb("be8b31"),amount,"Muted technical yellow",(341,318))


def optical_stack(name, inner, reflected, glow):
    s = Surface(name,inner,.12,.19,.41)
    s.shader.inputs["IOR"].default_value = 1.47
    s.shader.inputs["Specular IOR Level"].default_value = .29
    s.shader.inputs["Coat Tint"].default_value = rgb(reflected)
    s.shader.inputs["Coat Roughness"].default_value = .16
    angle = s.node("ShaderNodeLayerWeight","Optical multilayer coating",(-660,250))
    reflection = s.range(angle.outputs["Fresnel"],(.0,.73),(.04,.76),"Controlled angle-dependent color",(-420,282))
    tones = s.color(rgb(inner),rgb(reflected),reflection,"Glass absorption and coated reflection",(-180,285))
    s.links.new(tones,s.shader.inputs["Base Color"])
    s.shader.inputs["Emission Color"].default_value = rgb(reflected)
    s.shader.inputs["Emission Strength"].default_value = glow
    return s


def library():
    glass = optical_stack("Optics · blue objective and coated glass", "071e27", "237787", .32)
    auxiliary = optical_stack("Optics · passive ranging windows", "14121b", "434060", .025)
    emitter = Surface("Amber · service luminaire","a76223",.10,.35)
    emitter.shader.inputs["Emission Color"].default_value = rgb("ffc16a")
    emitter.shader.inputs["Emission Strength"].default_value = 1.95
    rubber = Surface("Seals and wrapped return lines","242629",.0,.73)
    _, normal, _ = rubber.micro_finish(0,False,.0014)
    rubber.links.new(normal,rubber.shader.inputs["Normal"])
    return {
        "armor": paint("Naval paint · dark graphite enamel","292e34"),
        "chamfer": paint("Naval paint · localized chipped chamfers","292e34",True),
        "stripe_base": paint("Naval paint · chevrons on base plate","292e34",
                             marking=((-.155,.113),(1.063,1.155),1.034,.082)),
        "stripe_max": paint("Naval paint · chevrons on reinforced shield","292e34",
                            marking=((-.096,.277),(1.120,1.208),1.204,.102)),
        "bearing": steel("Steel · turned bearing and forged hardware","464a51",.82,.43),
        "bearing_edge": steel("Steel · bearing contact rim","565a5e",.88,.37,True),
        "dark": steel("Steel · closed blackened mechanisms","1a2026",.59,.66),
        "steel": steel("Steel · brushed barrels and guide rods","62686a",.92,.29),
        "rubber": rubber.material,
        "lens": glass.material,
        "aux": auxiliary.material,
        "signal": emitter.material,
        "radar": paint("Ceramic · ochre array tiles","8b702f"),
        "coated_rim": paint("Naval paint · replaced slate armor panel","30353a"),
    }
