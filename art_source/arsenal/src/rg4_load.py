"""Blender generator for the RG-4 hand-held reload prop. Visual shell only."""
import json
from math import cos, sin, tau
from pathlib import Path
import struct

import bpy
import numpy as np


ROOT = Path(__file__).resolve().parents[3]
SOURCE = ROOT/'art_source/arsenal/blender/rg4_load.blend'
GLB = ROOT/'assets/art/models/arsenal/rg4_load.glb'
# A continuous outline in sculpt space. The sculpted underside of the closing
# medallion and the ochre bands are all part of one UV island.
PROFILE = [
    (-145,0), (-144.8,3), (-144,6), (-142.7,8.5), (-140,11.3),
    (-133,15.7), (-122,20.5), (-110,24.3), (-98,27.1), (-91,28.2),
    (-90,28.3), (-89.4,27.7), (-88.6,27.7), (-88,28.5), (-86,28.8),
    (-79,29.3), (-69,29.9), (-63,30), (-62.3,29), (-61,29), (-60.4,30.1),
    (-57.8,30.6), (-56.9,31.2), (-54.5,31.2), (-53.9,30.7), (-53.1,30.3),
    (-9,30.3), (-8.4,30.1), (-8,29.6), (-6.8,29.6), (-6.1,30.25),
    (-2,30.25), (5,30.25), (35,30.25), (75,30.25), (110,30.25), (112,30.25),
    (112.6,29.5), (114,29.5), (114.7,30.25), (116,30.25), (116.7,31.7),
    (118.6,31.7), (119.4,30), (121.3,30), (122.2,31.2), (123.5,31.8),
    (132.5,31.8), (134,31.2), (134.6,30), (136.4,30), (137.2,31.6),
    (141.5,31.6), (143.4,30.7), (144.6,29.3), (145,28.5), (145,25),
    (144.6,24), (143,23.5), (142.6,22.7), (142.6,21.5), (143,21.1),
    (143.6,20.6), (143.6,18), (143.1,17.4), (141.4,16.9), (141,16.4),
    (141,13.3), (141.7,12.7), (142,12.1), (142,10.5), (141.8,10),
    (141.1,9.3), (141,8.6), (141,0)]
CURVE = np.array(PROFILE, dtype='f')
DIST = np.r_[0,np.cumsum(np.linalg.norm(np.diff(CURVE,axis=0),axis=1))]
WIDTH = DIST[-1] + 4
ARC = 128
# Screens for the paint masks are drawn here, with no external font dependency.
TYPE = {
    'P':'1e1111111e1010', 'G':'1f101010101010', '-':'0000001f000000',
    '0':'0e11131519110e', '1':'040c040404040e', '2':'0e11010204081f',
    '4':'02060a121f0202', '7':'1f010204080808', '8':'0e11110e11110e'}


def maps():
    w, h = 1536, 768
    ax = ((np.arange(w,dtype='f')+.5)/w*WIDTH-2)
    x, r = (np.interp(ax,DIST,k)[None,:] for k in CURVE.T)
    angle = ((np.arange(h,dtype='f')+.5)/h-.25)[:,None]*tau
    rng = np.random.default_rng(4118)
    grain = rng.standard_normal((h,w),dtype='f')
    rgb = np.empty((h,w,3),dtype='f')
    rough = np.empty_like(grain)
    metal = np.empty_like(grain)
    relief = .022*grain
    def finish(where,tint,gloss=.51,m=.19):
        sel = np.broadcast_to(where,grain.shape)
        rgb[sel], rough[sel], metal[sel] = tint,gloss,m
    olive, coal, steel = (74,79,61), (38,40,41), (124,123,111)
    pale, amber = (222,215,181), (201,139,47)
    finish(True,olive)
    finish(x < -89,(48,54,49),.42,.39)
    finish(x < -133,coal,.37,.45)
    finish((x > -90)&(x < -88),steel,.33,.79)
    finish((x > -87)&(x < -78),amber)
    finish((x > -75)&(x < -73.3),amber)
    finish((x > -64)&(x < -54),coal,.35,.72)
    finish((x > -57.6)&(x < -55.4),steel,.33,.75)
    for p in (-7.6,113.1):
        finish(abs(x-p)<1.9,coal,.39,.45)
    finish((x>93)&(x<99),coal)
    finish(abs(x-96)<.7,amber)
    # Opposite sides use upright factory type in each viewing direction.
    ink = np.zeros_like(grain,dtype=bool)
    for side in (1,-1):
        # Viewing the opposite face reverses X only. Height stays upright.
        yy = np.arcsin(np.sin(angle))*30
        def stamp(label,center,z,d):
            left = center - 3*d*len(label)
            for i,ch in enumerate(label):
                xx = side*(x-center)+center-left-d*6*i
                ix = np.clip(np.floor(xx/d).astype(int),0,4)
                row = np.clip(np.floor((z-yy)/d+3.5).astype(int),0,6)
                code = np.frombuffer(bytes.fromhex(TYPE[ch]),dtype=np.uint8)
                ink[:] |= ((xx>=0)&(xx<5*d)&(abs(yy-z)<3.5*d)&
                           ((code[row]&(16>>ix))!=0)&(side*np.cos(angle)>0))
        stamp('PG-4',-31,3,1.58)
        stamp('04-8217',-31,-7,.83)
        finish((x>7)&(x<83)&(abs(yy-13)<.42)&(side*np.cos(angle)>0),pale)
        for k in range(3):
            finish((abs(x-72-6*k-yy*.38)<1.65)&(abs(yy)<6)&(side*np.cos(angle)>0),amber)
    finish(ink & (grain<2.2),pale,.56,.07)
    relief[ink] += .04
    # Satin graphite end ring, fluted ceramic edge and a recessed enamel badge.
    finish(x>115,coal,.38,.61)
    finish(((x>116.6)&(x<118.7)) | ((x>137)&(x<138.2)),steel,.32,.82)
    finish((x>122)&(x<134),(71,74,71),.42,.67)
    cap = (x>140)
    finish(cap & (r<30),steel,.34,.8)
    finish(cap & (r<24),coal,.41,.42)
    finish(cap & (r<21)&(r>17.7), (96,100,86),.47,.56)
    finish(cap & (r>12.2)&(r<13.2),amber)
    finish(cap & (r<9.5),(35,46,45),.33,.5)
    tick = cap & (r>25.4)&(r<28.4)&(np.cos(16*angle)>.53)
    finish(tick,coal,.41,.57)
    relief[tick] -= .34
    stripes = (cap & (r>18)&(r<21)&(np.cos(4*angle+1)>.38))
    finish(stripes,amber)
    star = cap & (r<3+5*np.cos(2*angle)**8) & (r>1.8)
    finish(star,pale,.38,.24)
    relief[star] += .1
    # Edge polish and wear in the paint, kept subtle on broad surfaces.
    polish = np.maximum(0,(grain-1.6)*.52) * (.25+.75*(metal>.48))
    streak = rng.normal(0,1,(h,1))
    fade = 2*np.sin(angle*5 + x/13) + 1.8*np.cos(3*angle - x/6) + streak
    rgb += (3.4*grain + fade + 36*polish)[:,:,None]
    rough += .031*grain-.14*polish
    dy,dx = np.gradient(relief)
    normal = np.stack((-dx,-dy,np.ones_like(dy)),axis=2)
    normal /= np.linalg.norm(normal,axis=2,keepdims=True)
    return rgb/255, normal*.5+.5, np.stack((np.ones_like(rough),rough,metal),axis=2)


def finish_material():
    mat = bpy.data.materials.new('RG4 | Enamel')
    mat.use_nodes = True
    tree = mat.node_tree
    bs = tree.nodes.get('Principled BSDF')
    for i, data in enumerate(maps()):
        h,w = data.shape[:2]
        name = ('Color','Normal','ORM')[i]
        tex = bpy.data.images.new('RG4_'+name,width=w,height=h,alpha=False)
        tex.colorspace_settings.name = 'Non-Color' if i else 'sRGB'
        pix = np.ones((h,w,4),dtype='f')
        pix[:,:,:3] = np.clip(data,0,1)
        tex.pixels.foreach_set(pix.ravel())
        tex.update()
        tex.file_format = 'PNG'
        tex.pack()
        node = tree.nodes.new('ShaderNodeTexImage')
        node.image = tex
        node.location = -790,340-340*i
        color = node.outputs['Color']
        if i==0:
            tree.links.new(color,bs.inputs['Base Color'])
        elif i==1:
            bump = tree.nodes.new('ShaderNodeNormalMap')
            bump.location = -440,-40
            tree.links.new(color,bump.inputs['Color'])
            tree.links.new(bump.outputs['Normal'],bs.inputs['Normal'])
        else:
            split = tree.nodes.new('ShaderNodeSeparateColor')
            split.location = -440,-430
            tree.links.new(color,split.inputs['Color'])
            tree.links.new(split.outputs['Green'],bs.inputs['Roughness'])
            tree.links.new(split.outputs['Blue'],bs.inputs['Metallic'])
    return mat


def sculpt():
    points, faces, coords = [], [], []
    rings = []
    for x, r in PROFILE:
        row = []
        for j in range(ARC if r else 1):
            t = (j/ARC-.25)*tau
            cut = .9 if x in (123.5,132.5) and j%8 in (2,3,4,5) else 0
            row.append(len(points))
            points.append((x*.001,-(r-cut)*.001*cos(t),(r-cut)*.001*sin(t)))
        rings.append(row)
    for k in range(len(rings)-1):
        for j in range(ARC):
            face = []
            for n,m in ((k,j),(k+1,j),(k+1,j+1),(k,j+1)):
                row = rings[n]
                idx = row[m % len(row)]
                if idx in face:
                    continue
                face.append(idx)
                coords.append(((DIST[n]+2)/WIDTH,(m if len(row)>1 else j+.5)/ARC))
            faces.append(face)
    mesh = bpy.data.meshes.new('RG4_Load')
    mesh.from_pydata(points,[],faces)
    mesh.update()
    assert not mesh.validate()
    uv = mesh.uv_layers.new(name='Surface')
    for loop,pair in zip(uv.data,coords):
        loop.uv = pair
    mesh.polygons.foreach_set('use_smooth',np.ones(len(faces),dtype=bool))
    mesh.materials.append(finish_material())
    obj = bpy.data.objects.new('RG4_Load',mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)


def check_export():
    with GLB.open('rb') as f:
        tag,ver,size,n,kind = struct.unpack('<4sIIII',f.read(20))
        assert tag==b'glTF' and ver==2 and size==GLB.stat().st_size
        gltf = json.loads(f.read(n))
        n,typ = struct.unpack('<II',f.read(8))
        raw = f.read(n)
    node, = gltf['nodes']
    assert not any(key in node for key in ('rotation','translation','scale','matrix'))
    primitive, = gltf['meshes'][0]['primitives']
    pos = gltf['accessors'][primitive['attributes']['POSITION']]
    view = gltf['bufferViews'][pos['bufferView']]
    off = view.get('byteOffset',0)+pos.get('byteOffset',0)
    pts = np.ndarray((pos['count'],3),dtype='<f4',buffer=raw,offset=off,
                     strides=(view.get('byteStride',12),4))
    x = pts[:,0]
    r = np.linalg.norm(pts[:,1:],axis=1)
    held = r[(x>=.005-1e-6)&(x<=.110+1e-6)]
    assert np.isfinite(pts).all() and np.allclose([x.min(),x.max()],[-.145,.145])
    assert np.allclose(pts.min(0)[1:],-pts.max(0)[1:],atol=1e-6)
    assert r.max()<=.032 and held.min()>=.0295 and held.max()<=.031
    assert len(gltf['images'])==3 and all('bufferView' in img for img in gltf['images'])
    print('RG4 LOAD',len(pts),'vertices,',gltf['accessors'][primitive['indices']]['count']//3,
          'triangles, bounds',pts.min(0),pts.max(0),'max R',r.max(),'grip',held.min(),held.max())


if __name__ == '__main__':
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    sculpt()
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE),compress=True)
    bpy.ops.export_scene.gltf(filepath=str(GLB),export_format='GLB',use_selection=True,
                              export_yup=True,export_animations=False,export_tangents=True,
                              export_materials='EXPORT',export_image_format='AUTO')
    check_export()
