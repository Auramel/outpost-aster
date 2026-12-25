"""Combine simultaneous pivot tracks from Blender 5.3's Scene export in a single glTF clip."""
from pathlib import Path
import json
import struct
import sys
from check import load


def merge(folder):
    family=folder.name
    path=folder/(family+"-preview.glb")
    rig=json.loads((folder/(family+".json")).read_text())
    doc,raw=load(path)
    clip=dict(name=family,channels=[],samplers=[],extras={"events":rig["events"],"fps":rig["fps"]})
    used=set()
    for prev in doc["animations"]:
        for ch in prev["channels"]:
            target=ch["target"]
            # Animated children of scaled-down eggs acquire numerical jitter when
            # Blender converts absolute poses back to local axes. The pivot owns
            # the full transform. Its original cage is rigid and centered.
            name=doc["nodes"][target["node"]]["name"]
            if name not in rig["pivots"]:
                assert name.startswith("EggMesh.") and target["path"]=="translation"
                continue
            key=(name,target["path"])
            assert key not in used
            used.add(key)
            clip["channels"].append(dict(sampler=len(clip["samplers"]),target=target))
            clip["samplers"].append(prev["samplers"][ch["sampler"]])
    assert len(clip["channels"])>1
    doc["animations"]=[clip]
    header=json.dumps(doc,separators=(",",":"),ensure_ascii=False).encode()
    header+=b" "*(-len(header)%4)
    dst=path.with_suffix(".writing")
    with dst.open("wb") as out:
        out.write(struct.pack("<4sIII4s",b"glTF",2,28+len(header)+len(raw),len(header),b"JSON"))
        out.write(header)
        out.write(struct.pack("<I4s",len(raw),b"BIN\0"))
        out.write(raw)
    dst.replace(path)


if __name__=="__main__":
    for directory in sys.argv[1:]:
        merge(Path(directory))
