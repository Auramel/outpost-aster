"""Rebake the R2 game meshes in object space. Run with Blender's Python (NumPy, OIIO)."""
import argparse
import json
from pathlib import Path
import struct
import subprocess
import tempfile

import numpy as np
from numpy import sin, cos, arctan2, clip
import OpenImageIO as oiio

from rig_motion import RIGS, refine


ROOT = Path(__file__).resolve().parents[3]
BASE = '344a711'
TEMP = ROOT / '.tools/tmp/fauna-natural'

# Build the active R2 set even if a destination GLB is missing. The source
# revision and the artist's archive also contain retired models.
MODELS = {
    'anubis': RIGS,
    'fauna': ('ground','flyer','tank','catapult','kamikaze','transporter','ram','shooter','super_tank'),
}


def attribute(g, data, index):
    a = g['accessors'][index]
    v = g['bufferViews'][a['bufferView']]
    dim = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}[a['type']]
    dtype = {5123: '<u2', 5125: '<u4', 5126: '<f4'}[a['componentType']]
    assert 'byteStride' not in v
    return np.frombuffer(data, dtype, a['count'] * dim,
                         v.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, dim)


def islands(p, triangles):
    # glTF splits vertices at UV seams. Weld positions only for component labels.
    unique, ix = np.unique(p, axis=0, return_inverse=True)
    faces = ix.ravel()[triangles]
    labels = np.arange(len(unique))
    while True:
        prev = labels.copy()
        np.minimum.at(labels, faces, labels[faces].min(axis=1, keepdims=True))
        labels = labels[labels]
        if np.array_equal(prev, labels):
            break
    ids = labels[ix.ravel()]
    for group in np.unique(ids):
        yield ids == group


def lens(p):
    # Tuck the lens under the brow. Keep the rear corner under the eye socket.
    mid = (p.max(0) + p.min(0)) * .5
    x, y, z = (p - mid).T
    width, height, length = np.ptp(p, axis=0)
    return mid + np.column_stack((x * .88 - np.sign(mid[0]) * width * .042,
        y * (.54 - .34 * (z / length)**2) + height * (.15 + .22 * z / length), z * 1.03))


def anatomy(kind, part, p):
    x, y, z = p.T
    if part == 'CoreMesh':
        # The horn points up and forward, along (0, 1, -1).
        h, v = (y-z)*.707107, (y+z)*.707107
        theta = arctan2(v, x)
        ridge = cos(6 * theta + 2.8 * h)
        taper = .81 - .39 * h + .115 * ridge + .047 * sin(3*theta)
        u = h * 1.31
        return np.column_stack((x*taper, (v*taper+u)*.707107, (v*taper-u)*.707107))
    if part == 'SacMesh':
        # Contract the tissue between the six existing ribs, leaving the ribs proud.
        r = .89 - .061*cos(28*z + .7 - 2.4*y) + .038*sin(12*z + 4*y)
        return np.column_stack((x*r, .14 + (y-.14)*(.87 + .07*sin(28*z+1.6*x)), z))
    if part == 'EggMesh':
        r = .86 + .58*y + .102*cos(5*arctan2(z,x) + 2*y) + .026*sin(26*y)
        return np.column_stack((x*r, y*1.16 - .022, z*r - .42*y*y))
    if kind == 'kamikaze' and part == 'TailMesh':
        u = clip(z / 1.20, 0, 1)
        return np.column_stack((x*(.96-.19*u), y*(1.-.20*u)-.24*u*u, z*(1.+.14*u)))
    if part == 'RockMesh':
        # Fracture planes across the two broad faces of the carried stone.
        return np.column_stack((x + .08*z, y*.87+.18*x-.09*z, z+.105*sin(6*x+3*y)))
    return p


def sculpt(kind, part, p, normal, tangent, select, deform):
    before = p[select].copy()
    after = deform(before)
    if np.array_equal(before, after):
        return
    # Carry the shading frame along the deformation without smoothing across UV cuts.
    axes = np.eye(3, dtype=np.float32)*.0001
    j = np.stack([(deform(before + a)-deform(before - a))/.0002 for a in axes], axis=2)
    assert np.min(np.linalg.det(j)) > 0, (kind, part)
    n = np.linalg.solve(j.transpose(0,2,1), normal[select,:,None])[:,:,0]
    t = (j @ tangent[select,:3,None])[:,:,0]
    normal[select] = n / np.linalg.norm(n, axis=1, keepdims=True)
    tangent[select,:3] = t / np.linalg.norm(t, axis=1, keepdims=True)
    p[select] = after


def raster(uv, faces, attrs, size):
    # Tile by triangle bounds to avoid allocating a full atlas per island.
    tri = uv[faces] * size - .5
    lo = np.floor(tri.min(1)).astype(int)
    wh = np.ceil(tri.max(1)).astype(int) - lo + 1
    bins = np.ceil(np.log2(wh)).astype(int)
    groups = bins[:,0] * 32 + bins[:,1]
    for code in np.unique(groups):
        idx = np.nonzero(groups == code)[0]
        w, h = wh[idx].max(0)
        dy, dx = np.indices((h, w), dtype=np.int32).reshape(2, -1)
        batch = max(1, 200000 // (w*h))
        for start in range(0, len(idx), batch):
            ids = idx[start:start+batch]
            a, b, c = tri[ids].transpose(1,0,2)
            ex, ey = (b-a).T
            fx, fy = (c-a).T
            det = ex*fy - ey*fx
            det[abs(det) < 1e-8] = np.inf
            col = lo[ids,0,None] + dx
            row = lo[ids,1,None] + dy
            x, y = col - a[:,0,None], row - a[:,1,None]
            u = (x*fy[:,None]-y*fx[:,None])/det[:,None]
            v = (y*ex[:,None]-x*ey[:,None])/det[:,None]
            hit = (u>=0) & (v>=0) & (u+v<=1) & np.isfinite(det[:,None])
            ii, jj = np.where(hit)
            if not len(ii):
                continue
            corners = attrs[faces[ids[ii]]]
            u, v = u[hit,None], v[hit,None]
            points = corners[:,0]*(1-u-v) + corners[:,1]*u + corners[:,2]*v
            yield row[ii,jj] % size, col[ii,jj] % size, points


def relief(kind, part, points):
    x, y, z, nx, ny, nz, eye = points.T
    a = abs(x)
    # Pigment follows growth rather than UV seams or screen coordinates.
    s = 1. if kind not in ('tank','super_tank','reaper','starbreaker','thunderwing') else .68
    q = s*(z - .74*a + .34*y)
    grain = sin(s*(31*a-43*z+37*y)) * sin(s*(17*z+53*y+21*a))
    veins = sin(44*q + 2*sin(13*s*a) + .53*grain)
    marbling = sin(9*q + 1.4*sin(5*s*y+2*q) + .33*grain)
    saddle = clip(.48-.77*marbling+.15*veins, 0, 1)
    lip = clip((.24-abs(marbling+.23))*3.8, 0, 1)
    stain = .92 - .225*saddle + .045*grain + .03*veins + .15*lip
    # Hardened leading edge, paler scuffing on ridges, deep sutures underneath.
    stain *= .95 + .095*ny + .038*abs(nx)
    tint = np.column_stack((stain*1.052, stain*1.014, stain*1.01))
    rough = 6 + 9*saddle + 5*grain - 12*lip
    if part in ('JawMesh','SickleMesh','QuillsMesh','ForkMesh','NeedleMesh'):
        tint *= np.array([.88, .91, .99])
        rough -= 14
    if part == 'SacMesh':
        pleat = (1 - cos(28*z+.7-2.4*y))*.5
        tint *= (.57 + .52*pleat + .15*grain)[:,None]
        rough -= 22
    if part == 'EggMesh' or part == 'CoreMesh':
        if part == 'EggMesh':
            theta, h = arctan2(z+.42*y*y,x), y
            ribs = 5*theta + 1.8*h
            tint *= np.array([.73,.63,.54])
        else:
            theta, h = arctan2((y+z)*.707107,x), (y-z)*.707107
            ribs = 6*theta + 2.14*h
        flank = cos(ribs+.17*grain)
        tint *= (.76+.26*flank+.09*sin(32*h+grain))[:,None]
        rough -= 22
    if kind == 'kamikaze' and part == 'TailMesh':
        tint *= np.array([.935,.84,.83])
        rough -= 12
    if part == 'RockMesh':
        tint[:] = .91 + .095*grain[:,None]
        rough[:] = 18
    tint[eye>.5] = [1.,1.,1.]
    rough[eye>.5] = -70
    return np.column_stack((tint,rough))


def bake(kind, g, data, paint, orm):
    rgb = paint[:,:,:3].astype(np.float32)
    red, green, blue = rgb.transpose(2,0,1)
    # Desaturate the old bright lens pigment including the atlas gutters.
    eyes = clip((green - 1.84*blue - 7.)/35.,0,1) * clip((green-.526*red)/18.,0,1)
    if kind == 'starbreaker':
        organ = clip((blue-red)/28.,0,1)
        ferric = np.stack((.86*green,.415*green,.29*green),axis=-1)
        rgb += (ferric-rgb)*organ[:,:,None]
    lens_rgb = np.stack((.39*red,.29*green,.15*green),axis=-1)
    rgb += (lens_rgb-rgb)*eyes[:,:,None]
    # One packed PBR set per species, no new surfaces or texture lookups in battle.
    size = rgb.shape[0]
    mask = np.zeros((size,size,4), np.float32)
    eye_count = 0
    for m in g['meshes']:
        part = m['name']
        prim, = m['primitives']
        if prim['material'] != 0:
            continue
        a = prim['attributes']
        p, normal, uv, tangent = (attribute(g,data,a[key]) for key in
                                  ('POSITION','NORMAL','TEXCOORD_0','TANGENT'))
        faces = attribute(g,data,prim['indices']).reshape(-1,3)
        labels = np.zeros((len(p),1),np.float32)
        if part in ('BodyMesh','ProwMesh'):
            u,v = (np.int32(uv*size)%size).T
            for island in islands(p,faces):
                if eyes[v[island],u[island]].mean() > .47 and np.mean(p[island,2]) < -.15:
                    labels[island] = 1.
                    sculpt(kind,part,p,normal,tangent,island,lens)
                    eye_count += 1
        sculpt(kind, part, p, normal, tangent, slice(None), lambda xyz: anatomy(kind, part, xyz))
        acc = g['accessors'][a['POSITION']]
        acc.update(min=p.min(0).tolist(), max=p.max(0).tolist())
        for row,col,points in raster(uv,faces,np.hstack((p,normal,labels)),size):
            mask[row,col] = relief(kind, part, points)
    print(kind, 'lenses', eye_count, flush=True)
    if eye_count != 2:
        raise ValueError(f'Expected two eyes for {kind}, found {eye_count}')
    # Carry surface data into texel padding so mip levels keep the painted borders.
    for _ in range(4):
        blank = mask[:,:,0] == 0
        for axis, step in ((0,1),(0,-1),(1,1),(1,-1)):
            fill = blank & ~np.roll(blank,step,axis)
            y,x = np.where(fill)
            mask[y,x] = mask[(y-step*(axis==0))%size,(x-step*(axis==1))%size]
    mask[mask[:,:,0]==0,:3] = 1.
    paint[:,:,:3] = clip(rgb*mask[:,:,:3]+.5,0,255)
    orm[:,:,1] = clip(orm[:,:,1]+mask[:,:,3],46,252)


def compile_model(path, run_motion):
    source = subprocess.check_output(['git','show',f'{BASE}:{path.relative_to(ROOT)}'],cwd=ROOT)
    length = struct.unpack_from('<I',source,12)[0]
    g = json.loads(source[20:20+length])
    data = bytearray(source[28+length:])
    images = {}
    with tempfile.TemporaryDirectory(dir=TEMP) as tmp:
        for i in (1,2):
            view = g['bufferViews'][g['images'][i]['bufferView']]
            f = Path(tmp)/'map.png'
            start = view.get('byteOffset',0)
            f.write_bytes(data[start:start+view['byteLength']])
            inp = oiio.ImageInput.open(str(f))
            images[i] = inp.read_image(format=oiio.UINT8).copy()
            inp.close()
        bake(path.stem, g, data, images[2], images[1])
        new = {}
        for i,pixels in images.items():
            f = Path(tmp)/'baked.png'
            out = oiio.ImageOutput.create(str(f))
            h,w,c = pixels.shape
            spec = oiio.ImageSpec(w,h,c,oiio.UINT8)
            spec.attribute('png:compressionLevel',7)
            if not (out.open(str(f),spec) and out.write_image(pixels) and out.close()):
                raise OSError(f'Cannot write {path.stem} PBR map {i}: {out.geterror()}')
            new[g['images'][i]['bufferView']] = f.read_bytes()
    if run_motion and path.parent.name == 'anubis':
        refine(path.stem,g,data)
    result = bytearray()
    for i,view in enumerate(g['bufferViews']):
        start = view.get('byteOffset',0)
        content = new[i] if i in new else data[start:start+view['byteLength']]
        view.update(byteOffset=len(result),byteLength=len(content))
        result.extend(content)
        result.extend(bytes(-len(result)%4))
    g['buffers'][0]['byteLength'] = len(result)
    header = json.dumps(g,separators=(',',':'),ensure_ascii=False).encode()
    header += b' '*(-len(header)%4)
    return (struct.pack('<4sIII4s',b'glTF',2,28+len(header)+len(result),len(header),b'JSON')
            + header + struct.pack('<I4s',len(result),b'BIN\0') + result)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('species',nargs='*')
    parser.add_argument('--inspect',action='store_true',help='Test the mesh bake under .tools without retiming')
    args = parser.parse_args()
    unknown = set(args.species).difference(*MODELS.values())
    if unknown:
        parser.error('Unknown game family: ' + ', '.join(sorted(unknown)))
    TEMP.mkdir(parents=True,exist_ok=True)
    for folder, families in MODELS.items():
        for family in families:
            if not args.species or family in args.species:
                file = ROOT/'assets/art/models'/folder/(family+'.glb')
                dest = TEMP/file.name if args.inspect else file
                dest.write_bytes(compile_model(file,not args.inspect))
