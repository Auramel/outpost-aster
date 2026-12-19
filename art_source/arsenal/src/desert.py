"""Operator armor finish in linear RGB, shared with scripts/turret_meshes.gd."""
import struct
import zlib

# Sun-bleached ceramic over the darker metal and armor used by the turrets.
SAND = (.46, .318, .171, .42, .53)
DUNE = (.318, .211, .118, .47, .55)
SHELL = (.20333, .13411, .08472, .61, .50)
ARMOR = (.1257, .0834, .0608, .62, .50)
IRON = (.0597, .0452, .0373, .63, .49)
STEEL = (.2454, .1922, .135, .69, .43)
COATS = {
    'Shield': SAND, 'Slate': SHELL, 'Storm': DUNE, 'Tempest': SAND,
    'Anodized': IRON, 'Basalt': IRON, 'Parker': IRON,
    'Tinted ceramic': SAND, 'Manganese': STEEL, 'Smoked metal': ARMOR,
    'Machined': STEEL,
}


def apply(mats):
    """Retain the original lights, glass, markings, rubber and bare moving parts."""
    for name in mats:
        coat = COATS.get(name.removesuffix(' Edge'))
        if coat is None:
            continue
        r, g, b, metal, rough = coat
        if name.endswith(' Edge'):
            # Lighter exposed alloy on the authored chamfers.
            r, g, b = [v * .62 + alloy * .38 for v, alloy in zip((r, g, b), (.38, .32, .24))]
            metal += .08
            rough -= .065
        mats[name] = [r, g, b, metal, rough, mats[name][-1]]


def coat_materials(materials):
    """Apply the runtime coating to editable Blender surfaces as well."""
    palette = {m.name: [*m.diffuse_color[:3], 0, 0, 0] for m in materials}
    apply(palette)
    for mat in materials:
        if mat.name.removesuffix(' Edge') not in COATS:
            continue
        r, g, b, metal, rough, _ = palette[mat.name]
        node = next(n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
        mat.diffuse_color = (r, g, b, 1.)
        node.inputs['Base Color'].default_value = mat.diffuse_color
        node.inputs['Metallic'].default_value = metal
        node.inputs['Roughness'].default_value = rough
        # The studio library mixes two coat tones through a noise mask, then
        # adds worn metal. Update the pigments without replacing the wear.
        color = node.inputs['Base Color']
        if color.is_linked:
            wear = color.links[0].from_node
            if wear.type == 'MIX_RGB' and wear.inputs[1].is_linked:
                pigment = wear.inputs[1].links[0].from_node
                if pigment.type == 'MIX_RGB':
                    for socket, scale in zip(pigment.inputs[1:3], (.68, 1.32)):
                        socket.default_value = (r*scale, g*scale, b*scale, 1.)
                    wear.inputs[2].default_value = (.39, .335, .273, 1.)



def png(image):
    """RGB8, with a left predictor to reduce the size of tiled maps."""
    def chunk(tag, data):
        return struct.pack('>I',len(data))+tag+data+struct.pack('>I',zlib.crc32(tag+data))
    h,w,_ = image.shape
    rows = image.copy()
    rows[:,1:] -= image[:,:-1]
    stream = b''.join(b'\x01'+r.tobytes() for r in rows)
    return (b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))
            +chunk(b'IDAT',zlib.compress(stream,4))+chunk(b'IEND',b''))
