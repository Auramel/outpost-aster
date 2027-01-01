"""Wind-worn shale at the Red Canyon gate and along the dry river bed.

Run from the root with python3 -B scripts/oa_workspace.py run --task desert-shapes
--expect-gb 0.1 -- python3.13 -B art_source/maps/red-canyon/shale.py [--check]
"""
from collections import defaultdict
from math import cos, floor, hypot, radians, sin, tau
from pathlib import Path
from random import Random
import argparse
import os

from authored_valley import Canyon, Glb, NEAR, components

HERE = Path(__file__).resolve().parent
MODELS = HERE.parents[2] / "assets/art/models/red_canyon"
# In metres, +Z upriver. Each deposit has a strike, a length and a
# count of loose fragments. Leave the gate's central run and the long open sand bars clear.
BEDS = [
    # Old apron, mostly buried beyond the defensive wall.
    (-21.7,30.1, 16,2.1, 9), (-6.2,28.5,-11,1.3, 5), (4.7,31.0,12,1.7, 7),
    (20.8,34.4, 27,2.3,10), (-11.6,37.7,-28,1.6, 8), (2.1,41.4,-12,1.3, 5),
    # Banks of the wash. Broken seams pick up on the shelves at Z 45–58.
    (-34.7,43.0,-29,2.5, 9), (34.5,45.3,38,2.6,10), (-11.4,46.6,23,1.6, 8),
    (-1.6,50.4, 32,1.4, 7), (-8.7,53.0,23,2.0, 9), (16.6,54.3,32,1.9, 8),
    (-3.7,59.1, 24,1.7, 7), (0.7,63.8,21,1.3, 6), (4.6,67.1,28,1.6, 8),
    (-16.8,69.0,-32,1.7, 6), (-30.3,75.2,-28,2.9,11), (22.5,73.2,35,2.1, 8),
    # Split ledges around the wind-cut screens and along the outer banks.
    (5.5,73.6,68,2.0,10), (-53.1,82.3,-43,3.2,12), (47.0,66.1,49,3.2,12),
    (-23.7,96.3,11,2.5, 9), (22.0,109.8,29,2.9,11), (-41.6,139.5,-14,3.6,10),
    (54.5,166.4,17,3.2, 8), (-25.0,205.6,33,3.6,11),
]


def surface(model):
    """Index the actual Wadi triangles, including the tile boundaries."""
    grid = defaultdict(list)
    for node in model.mesh_nodes:
        if not node["name"].startswith(NEAR):
            continue
        for mesh in model.primitives(node):
            points = model.stream(mesh["attributes"]["POSITION"])
            faces = iter(model.stream(mesh["indices"]))
            for (a,), (b,), (c,) in zip(faces, faces, faces):
                tri = points[a], points[b], points[c]
                (x,y,z), (u,v,w), (i,j,k) = tri
                grid[floor(min(x,u,i)),floor(min(z,w,k))].append(tri)

    def sample(x,z):
        # A cell is 0.806 m wide. Its lower corner is at most one bin away.
        for dz in (0,-1):
            for dx in (0,-1):
                for (u,y,v),(a,h,b),(c,k,d) in grid.get((floor(x)+dx,floor(z)+dz),()):
                    a,b,c,d = a-u,b-v,c-u,d-v
                    det = a*d-b*c
                    s = ((x-u)*d-(z-v)*c)/det
                    t = ((z-v)*a-(x-u)*b)/det
                    if min(s,t,1-s-t) >= -1.e-7:
                        return y+s*(h-y)+t*(k-y)
        raise ValueError(f"No supporting triangle under {x}, {z}")
    return sample


def unit(x,y,z):
    size = hypot(x,y,z)
    return x/size,y/size,z/size


def build(ground, scree):
    rng = Random(4589)
    rim = Random(152)
    pick = rng.uniform
    vertices, normals, colors, uv, indices = [], [], [], [], []

    def flake(loop, rise, plate, tint):
        # A dipped bedding plane, cut into an undercut foot, a dark fresh
        # fracture, a sun-bleached bevel, and a shallow worn crown.
        n = len(loop)
        cx = sum(x for x,z in loop)/n
        cz = sum(z for x,z in loop)/n

        def vertex(x,z,h,n,shade):
            vertices.append((x,ground(x,z)+h,z))
            normals.append(n)
            colors.append(tuple(v*shade for v in tint))
            uv.append((x-cx,z-cz))

        radius = max(hypot(x-cx,z-cz) for x,z in loop)
        tilt = pick(-.57,.57)/radius
        slope = pick(-.23,.23)/radius
        top = [rise*(.72+tilt*(z-cz)+slope*(x-cx)+pick(-.13,.13)) for x,z in loop]
        top = [min(.048,max(.002,h)) for h in top]
        bevel = [pick(.87,.97) if plate else pick(.57,.86) for i in loop]
        base = len(vertices)
        # Exposed, wider plates retain a second horizontal bedding plane.
        layered = plate and radius > .54
        stride = 5 if layered else 4
        # Shared angular positions keep the profile closed at the hard
        # normal split along the worn edge. The open bottom is under sand.
        for i,(x,z) in enumerate(loop):
            dx,dz = x-cx,z-cz
            a,b = loop[i-1]
            c,d = loop[(i+1)%n]
            ax,_,az = unit(z-b,0,a-x)
            bx,_,bz = unit(d-z,0,x-c)
            nx,_,nz = unit(ax+bx,0,az+bz)
            h = top[i]
            bx,bz = cx+dx*bevel[i],cz+dz*bevel[i]
            vertex(x+.035*dx,z+.035*dz,-.018,unit(nx,.2,nz),.36)
            if layered:
                vertex(x+.006*dx,z+.006*dz,h*.42,unit(nx,.34,nz),.91)
            vertex(x,z,h*.61,unit(nx,.54,nz),.64 if layered else .70)
            vertex(bx,bz,h,unit(nx,.95,nz),1.11)
            vertex(bx,bz,h,unit(nx,4.4,nz),1.09)
        middle = len(vertices)
        vertex(cx,cz,rise,unit(-rise*slope,1,-rise*tilt),.94)
        for i in range(n):
            a,b = base+stride*i,base+stride*((i+1)%n)
            for k in range(stride-2):
                indices.extend((a+k,a+k+1,b+k, b+k,a+k+1,b+k+1))
            indices.extend((middle,b+stride-1,a+stride-1))

    def bed(x,z,strike,length,grains):
        theta = radians(strike)
        u,v = cos(theta),sin(theta)

        def local(a,b):
            return x+u*a-v*b,z+v*a+u*b

        # A weathered seam with matching, oblique fracture lines. Opposing
        # chip edges belong to the same break. Each plate dips separately.
        half = length*.5
        width = length*pick(.105,.233)
        cuts = [(-half,-half*.81)]
        for i in range(1,1+int(length)):
            at = half*(2*i/(1+int(length))-1)
            cuts.append((at+pick(-.12,.12)*half,at+pick(-.12,.12)*half))
        cuts.append((half*.79,half))
        tint = rng.choice(palette)
        for (a,b),(c,d) in zip(cuts,cuts[1:]):
            gap = pick(.012,.036)
            t = width*pick(.66,1.03)
            loop = []
            for s,r in ((rim.uniform(.11,.38),-1.), (rim.uniform(.68,.92),rim.uniform(-1.1,-.8)),
                        (1.,rim.uniform(-.75,-.16)), (1.,rim.uniform(.35,.8)),
                        (rim.uniform(.62,.95),rim.uniform(.84,1.1)), (rim.uniform(.15,.55),.95),
                        (0.,rim.uniform(.15,.78)), (0.,rim.uniform(-.84,-.25))):
                w = .5+r*t/(2.4*width)
                left = a*(1-w)+b*w+gap
                right = c*(1-w)+d*w-gap
                loop.append((left+s*(right-left),r*t))
            flake([local(*p) for p in loop],pick(.026,.046),True,tint)

        used = []
        for i in range(grains):
            # Long splinters stay parallel to the parent bed. Short stones
            # spread in a fan and are more rounded on the exposed side.
            size = max(.058,min(.255,length*pick(.08,.14)/(1+i*.24)))
            for _ in range(30):
                along = pick(-.84,.85)*length
                side = rng.choice((-1,1))*(width*1.18+size+length*pick(0,.66)**2)
                if all(hypot(along-a,side-b) > size+r for a,b,r in used):
                    break
            else:
                continue
            used.append((along,side,size))
            cx,cz = local(along,side)
            turn = theta+pick(-.39,.39)*(1+i*.42)
            shape = pick(.27,.53) if i < 3 else pick(.49,.94)
            n = rng.randint(6,9)
            loop = []
            for j in range(n):
                t = (j+pick(-.22,.22))*tau/n
                a = size*cos(t)*pick(.78,1.)
                b = size*sin(t)*shape*pick(.75,1.)
                loop.append((cx+cos(turn)*a-sin(turn)*b,cz+sin(turn)*a+cos(turn)*b))
            tint = rng.choice(palette)
            flake(loop,min(.045,size*pick(.20,.39)),False,tint)

    # Reference the authored shale colour range in linear space.
    shale = scree.primitives(scree.named["Sand • Flakes of shale"])[0]
    palette = sorted(set(scree.stream(shale["attributes"]["COLOR_0"])))
    palette = [c for c in palette if .126 <= c[0] <= .33]
    for props in BEDS:
        bed(*props)
    assert len(indices) <= 36000 and len(vertices) < 65535
    out = Glb(scree)
    out.doc["asset"] = {"generator":"Aster shale.py","version":"2.0"}
    del out.doc["extensionsUsed"]
    out.doc["materials"] = [{"name":"Shale | windfall",
                            "pbrMetallicRoughness":{"metallicFactor":0,"roughnessFactor":.91}}]
    attrs = {}
    for key,stream in (("POSITION",vertices),("NORMAL",normals),("COLOR_0",colors),("TEXCOORD_0",uv)):
        spec = {"componentType":5126,"type":"VEC2" if stream is uv else "VEC3"}
        if key == "POSITION":
            spec["min"] = []
        attrs[key] = out.attribute(stream,34962,spec)
    faces = out.attribute([(i,) for i in indices],34963,{"componentType":5123,"type":"SCALAR"})
    primitive = {"attributes":attrs,"indices":faces,"material":0}
    out.doc["meshes"].append({"name":"Split shale","primitives":[primitive]})
    out.doc["nodes"].append({"name":"Sand • Windfall","mesh":0})
    out.doc["scenes"][0]["nodes"].append(0)
    return out


def check(path,ground):
    pack = Canyon(path)
    mesh = pack.primitives(pack.mesh_nodes[0])[0]
    pts = pack.stream(mesh["attributes"]["POSITION"])
    normals = pack.stream(mesh["attributes"]["NORMAL"])
    assert all(abs(hypot(*n)-1) < .00001 for n in normals)
    indices = pack.stream(mesh["indices"])
    # After the normal split is welded, every open edge must be buried.
    edges = defaultdict(int)
    faces = iter(indices)
    for (a,),(b,),(c,) in zip(faces,faces,faces):
        x,y,z = (q-p for p,q in zip(pts[a],pts[b]))
        u,v,w = (q-p for p,q in zip(pts[a],pts[c]))
        normal = (y*w-z*v,z*u-x*w,x*v-y*u)
        for i,j in ((a,b),(b,c),(c,a)):
            assert sum(k*l for k,l in zip(normal,normals[i])) > 0
            edges[tuple(sorted((pts[i],pts[j])))] += 1
    for (a,b),count in edges.items():
        assert count in (1,2)
        if count == 1:
            for t in range(9):
                x,y,z = (p+(q-p)*t/8 for p,q in zip(a,b))
                assert y < ground(x,z)-.01
    groups = list(components(pts,indices))
    relief = []
    for group in groups:
        offsets = [y-ground(x,z) for x,y,z in (pts[k] for k in group)]
        assert min(offsets) < -.01 and .005 < max(offsets) < .05
        relief.append(max(offsets))
    print(len(groups),"stones,",len(indices)//3,"triangles, maximum relief",max(relief))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    ground = surface(Canyon(MODELS/"authored_ground.glb"))
    model = build(ground,Canyon(MODELS/"authored_scree.glb"))
    path = Path(os.environ["OA_TASK_DIR"])/"shale.glb"
    model.save(path)
    check(path,ground)
    if args.check:
        assert path.read_bytes() == (MODELS/"shale.glb").read_bytes()
    else:
        path.replace(MODELS/"shale.glb")
