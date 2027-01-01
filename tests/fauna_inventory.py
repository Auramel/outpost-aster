#!/usr/bin/env python3
"""Count assembled geometry before LOD, damage and culling and check shell winding."""
import argparse, csv, json, re, struct
import numpy as np
from collections import Counter
from pathlib import Path

root = next(p for p in Path(__file__).resolve().parents if (p/"project.godot").exists())
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("out",type=Path,nargs="?",default=root/"docs/performance_02")
w = parser.parse_args().out
w.mkdir(parents=True,exist_ok=True)
probe = (root/"tests/render_probe.gd").read_text()
kinds = re.findall(r'"([a-z_]+)"',(root/"scripts/fauna_models.gd").read_text().split("const FAMILIES :=")[1].split("]")[0])
# This fixture assembles the nine modular bodies. The three complete rigs
# beginning at REAPER are stored separately under models/anubis.
kinds = kinds[:kinds.index('reaper')]
counts = Counter(super_tank=1)
for group,slots in (("GROUND",79),("AIR",40)):
    cycle = re.findall(r"Kind\.([A-Z_]+)",probe.split("const MIXED_"+group+" :=")[1].split("]")[0])
    counts.update(cycle[i%len(cycle)].lower() for i in range(slots))
assert set(kinds)==set(counts) and sum(counts.values())==120

# _build_shell and _register_organ in bug, flying_bug, special_bug and special_flyer.
pairs = {"Jaw","Fore","Mid","Hind","FlightLegs","GripFore","GripRear","WingPrimary","WingTrailing","Hammer","Fork"}
single = {"Body","Tail","Sting","Scoop","Rock","Quills","Prow","Needle"}
legs = {"Fore","Mid","Hind"}
areas = legs | {"Talon","Hammer","Fork","Sting","Scoop","Quills","GripFore","GripRear","WingPrimary","WingTrailing"}
casters = {"Talon","Prow","Body","Quills","GripFore","GripRear","Scoop","Rock"}
rows = []
for kind in kinds:
    path = root/"assets/art/models/fauna"/(kind+".glb")
    with path.open("rb") as src:
        magic,version,total,length,chunk = struct.unpack("<4sIII4s",src.read(20))
        assert magic==b"glTF" and version==2 and chunk==b"JSON" and total==path.stat().st_size
        glb = json.loads(src.read(length))
    row = dict(kind=kind,mixed_count=counts[kind],glb_meshes=len(glb["meshes"]),glb_materials=len(glb["materials"]),
        mesh_nodes=0,surfaces=0,organ_areas=0,alpha_surfaces=0,shadow_nodes_near=0,shadow_nodes_far=0,
        triangles_lod0=0,wing_triangles_lod0=0,hidden_rock_triangles=0)
    for mesh in glb["meshes"]:
        name = mesh["name"].removesuffix("Mesh")
        assert name in pairs | single | {"Talon"}
        n = 4 if name=="Talon" else 2 if name in pairs else 1
        row["mesh_nodes"] += n
        if name in areas or (name=="Tail" and kind not in {"flyer","transporter"}):
            row["organ_areas"] += n
        if name in casters or (name=="Tail" and kind in {"catapult","kamikaze","transporter"}):
            row["shadow_nodes_near"] += n
            row["shadow_nodes_far"] += n
        if name in legs | {"Hammer"} and kind in {"tank","super_tank","ram","catapult"}:
            row["shadow_nodes_near"] += n
        for primitive in mesh["primitives"]:
            indices = glb["accessors"][primitive["indices"]]["count"]
            assert primitive.get("mode",4)==4 and indices%3==0
            tris = indices//3*n
            row["surfaces"] += n
            row["triangles_lod0"] += tris
            if glb["materials"][primitive["material"]].get("alphaMode")=="BLEND":
                row["alpha_surfaces"] += n
                row["wing_triangles_lod0"] += tris
            if name=="Rock":
                row["hidden_rock_triangles"] += tris
    rows.append(row)
with (w/"fauna.csv").open("w",newline="") as output:
    writer = csv.DictWriter(output,fieldnames=rows[0],lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
for key in list(rows[0])[4:]:
    print(key,sum(r[key]*r["mixed_count"] for r in rows))

def inspect(path):
    with open(path,"rb") as f:
        f.seek(12)
        length,kind=struct.unpack("<II",f.read(8))
        data=json.loads(f.read(length))
        f.read(8)
        offset=f.tell()
        def access(index,dim):
            a=data["accessors"][index]
            v=data["bufferViews"][a["bufferView"]]
            f.seek(offset+v.get("byteOffset",0)+a.get("byteOffset",0))
            return np.fromfile(f,{5123:"<u2",5125:"<u4",5126:"<f4"}[a["componentType"]],a["count"]*dim).reshape((-1,dim))
        for mesh in data["meshes"]:
            for p in mesh["primitives"]:
                verts=access(p["attributes"]["POSITION"],3)
                ids=access(p["indices"],1).reshape((-1,3))
                _,mapping=np.unique(verts,axis=0,return_inverse=True)
                vs=mapping.reshape(-1)[ids]
                edges=np.concatenate((vs[:,[0,1]],vs[:,[1,2]],vs[:,[2,0]]))
                code=edges[:,0]*len(verts)+edges[:,1]
                inv=edges[:,1]*len(verts)+edges[:,0]
                a,b,c=verts[ids].transpose(1,0,2).astype(float)
                signed=np.sum(np.cross(a,b)*c)/6
                yield [path.stem,mesh["name"],len(ids),len(code)-len(np.unique(code)),np.count_nonzero(np.sort(code)!=np.sort(inv)),round(signed,6)]
with open(w/'shells.csv','w') as stream:
    writer=csv.writer(stream,lineterminator='\n')
    writer.writerow(['kind','part','triangles','duplicate_edges','unpaired','signed_volume'])
    for p in sorted((root/'assets/art/models/fauna').glob('*.glb')):
        for row in inspect(p):
            writer.writerow(row)
            if row[3] or row[4] or row[-1]<0 or 'Body' in row[1]:
                print(*row)
