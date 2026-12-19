"""Operator armor finish in linear RGB, shared with scripts/turret_meshes.gd."""
import struct
import zlib

SHELL = (.20333, .13411, .08472, .61, .50)
ARMOR = (.1257, .0834, .0608, .62, .50)
IRON = (.0597, .0452, .0373, .63, .49)
STEEL = (.2454, .1922, .135, .69, .43)
COATS = {
    'Shield': SHELL, 'Slate': ARMOR, 'Storm': ARMOR, 'Tempest': SHELL,
    'Anodized': IRON, 'Basalt': IRON, 'Parker': IRON,
    'Tinted ceramic': SHELL, 'Manganese': STEEL, 'Smoked metal': ARMOR,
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
