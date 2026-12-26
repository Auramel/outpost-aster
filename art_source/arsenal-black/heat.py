"""Validate the original and HQ Operator GLBs and trim FX-01/04 meshes in Body space. Python 3.9+."""
import argparse
from base64 import b64encode
from hashlib import sha256
import json
from math import dist, hypot
from pathlib import Path
from struct import iter_unpack, pack, unpack_from

SRC = Path(__file__).resolve().parent
PROJECT = SRC.parent.parent
# Inner radius, outer radius, axial fade length and start of metal, in mm from Muzzle.
LIMITS = {
    "rifle": (6.6, 13.1, 41, 0),
    "lmg": (6.9, 14.8, 61, 0),
    "shotgun": (9.2, 12.8, 34, 0),
    "sniper": (8, 18.9, 53, 0),
    # The first 9 mm are a separate Cover and the rubber rim of Body.
    "launcher": (48.4, 56.1, 28, 9.019),
}


def geometry(key, item):
    raw = (PROJECT / item["current_project_path"].removeprefix("res://")).read_bytes()
    original = (SRC / item["file"]).read_bytes()
    assert sha256(original).hexdigest() == item["sha256"], key
    record = json.loads((SRC / "operator.json").read_text())[key]
    assert len(raw) == record["bytes"] and sha256(raw).hexdigest() == record["sha256"], key
    end = 20 + unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20:end])
    binary = memoryview(raw)[end + 8:]

    def view(index):
        info = doc["bufferViews"][index]
        start = info.get("byteOffset", 0)
        return binary[start:start + info["byteLength"]]

    def array(index):
        info = doc["accessors"][index]
        assert not info.get("byteOffset") and "byteStride" not in doc["bufferViews"][info["bufferView"]]
        count = {"VEC3": 3, "VEC2": 2, "SCALAR": 1}[info["type"]]
        kind = {5123: "H", 5125: "I", 5126: "f"}[info["componentType"]]
        return list(iter_unpack(f"<{count}{kind}", view(info["bufferView"])))

    images = {img["name"]: sha256(view(img["bufferView"])).hexdigest() for img in doc["images"]}
    assert images == record["textures"]
    nodes = {node["name"]: node for node in doc["nodes"]}
    checks = json.loads((SRC / item["contract"]).read_text())
    expected = item["mesh_nodes"] + item["socket_nodes"] + ["Trigger", "TriggerPad"]
    assert set(nodes) == set(expected) and len(doc["nodes"]) == len(expected)
    roots = [doc["nodes"][i]["name"] for i in doc["scenes"][doc["scene"]]["nodes"]]
    assert "Trigger" in roots and "TriggerPad" not in roots
    pad, = nodes["Trigger"]["children"]
    assert doc["nodes"][pad]["name"] == "TriggerPad" and "mesh" not in nodes["TriggerPad"]
    checks["pivots"]["Trigger"] = record["pivot"]
    checks["sockets"]["TriggerPad"] = record["pad_local"]
    for name, position in {**checks["pivots"], **checks["sockets"]}.items():
        node = nodes[name]
        assert dist(position, node.get("translation", [0, 0, 0])) < 1e-6
        assert not {"matrix", "scale", "rotation"}.intersection(node)
    if key == "lmg":
        assert doc["nodes"][nodes["Magazine"]["children"][0]]["name"] == "Belt"
    total = 0
    for name in item["mesh_nodes"] + ["Trigger"]:
        part, = doc["meshes"][nodes[name]["mesh"]]["primitives"]
        assert part["material"] == 0 and part.get("mode", 4) == 4
        assert set(part["attributes"]) >= {"POSITION", "NORMAL", "TEXCOORD_0", "TANGENT", "COLOR_0"}
        count = doc["accessors"][part["indices"]]["count"]
        if name == "Trigger":
            assert count == 3 * record["triangles"] > 0
        total += count
    assert total == 3 * item["triangles"]
    body, = doc["meshes"][nodes["Body"]["mesh"]]["primitives"]
    a = body["attributes"]
    return (nodes["Muzzle"]["translation"], array(a["POSITION"]), array(a["NORMAL"]),
            array(a["TEXCOORD_0"]), [i for i, in array(body["indices"])])


def trim(key, muzzle, points, normals, uv, indices):
    inner, outer, depth, start = LIMITS[key]
    selected = {}
    for i, (x, y, z) in enumerate(points):
        offset = 1000 * (x - muzzle[0])
        if not -0.01 <= offset <= depth:
            continue
        radius = 1000 * hypot(y - muzzle[1], z - muzzle[2])
        # See source/finish.py. The glTF V axis is inverted relative to Blender.
        u, v = uv[i]
        tile = int(4*u) + 4*int(4*(1-v))
        if not inner <= radius <= outer or tile not in (2, 3, 15):
            continue
        t = min(1., max(0., ((offset - start)/(depth - start) - .16)/.84))
        opacity = round(255 * (1 - t*t*(3 - 2*t)))
        # Retain the FX-04 55 micron lift along the original split normal.
        position = tuple(p + .000055*n for p, n in zip(points[i], normals[i]))
        selected[i] = (position, opacity)
    vertices = {}
    faces = []
    for j in range(0, len(indices), 3):
        a, b, c = indices[j:j + 3]
        if a in selected and b in selected and c in selected:
            # Godot front faces are clockwise, glTF counterclockwise.
            for i in (a, c, b):
                vertex = selected[i]
                faces.append(vertices.setdefault(vertex, len(vertices)))
    assert 10 < len(vertices) < 65536 and max(alpha for _, alpha in vertices) == 255
    front = min(point[0] for point, _ in vertices)
    assert abs(front - muzzle[0] - start*.001) < .00015
    return vertices, faces


def resource(name, vertices, faces):
    def encoded(data):
        return b64encode(data).decode("ascii")

    axes = list(zip(*(position for position, _ in vertices)))
    bounds = [min(axis) for axis in axes] + [max(axis)-min(axis) for axis in axes]
    coords = b"".join(pack("<3f", *position) for position, _ in vertices)
    colors = b"".join(bytes((255, 255, 255, alpha)) for _, alpha in vertices)
    indices = pack(f"<{len(faces)}H", *faces)
    # Same Godot 4 ArrayMesh format as the supplied FX-04 masks (position, color, index).
    return f'''[gd_resource type="ArrayMesh" format=4]

[resource]
resource_name = "{name}"
_surfaces = [{{
"aabb": AABB({", ".join(map(str, bounds))}),
"attribute_data": PackedByteArray("{encoded(colors)}"),
"format": 34359742473,
"index_count": {len(faces)},
"index_data": PackedByteArray("{encoded(indices)}"),
"primitive": 3,
"uv_scale": Vector4(0, 0, 0, 0),
"vertex_count": {len(vertices)},
"vertex_data": PackedByteArray("{encoded(coords)}")
}}]
'''


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="replace runtime masks instead of comparing")
    args = parser.parse_args()
    for key, entry in json.loads((SRC / "manifest.json").read_text())["assets"].items():
        target = "fx01/masks/Body.tres" if key == "rifle" else f"fx04/kit/masks/{key}.tres"
        path = PROJECT / "assets" / target
        vertices, faces = trim(key, *geometry(key, entry))
        result = resource(path.stem, vertices, faces)
        if args.write:
            path.write_text(result)
        assert path.read_text() == result, target
        print(f"{key}: {entry['triangles']} model triangles, {len(faces)//3} heat triangles")
