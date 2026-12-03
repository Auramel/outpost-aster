"""Metre-scale enamel, exposed alloys and working surfaces for the fleet."""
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
        self.material["fleet_detail"] = 0.0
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

    def math(self, operation, a, b, label, at):
        node = self.node("ShaderNodeMath", label, at)
        node.operation = operation
        self.assign(node.inputs[0], a)
        if b is not None:
            self.assign(node.inputs[1], b)
        return node.outputs[0]

    def grain(self, scale, normal_distance, anisotropy=None):
        coordinates = self.coord
        if anisotropy:
            vector = self.node("ShaderNodeVectorMath", "Tool direction", (-1430, 620))
            vector.operation = "MULTIPLY"
            self.links.new(self.coord, vector.inputs[0])
            vector.inputs[1].default_value = anisotropy
            coordinates = vector.outputs[0]
        grain = self.noise(coordinates, scale, 2.2, "Fine tool and coating texture", (-1130, 620))
        bump = self.node("ShaderNodeBump", "Fine surface relief", (-620, 560))
        bump.inputs["Strength"].default_value = .29
        bump.inputs["Distance"].default_value = normal_distance
        self.links.new(grain, bump.inputs["Height"])
        return grain, bump.outputs["Normal"]

    def dust(self, grain, strength):
        occlusion = self.node("ShaderNodeAmbientOcclusion", "Dust in tight internal edges", (-1430, -490))
        occlusion.samples = 8
        occlusion.inputs["Distance"].default_value = .028
        density = self.range(occlusion.outputs["AO"], (.37, .82), (strength, 0),
                             "Crease dust", (-1140, -500))
        deposits = self.noise(self.coord, 46, 1.7, "Interrupted deposits", (-1420, -745))
        breakup = self.range(deposits, (.36, .73), (.12, 1.0), "Broken deposition", (-1120, -735))
        grains = self.range(grain, (.26, .72), (.51, 1.0), "Loose particles", (-1110, -970))
        amount = self.multiply(density, breakup, "Dust confined to protected areas", (-875, -540))
        return self.multiply(amount, grains, "Visible granular deposits", (-640, -567))

    def worn_edge(self):
        fractures = self.noise(self.coord, 65, 2.1, "Broken paint boundaries", (-1420, -1230))
        peaks = self.range(fractures, (.557, .716), (0.0, .86), "Individual splinters", (-1140, -1210))
        handling = self.noise(self.coord, 26, 1.7, "Intermittent strikes at the edge", (-1410, -1470))
        exposure = self.range(handling, (.41, .69), (.03, 1.0), "Exposed sections", (-1130, -1440))
        return self.multiply(peaks, exposure, "Chip mask on assigned working bevel", (-850, -1225))

    def contact_finish(self):
        coordinate = self.node("ShaderNodeSeparateXYZ", "Height on turned race", (-1455, -1220))
        self.links.new(self.coord, coordinate.inputs[0])
        circumferential = self.math("MULTIPLY", coordinate.outputs["Z"], 178,
                                   "Circumferential tool marks", (-1260, -1180))
        band = self.math("SINE", circumferential, None, "Turned striation", (-1060, -1180))
        track = self.range(band, (.41, .96), (.0, 1.), "Narrow contact bands", (-860, -1180))
        interruptions = self.noise(self.coord, 19, 2.2, "Broken contact around race", (-1450, -1470))
        broken = self.range(interruptions, (.37, .73), (.05, .83), "Intermittent polishing", (-1170, -1440))
        return self.multiply(track, broken, "Variation along working race", (-620, -1220))

    def apply(self, color, rough, metal, normal):
        for socket,val in (("Base Color",color),("Roughness",rough),("Metallic",metal),("Normal",normal)):
            self.assign(self.shader.inputs[socket],val)
        return self.material


def paint(name, color, edge=False, marking=None, detail=.86, dust_strength=.25):
    s = Surface(name, color, .025, .61, .02)
    s.material["fleet_detail"] = detail if not edge else .39
    grain, normal = s.grain(54, .00115)
    finish = s.noise(s.coord, 31, 2.5, "Sprayed enamel mottling", (-1410, 275))
    tone = s.range(finish, (.29, .75), (.02, .76), "Small variations in the coat", (-1115, 277))
    tint = tuple(min(channel * 1.21 + .002, 1.0) for channel in rgb(color)[:3]) + (1.0,)
    base = s.color(rgb(color), tint, tone, "Graphite enamel", (-150, 275))
    gloss = s.range(grain, (.23, .79), (.53, .70), "Orange-peel roughness", (-250, 12))
    metal = .025
    if marking:
        base = stripes(s, base, *marking)
    if edge:
        chips = s.worn_edge()
        base = s.color(base, rgb("66635c"), chips, "Exposed primer and substrate", (135, 287))
        gloss = s.color(gloss, .70, chips, "Oxidised chips", (138, 32))
        metal = s.range(chips, (0.0, .84), (.025, .43), "Exposed metal at chipped points", (145, -190))
    dust = s.dust(grain, dust_strength)
    base = s.color(base, rgb("746853"), dust, "Fine mineral deposits", (644, 294))
    gloss = s.color(gloss, .82, dust, "Dry deposits", (647, 38))
    metal = s.color(metal, .0, dust, "Dust attenuates metallic response", (648, -190))
    return s.apply(base, gloss, metal, normal)


def steel(name, color, metal, rough, edge=False, race=False, dust_strength=.18):
    s = Surface(name, color, metal, rough, .0)
    s.material["fleet_detail"] = .50 if not race else .61
    grain, normal = s.grain(1.0, .0009, (54, 17, 58))
    polish = s.contact_finish() if race else s.range(grain, (.53, .79), (.0, .43),
                                                         "Lengthwise polished areas", (-930, 200))
    base = s.color(rgb(color), rgb("737272" if race else "77736d"), polish,
                   "Bright exposed machining", (-169, 257))
    gloss = s.range(grain, (.21, .78), (rough-.045, rough+.085), "Uneven steel roughness", (-224, 31))
    gloss = s.color(gloss, max(rough - .19, .29), polish, "Interrupted working highlight", (192, 37))
    if edge:
        marks = s.worn_edge()
        base = s.color(base, rgb("878176"), marks, "Tool-polished marks", (128, 265))
    dust = s.dust(grain, dust_strength)
    base = s.color(base, rgb("696154"), dust, "Dry dirt beside seal", (651, 283))
    gloss = s.color(gloss, .78, dust, "Matt dirt", (657, 39))
    metallic = s.color(metal, .0, dust, "Dirt masks steel", (654, -211))
    return s.apply(base, gloss, metallic, normal)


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
    rubber.material["fleet_detail"] = .22
    _, normal = rubber.grain(62, .0011)
    rubber.links.new(normal,rubber.shader.inputs["Normal"])
    return {
        "armor": paint("Naval paint · dark graphite enamel","2c3136"),
        "chamfer": paint("Naval paint · localized chipped chamfers","2c3136",True),
        "stripe_base": paint("Naval paint · chevrons on base plate","292e34",
                             marking=((-.155,.113),(1.063,1.155),1.034,.082)),
        "stripe_max": paint("Naval paint · chevrons on reinforced shield","292e34",
                            marking=((-.096,.277),(1.120,1.208),1.204,.102)),
        "bearing": steel("Steel · turned bearing and forged hardware","41464a",.78,.53),
        "bearing_edge": steel("Steel · bearing contact rim","575b5c",.86,.42,True),
        "dark": steel("Steel · closed blackened mechanisms","24282a",.48,.65),
        "steel": steel("Steel · brushed barrels and guide rods","53595b",.82,.45),
        "race": steel("Steel · swept azimuth working track", "464b4f", .81, .56, race=True),
        "marking": paint("Ochre · worn identification paint", "b08932", detail=.29),
        "rubber": rubber.material,
        "lens": glass.material,
        "aux": auxiliary.material,
        "signal": emitter.material,
        "radar": paint("Ceramic · ochre array tiles","8b702f",detail=.12),
        "coated_rim": paint("Naval paint · replaced slate armor panel","30353a"),
    }
