#!/usr/bin/env python3
"""Measure frozen RGB changes and potential geometry coverage, outside all timed runs."""
import argparse, csv, json, math
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops

def percent(mask):
    return round(100*np.count_nonzero(mask)/mask.size,6)

def read(folder, name):
    with Image.open(folder/(name+".png")) as image:
        return image.convert("RGB")

def write(path, rows):
    with path.open("w",newline="",encoding="utf-8") as file:
        writer = csv.DictWriter(file,fieldnames=rows[0],lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)

def layers(folder, base, data):
    world = read(folder,"world")
    unmasked = read(folder,"unmasked")
    for layer in ("mask","hud","hud_without_mask","wings","dust","fumes","particles",
        "embers","beams","lights","residue","plates","flashes","effects","tracers","repeat"):
        if layer == "mask":
            first,second = base,unmasked
        elif layer == "hud":
            first,second = base,world
        elif layer == "hud_without_mask":
            first,second = unmasked,world
        else:
            first,second = world,read(folder,layer)
        if first.size != second.size:
            raise ValueError(f"{folder} {layer}: frame dimensions changed")
        delta = np.asarray(ImageChops.difference(first,second)).max(axis=2)
        yield dict(zoom=data["zoom"],layer=layer,pixels=delta.size,
            changed_percent=percent(delta),gt2_percent=percent(delta>2),
            gt8_percent=percent(delta>8),gt32_percent=percent(delta>32),
            max_channel_delta=int(delta.max()))

def light_mask(light, x, y, near, far):
    # Camera ray P = t * (x,y,-1). First clip its depth to the range sphere.
    cx,cy,cz = light["position"]
    a = x*x + y*y + 1
    b = cx*x + cy*y - cz
    c = cx*cx + cy*cy + cz*cz
    disc = b*b - a*(c-light["range"]**2)
    root = np.sqrt(np.maximum(0,disc))
    left = np.maximum(near,(b-root)/a)
    right = np.minimum(far,(b+root)/a)
    inside = (disc >= 0) & (left <= right)
    if light["angle"] >= 180 or not inside.any():
        return inside
    # Max cosine with the spot axis on the clipped interval. Its derivative
    # has a linear numerator, so test both ends and the one possible extremum.
    dx,dy,dz = light["axis"]
    u = dx*x + dy*y - dz
    v = dx*cx + dy*cy + dz*cz
    k = math.cos(math.radians(light["angle"]))
    def lit(t):
        return u*t-v >= k*np.sqrt(np.maximum(0,(a*t-2*b)*t+c))
    slope = v*a-u*b
    station = np.divide(v*b-u*c,slope,out=left.copy(),where=slope!=0)
    return inside & (lit(left) | lit(right) | lit(np.clip(station,left,right)))

def volume(data, width, height):
    # Tile centres. No depth rejection or assertion about actual shader invocations.
    sx,sy = data["scale"]
    x = ((np.arange(width)[None,:]+.5)*2/width-1)/sx
    y = (1-(np.arange(height)[:,None]+.5)*2/height)/sy
    depth = np.zeros((height,width),np.int32)
    active = shadows = 0
    for light in data["lights"]:
        mask = light_mask(light,x,y,data["near"],data["far"])
        if mask.any():
            active += 1
            shadows += light["shadow"]
            depth += mask
    return dict(light_sources=len(data["lights"]),light_projected=active,
        shadowed_projected=shadows,light_union_percent=percent(depth),
        light_overlap_percent=percent(depth>=2),light_peak=int(depth.max()),
        light_mean=round(float(depth.mean()),5))

def clip(poly, z, direction):
    # Clip camera-space triangles crossing a depth plane before projection.
    out = []
    previous = poly[-1]
    for point in poly:
        inside = (point[2]-z)*direction >= 0
        if inside != ((previous[2]-z)*direction >= 0):
            out.append(previous+(point-previous)*((z-previous[2])/(point[2]-previous[2])))
        if inside:
            out.append(point)
        previous = point
    return out

def triangle(canvas, p, q, r):
    # Centre tests on the pixel grid. Clip the bounding box to the display.
    h,w = canvas.shape
    x0 = max(0,math.ceil(min(p[0],q[0],r[0])-.5))
    y0 = max(0,math.ceil(min(p[1],q[1],r[1])-.5))
    x1 = min(w,math.floor(max(p[0],q[0],r[0])-.5)+1)
    y1 = min(h,math.floor(max(p[1],q[1],r[1])-.5)+1)
    if x0>=x1 or y0>=y1:
        return
    x = np.arange(x0,x1)[None,:]+.5-p[0]
    y = np.arange(y0,y1)[:,None]+.5-p[1]
    a,b = q-p,r-p
    det = a[0]*b[1]-a[1]*b[0]
    if abs(det) <= 1e-10:
        return
    u = (x*b[1]-y*b[0])/det
    v = (y*a[0]-x*a[1])/det
    canvas[y0:y1,x0:x1] |= (u>=0) & (v>=0) & (u+v<=1)

def geometry(data, width, height):
    # Mesh surface 0 at source detail, ignoring opaque depth and mip/LOD selection.
    sx,sy = data["scale"]
    size = np.array([width,height])*.5
    scale = size*np.array([sx,-sy])
    def project(vertices):
        return size + scale*vertices[:,:2]/(-vertices[:,2:])
    def panes(sprites):
        canvas = np.zeros((height,width),bool)
        for centre,w,h in sprites:
            if data["near"] <= -centre[2] <= data["far"]:
                x,y = project(np.array([centre]))[0]
                dx,dy = abs(scale)*[w,h]/(-2*centre[2])
                x0,y0 = max(0,math.ceil(x-dx-.5)),max(0,math.ceil(y-dy-.5))
                x1,y1 = max(0,math.ceil(x+dx-.5)),max(0,math.ceil(y+dy-.5))
                canvas[y0:y1,x0:x1] = True
        return percent(canvas)
    def surfaces(name,label):
        depth = np.zeros((height,width),np.uint16)
        canvas = np.zeros((height,width),bool)
        count = triangles = 0
        for part in data[name]:
            shape = data["shapes"][part["mesh"]]
            vertices = np.array(shape["vertices"]) @ part["basis"] + part["origin"]
            faces = np.array(shape["indices"]).reshape(-1,3)
            canvas.fill(False)
            if vertices[:,2].max() <= -data["near"] and vertices[:,2].min() >= -data["far"]:
                for p,q,r in project(vertices)[faces]:
                    triangle(canvas,p,q,r)
            else:
                for face in vertices[faces]:
                    poly = clip(face,-data["near"],-1)
                    if len(poly)<3:
                        continue
                    poly = clip(poly,-data["far"],1)
                    if len(poly)>=3:
                        xy = project(np.array(poly))
                        for index in range(2,len(xy)):
                            triangle(canvas,xy[0],xy[index-1],xy[index])
            if canvas.any():
                count += 1
                triangles += len(faces)
                depth += canvas
        return {label+"_aabb":len(data[name]),label+"_projected":count,
            label+"_source_triangles":triangles,label+"_union_percent":percent(depth),
            label+"_overlap_percent":percent(depth>=2),label+"_peak":int(depth.max()),
            label+"_mean":round(float(depth.mean()),5)}
    results = dict(dust_sprites=len(data["dust"]),dust_quads_percent=panes(data["dust"]),
        fume_sprites=len(data["fumes"]),fume_quads_percent=panes(data["fumes"]))
    for name,label in (("wings","wing"),("plates","plate"),("residue","residue")):
        results.update(surfaces(name,label))
    return results


def measure(folder, data, base):
    w,h = base.size
    result = dict(zoom=data["zoom"],width=w,height=h,fov=data["fov"],mask=data["mask"],
        camera=data["position"],direction=data["direction"],objects=data["objects"],
        draws=data["draws"],primitives=data["primitives"],drops=data["drops"],chips=data["chips"])
    for kind,counts in data["bugs"].items():
        result[kind+"_total"],result[kind+"_aabb"],result[kind+"_parts"] = counts
    with Image.open(folder/"membrane.png") as membrane:
        alpha = np.asarray(membrane.convert("RGBA"))[:,:,3]
        result.update(texels=alpha.size,alpha_min=int(alpha.min()),alpha_max=int(alpha.max()),
            alpha_zero=int((alpha==0).sum()),alpha_opaque=int((alpha==255).sum()),
            albedo_alpha=data["alpha"]["color"],cull=data["alpha"]["cull"])
    result.update(geometry(data,w,h))
    result.update(volume(data,w//8,h//8))
    return result

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder",type=Path)
    parser.add_argument("output",type=Path)
    parser.add_argument("--zooms",type=int,nargs="+",choices=(1,4,16),default=(1,4,16))
    args = parser.parse_args()
    frames,changes = [],[]
    for zoom in args.zooms:
        folder = args.folder/f"coverage-{zoom}"
        data = json.loads((folder/"frame.json").read_text())
        if data["zoom"] != zoom or data["mask"] != (zoom>1):
            raise ValueError(f"{folder}: unexpected zoom or mask state")
        base = read(folder,"base")
        frame = measure(folder,data,base)
        if frames and any(frames[0][key]!=frame[key] for key in ("camera","direction","width","height")):
            raise ValueError("Camera pose or image dimensions changed")
        frames.append(frame)
        changes.extend(layers(folder,base,data))
        print(zoom,"x, wing projection %",frame["wing_union_percent"],"light mean",frame["light_mean"],
            "alpha min",frame["alpha_min"],"control >2 %",changes[-1]["gt2_percent"])
    args.output.parent.mkdir(exist_ok=True,parents=True)
    write(args.output,frames)
    write(args.output.with_name(args.output.stem+"_layers.csv"),changes)

if __name__ == "__main__":
    main()
