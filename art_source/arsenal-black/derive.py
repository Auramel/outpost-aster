"""HQ Operator. Derive rigid triggers and a common black finish from the archived GLBs."""
import argparse
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image

SRC = Path(__file__).resolve().parent
PROJECT = SRC.parent.parent
ASSETS = json.loads((SRC / "manifest.json").read_text())["assets"]
OUT = SRC / "operator.json"

# Authoring coordinates in millimetres. Tile, bounds, triangle count, pivot, pad, radians about Z.
# Each selection must contain complete triangles with no crossing edges.
TRIGGERS = {
    "rifle": (15, (-30, 3, -4.2), (-8, 40, 4.2), 364,
              (-19.120, 37.581, 0), (-16.014524, 18.092987, 0), .24),
    "lmg": (15, (-38, -38, -4), (-17, -11, 4), 508,
            (-32.2, -13.1, 0), (-34.066119, -27, 0), .24),
    "shotgun": (15, (-24, -5, -3.3), (-6, 25, 3.3), 364,
                (-14.98, 22.4, 0), (-12.502002, 7, 0), .24),
    "sniper": (2, (-70, -45, -5), (-50, -11, 5), 428,
               (-57.65, -14.1, 0), (-60.291902, -29, 0), .18),
    # Upper rocker and all five raised ribs on the launcher sight plinth.
    "launcher": ((3, 15), (-65, 148, -10), (-23, 158, 10), 536,
                 (-26.9, 152.8, 0), (-51.6, 156.052589, -4.5), .048),
}


def digest(data):
    return sha256(data).hexdigest()


class GLB:
    """One tightly packed accessor per view, as supplied by the Blender exporter."""

    def __init__(self, data):
        end = 20 + struct.unpack_from("<I", data, 12)[0]
        self.doc = json.loads(data[20:end])
        self.views = []
        for view in self.doc["bufferViews"]:
            start = end + 8 + view.get("byteOffset", 0)
            self.views.append(data[start:start + view["byteLength"]])

    def read(self, index):
        a = self.doc["accessors"][index]
        view = a["bufferView"]
        assert not a.get("byteOffset") and "byteStride" not in self.doc["bufferViews"][view]
        dtype = {5123: "<u2", 5125: "<u4", 5126: "<f4"}[a["componentType"]]
        return np.frombuffer(self.views[view], dtype=dtype).reshape(a["count"], -1)

    def write(self, index, values, append=False):
        a = self.doc["accessors"][index]
        if append:
            view = dict(self.doc["bufferViews"][a["bufferView"]])
            self.doc["bufferViews"].append(view)
            a = dict(a, bufferView=len(self.views))
            self.views.append(b"")
            index = len(self.doc["accessors"])
            self.doc["accessors"].append(a)
        a["count"] = len(values)
        if "min" in a:
            a.update(min=values.min(axis=0).tolist(), max=values.max(axis=0).tolist())
        self.views[a["bufferView"]] = values.tobytes()
        return index

    def encode(self):
        blob = bytearray()
        for view, data in zip(self.doc["bufferViews"], self.views):
            view.update(byteOffset=len(blob), byteLength=len(data))
            blob.extend(data)
            blob.extend(bytes(-len(blob) % 4))
        self.doc["buffers"][0]["byteLength"] = len(blob)
        header = json.dumps(self.doc, separators=(",", ":")).encode()
        header += b" " * (-len(header) % 4)
        return (struct.pack("<4sIII4s", b"glTF", 2, 28+len(header)+len(blob), len(header), b"JSON")
                + header + struct.pack("<I4s", len(blob), b"BIN\0") + blob)


def tiles(uv):
    return (uv[:, 0]*4).astype(int) + 4*((1-uv[:, 1])*4).astype(int)


def on_surface(point, triangles):
    """Test the pad against finite triangles, including contacts along shared edges."""
    start, b, c = triangles.transpose(1, 0, 2)
    normals = np.cross(b-start, c-start)
    length = np.linalg.norm(normals, axis=1)
    valid = length > 1e-14
    normals[valid] /= length[valid, None]
    near = valid & (np.abs(((point-start)*normals).sum(axis=1)) < .000001)
    tri = triangles[near]
    edges = np.roll(tri, -1, axis=1)-tri
    side = (np.cross(edges, point-tri)*normals[near, None, :]).sum(axis=2)
    return (side >= -1e-12).all(axis=1).any()


def split(g, key):
    """Partition faces, compact both vertex buffers and carry every split corner with its face."""
    doc = g.doc
    body = next(n for n in doc["nodes"] if n["name"] == "Body")
    part, = doc["meshes"][body["mesh"]]["primitives"]
    arrays = {name: g.read(i) for name, i in part["attributes"].items()}
    faces = g.read(part["indices"]).reshape(-1, 3)
    material, lo, hi, count, pivot, contact, angle = TRIGGERS[key]
    p = arrays["POSITION"] * 1000
    selected = np.isin(tiles(arrays["TEXCOORD_0"]), material) & ((p >= lo) & (p <= hi)).all(axis=1)
    moving = selected[faces].all(axis=1)
    assert np.array_equal(moving, selected[faces].any(axis=1))
    assert moving.sum() == count
    origin = np.array(pivot) / 1000
    pad = np.array(contact) / 1000 - origin
    assert on_surface(pad, arrays["POSITION"][faces[moving]]-origin)
    trigger = {"material": 0, "attributes": {}}
    for mobile, dest in [(True, trigger), (False, part)]:
        subset = faces[moving == mobile]
        vertices, ids = np.unique(subset.flatten(), return_inverse=True)
        assert np.array_equal(vertices[ids].reshape(-1, 3), subset)
        dest["indices"] = g.write(part["indices"], ids.astype(faces.dtype), mobile)
        for name, index in part["attributes"].items():
            data = arrays[name][vertices]
            if mobile and name == "POSITION":
                data = (data-origin).astype("<f4")
                assert np.max(np.abs(data + origin - arrays[name][vertices])) < 1e-8
            dest["attributes"][name] = g.write(index, data, mobile)

    root = len(doc["nodes"])
    doc["scenes"][doc["scene"]]["nodes"].append(root)
    doc["nodes"].append({"name": "Trigger", "mesh": len(doc["meshes"]),
                         "translation": origin.tolist(), "children": [root+1]})
    doc["nodes"].append({"name": "TriggerPad", "translation": pad.tolist()})
    doc["meshes"].append({"name": key+"_Trigger", "primitives": [trigger]})
    return {"triangles": count, "pivot": origin.tolist(), "pad_local": pad.tolist(), "z_rad": angle}


def coat(name, original):
    """Preserve the authored 4x4 atlas layout, markings, glass and natural belt metal."""
    image = np.array(Image.open(BytesIO(original)))
    assert image.shape == (1536, 1536, 3)
    # Roughness and metallic deltas in bytes, tangent-space detail gain, directional brushing.
    # Enamel, oxide, blued steel, steel, polished hardware, rubber, stock, composite, grip, rim.
    finishes = {0: (13,-26,1.56,0), 1: (1,9,1.22,2), 2: (-13,10,.89,6),
                3: (-9,13,1.06,5), 4: (-6,0,.74,2), 5: (16,0,1.8,0),
                7: (11,0,1.55,0), 9: (9,0,1.85,0), 14: (9,0,1.1,0), 15: (-17,7,.82,4)}
    for tile, (rough, metal, gain, brush) in finishes.items():
        x, y = 384*(tile%4), 384*(3-tile//4)
        area = image[y:y+384, x:x+384]
        # Correlate light scratches and the reflected highlight with the milling direction.
        rng = np.random.default_rng(12873+tile)
        grain = rng.integers(-2, 3, (384, 1)) * brush
        values = area.astype(float)
        if name == "BlackMR":
            values[:, :, 1] += rough + grain
            values[:, :, 2] += metal
        elif name == "BlackGrain":
            values[:, :, :2] = 128 + (values[:, :, :2]-128)*gain
            values[:, :, 1] += grain
            values[:, :, 2] = 128 + np.sqrt(np.maximum(0, 127**2-((values[:, :, :2]-128)**2).sum(axis=2)))
        area[:] = np.clip(np.rint(values), 0, 255)
    buffer = BytesIO()
    Image.fromarray(image).save(buffer, format="PNG", compress_level=6)
    return buffer.getvalue()


def patina(g):
    """Add warm dust only in sheltered joints and a rubbed finish near contact patches."""
    sockets = [n["translation"] for n in g.doc["nodes"] if n["name"] in ("Grip_R", "Grip_L", "BoltGrip")]
    for node in g.doc["nodes"]:
        if "mesh" not in node or node["name"] == "Belt":
            continue
        part, = g.doc["meshes"][node["mesh"]]["primitives"]
        a = part["attributes"]
        xyz = g.read(a["POSITION"]) + np.asarray(node.get("translation", [0,0,0]))
        x, y, z = xyz.T
        up = g.read(a["NORMAL"])[:, 1]
        tile = tiles(g.read(a["TEXCOORD_0"]))
        tint = g.read(a["COLOR_0"]).copy()
        rgb = tint[:, :3]/65535.
        # The supplied monochrome vertex tint already encodes occlusion from the Blender BVH.
        sheltered = np.clip((.83-rgb[:, 0])*2.4, 0, 1)
        broken = .55 + .23*np.sin(426*x+819*z) + .22*np.sin(871*y-238*z)
        dust = sheltered * broken * np.clip(.36+up, 0, 1) * np.clip(.83-5*y,.15,1.)
        dust *= np.isin(tile, [0,1,2,3,5,7,8,9,14,15])
        rgb += dust[:, None]*[.26,.135,.052]
        contact = np.maximum.reduce([np.clip(1.-np.sum((xyz-p)**2, axis=1)/.054**2, 0, 1) for p in sockets])
        contact *= np.isin(tile, [1,2,3,5,7,9,14,15])
        if node["name"] == "Trigger":
            contact[:] = 1.
            rgb = np.maximum(rgb, .56)
        rgb += (1-rgb)*(.44*contact*broken)[:, None]
        tint[:, :3] = np.rint(np.clip(rgb, 0, 1)*65535)
        g.write(a["COLOR_0"], tint)


def hinge_mount(g):
    """Move the entire vented M-75 scope rail into the lid's local frame."""
    nodes = {n["name"]: n for n in g.doc["nodes"]}
    body, lid = (g.doc["meshes"][nodes[n]["mesh"]]["primitives"][0] for n in ("Body", "FeedCover"))
    p = g.read(body["attributes"]["POSITION"]) * 1000
    mount = (p[:, 1] >= 53) & (p[:, 0] > -212) & (p[:, 0] < 16) & (abs(p[:, 2]) < 25)
    faces = g.read(body["indices"]).reshape(-1, 3)
    selected = mount[faces].all(axis=1)
    assert selected.sum() == 7156 and np.array_equal(selected, mount[faces].any(axis=1))
    pivot = np.array(nodes["FeedCover"]["translation"], dtype="<f4")
    base = len(g.read(lid["attributes"]["POSITION"]))
    keep, fixed = np.unique(faces[~selected].ravel(), return_inverse=True)
    moving, local = np.unique(faces[selected].ravel(), return_inverse=True)
    assert base + len(moving) < 65536 and len(keep) + len(moving) == len(p)
    assert not np.intersect1d(keep, moving).size
    old = g.read(lid["indices"])
    extra = (local + base).reshape(-1, 1).astype(old.dtype)
    g.write(lid["indices"], np.concatenate([old, extra]))
    g.write(body["indices"], fixed.reshape(-1, 1).astype(faces.dtype))
    for name, index in body["attributes"].items():
        target = lid["attributes"][name]
        data = g.read(index)
        attachment = data[moving]
        if name == "POSITION":
            attachment = attachment - pivot
            assert np.max(np.abs(attachment + pivot - data[moving])) < 2e-8
        g.write(index, data[keep])
        g.write(target, np.concatenate([g.read(target), attachment]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="replace runtime GLBs and operator.json")
    parser.add_argument("models", nargs="*", help="default: all five")
    args = parser.parse_args()
    previous = json.loads(OUT.read_text()) if OUT.exists() else {}
    records = previous.copy()
    cache = {}
    textures = dict(row.split() for row in (SRC / "checks/textures.txt").read_text().splitlines()[1:])
    for key in args.models or ASSETS:
        asset = ASSETS[key]
        original = (SRC/asset["file"]).read_bytes()
        assert digest(original) == asset["sha256"]
        g = GLB(original)
        record = split(g, key)
        patina(g)
        if key == "lmg":
            hinge_mount(g)
        images = {}
        for image in g.doc["images"]:
            name, i = image["name"], image["bufferView"]
            assert digest(g.views[i]) == textures[name]
            if name != "BlackColor":
                source = digest(g.views[i])
                if source not in cache:
                    cache[source] = coat(name, g.views[i])
                g.views[i] = cache[source]
            images[name] = digest(g.views[i])
        result = g.encode()
        record.update(sha256=digest(result), bytes=len(result), textures=images)
        target = PROJECT / asset["current_project_path"].removeprefix("res://")
        if args.write:
            current = digest(target.read_bytes())
            assert current in (asset["sha256"], previous.get(key, {}).get("sha256"), digest(result)), key
            target.write_bytes(result)
        assert target.read_bytes() == result, key
        records[key] = record
        print(key, record["triangles"], record["sha256"])
    if not args.models:
        assert all(record["textures"] == images for record in records.values())
    if args.write:
        OUT.write_text(json.dumps(records, indent=2) + "\n")
    assert records == json.loads(OUT.read_text())


if __name__ == "__main__":
    main()
