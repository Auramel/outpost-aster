"""Inspect the actual embedded GLB, pivots, geometry and material maps without Godot."""
import json
import math
from pathlib import Path
import struct
import sys


def load(path):
    raw=path.read_bytes()
    magic,version,length,n,kind=struct.unpack_from("<4sIII4s",raw)
    assert (magic,version,length,kind)==(b"glTF",2,len(raw),b"JSON")
    doc=json.loads(raw[20:20+n])
    size,fmt=struct.unpack_from("<I4s",raw,20+n)
    assert fmt==b"BIN\0" and size==len(raw)-28-n
    return doc,memoryview(raw)[28+n:]


def verify(folder):
    family=folder.name
    rig=json.loads((folder/(family+".json")).read_text())
    assert (folder/(family+".blend")).stat().st_size>10000
    game,bin_data=load(folder/(family+".glb"))
    preview,motion=load(folder/(family+"-preview.glb"))
    def values(index,n):
        acc=game["accessors"][index]
        view=game["bufferViews"][acc["bufferView"]]
        addr=view.get("byteOffset",0)+acc.get("byteOffset",0)
        code={5121:"B",5123:"H",5125:"I",5126:"f"}[acc["componentType"]]
        fmt=struct.Struct("<"+str(n)+code)
        stride=view.get("byteStride",fmt.size)
        return [fmt.unpack_from(bin_data,addr+i*stride) for i in range(acc["count"])]
    rows=rig["pivots"]
    assert {node["name"] for node in game["nodes"]}=={row["part"]+"Mesh" for row in rows.values()}
    names={node["name"]:i for i,node in enumerate(preview["nodes"])}
    for label,row in rows.items():
        node=preview["nodes"][names[label]]
        assert node["extras"]["zone"]==row["zone"]
        if row["parent"]:
            assert names[label] in preview["nodes"][names[row["parent"]]]["children"]
        assert any("mesh" in preview["nodes"][i] for i in node["children"])
    animated={preview["nodes"][channel["target"]["node"]]["name"]
              for clip in preview["animations"] for channel in clip["channels"]}
    assert animated and animated<=rows.keys()
    assert len(preview["animations"])==1
    clip=preview["animations"][0]
    assert clip["name"]==family and clip["extras"]["events"]==rig["events"]
    tracks={}
    for channel in clip["channels"]:
        sampler=clip["samplers"][channel["sampler"]]
        target=channel["target"]
        key=(preview["nodes"][target["node"]]["name"],target["path"])
        assert key not in tracks
        def read(index):
            a=preview["accessors"][index]
            block=preview["bufferViews"][a["bufferView"]]
            assert a["componentType"]==5126 and a["count"]==96
            width={"SCALAR":1,"VEC3":3,"VEC4":4}[a["type"]]
            fmt=struct.Struct("<"+str(width)+"f")
            start=block.get("byteOffset",0)+a.get("byteOffset",0)
            return [fmt.unpack_from(motion,start+i*block.get("byteStride",fmt.size)) for i in range(96)]
        times=read(sampler["input"])
        assert all(abs(t[0]-(i+1)/24)<.00001 for i,t in enumerate(times))
        track=read(sampler["output"])
        assert all(math.isfinite(x) for v in track for x in v)
        if key[1]=="rotation":
            assert all(abs(sum(x*x for x in v)-1)<1e-4 for v in track)
        tracks[key]=track
    assert all(e["node"] in names and 1<=e["frame"]<=96 for e in rig["events"])
    if family=="thunderwing":
        eggs={name for name,row in rows.items() if row["part"]=="Egg"}
        assert eggs=={f"Egg{i:02}" for i in range(12)}=={e["node"] for e in rig["events"]}
        for e in rig["events"]:
            j=e["frame"]-1
            trajectory=tracks[e["node"],"translation"]
            size=tracks[e["node"],"scale"]
            assert all(abs(v[1]-trajectory[0][1])<1e-5 for v in trajectory[:j+1])
            assert all(trajectory[i][1]>trajectory[i+1][1] for i in range(j,j+10))
            assert all(min(v)>.99 for v in size[:j+1]) and max(size[j+11])<.001
        assert eggs<=animated and len(set(e["frame"] for e in rig["events"]))==12
        assert [sum((1 if rows[n]["position"][0]>0 else -1)==s for n in eggs) for s in (-1,1)]==[6,6]
    for material in game["materials"]:
        assert {"baseColorTexture","metallicRoughnessTexture"}<=material["pbrMetallicRoughness"].keys()
        assert "normalTexture" in material
    assert all("bufferView" in image for image in game["images"])
    triangles={}
    zero_tangents=0
    for mesh in game["meshes"]:
        count=0
        for primitive in mesh["primitives"]:
            a=primitive["attributes"]
            pos=values(a["POSITION"],3)
            uv=values(a["TEXCOORD_0"],2)
            norm=values(a["NORMAL"],3)
            tan=values(a["TANGENT"],4)
            assert len(pos)==len(uv)==len(norm)==len(tan)
            assert all(math.isfinite(v) for row in pos+norm+tan for v in row)
            assert all(-.0001<=v<=1.0001 for row in uv for v in row)
            zero_tangents+=sum(sum(x*x for x in t[:3])<.001 for t in tan)
            indices=values(primitive["indices"],1)
            assert primitive.get("mode",4)==4 and len(indices)%3==0 and max(indices)[0]<len(pos)
            count+=len(indices)//3
        triangles[mesh["name"]]=count
    assert zero_tangents==0,zero_tangents
    total=sum(triangles[row["part"]+"Mesh"] for row in rows.values())
    report=dict(family=family,triangles=triangles,assembled=total,zero_tangents=zero_tangents,
              pivots=len(rows),animated=sorted(animated),events=len(rig["events"]),maps=len(game["images"]))
    print(json.dumps(report))
    (folder/"checks.json").write_text(json.dumps(report,indent=2)+"\n")


if __name__=="__main__":
    for directory in sys.argv[1:]:
        verify(Path(directory))
