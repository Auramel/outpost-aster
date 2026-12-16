"""Pack the approved canyon topography in its original layout for Godot."""

from array import array
from collections import defaultdict
from copy import deepcopy
import json
from math import floor
from pathlib import Path
import struct
import sys

SCALE = .52
ORIGIN = (4.16, 0.0, 4.096)
NEAR = "Sand • Wadi and iron sands"
FAR = "Sand • Salt pan and distant ridge"
COMPONENTS = {5121: "B", 5123: "H", 5125: "I", 5126: "f"}
ATTRIBUTES = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def to_world(position):
    return tuple(value * SCALE + offset for value, offset in zip(position, ORIGIN))


class Canyon:
    def __init__(self, path):
        with path.open("rb") as stream:
            magic, version, _ = struct.unpack("<4sII", stream.read(12))
            length, tag = struct.unpack("<I4s", stream.read(8))
            assert (magic, version, tag) == (b"glTF", 2, b"JSON")
            self.doc = json.loads(stream.read(length))
            length, tag = struct.unpack("<I4s", stream.read(8))
            assert tag == b"BIN\0"
            self.binary = stream.read(length)
        self.mesh_nodes = [node for node in self.doc["nodes"] if "mesh" in node]
        self.named = {node["name"]: node for node in self.mesh_nodes}

    def primitives(self, node):
        assert not any(attr in node for attr in ("translation", "scale", "rotation", "matrix", "children"))
        return self.doc["meshes"][node["mesh"]]["primitives"]

    def stream(self, accessor_id):
        accessor = self.doc["accessors"][accessor_id]
        view = self.doc["bufferViews"][accessor["bufferView"]]
        assert "sparse" not in accessor
        elements = ATTRIBUTES[accessor["type"]]
        field = struct.Struct("<" + COMPONENTS[accessor["componentType"]] * elements)
        start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        stride = view.get("byteStride", field.size)
        return [field.unpack_from(self.binary, start + row * stride) for row in range(accessor["count"])]


class Glb:
    def __init__(self, source):
        self.source = source
        self.raw = bytearray()
        self.material_ids = {}
        self.doc = {
            "asset": deepcopy(source.doc["asset"]), "scene": 0, "scenes": [{"nodes": []}],
            "extensionsUsed": ["KHR_materials_emissive_strength", "KHR_materials_specular"],
            "nodes": [], "meshes": [], "materials": [], "accessors": [], "bufferViews": [],
            "buffers": [{"byteLength": 0}],
        }

    def attribute(self, values, fields, template):
        flat = array(COMPONENTS[template["componentType"]], (value for item in values for value in item))
        self.raw.extend(b"\0" * (-len(self.raw) % 4))
        stride = flat.tobytes()
        slot = len(self.doc["bufferViews"])
        self.doc["bufferViews"].append({"buffer": 0, "byteOffset": len(self.raw), "byteLength": len(stride),
                                        "target": fields})
        self.raw.extend(stride)
        spec = {key: template[key] for key in ("componentType", "type", "normalized") if key in template}
        spec.update({"bufferView": slot, "count": len(values)})
        if "min" in template:
            zipped = list(zip(*values))
            spec["min"] = [min(values) for values in zipped]
            spec["max"] = [max(values) for values in zipped]
        target = len(self.doc["accessors"])
        self.doc["accessors"].append(spec)
        return target

    def primitive(self, source, attrs, indices):
        mapping = {}
        ordered = []
        index_data = []
        for vertex in indices:
            if vertex not in mapping:
                mapping[vertex] = len(ordered)
                ordered.append(vertex)
            index_data.append((mapping[vertex],))
        streams = {}
        for tag, values in attrs.items():
            template = self.source.doc["accessors"][source["attributes"][tag]]
            streams[tag] = self.attribute([values[index] for index in ordered], 34962, template)
        material = source["material"]
        if material not in self.material_ids:
            self.material_ids[material] = len(self.doc["materials"])
            self.doc["materials"].append(deepcopy(self.source.doc["materials"][material]))
        stored = self.attribute(index_data, 34963, {"componentType": 5125, "type": "SCALAR"})
        return {"attributes": streams, "indices": stored, "material": self.material_ids[material]}

    def add(self, node, *, tile_width=0):
        chunks = defaultdict(list)
        for primitive in self.source.primitives(node):
            attrs = {key: self.source.stream(idx) for key, idx in primitive["attributes"].items()}
            attrs["POSITION"] = [to_world(p) for p in attrs["POSITION"]]
            indices = [value[0] for value in self.source.stream(primitive["indices"])]
            if tile_width <= 0:
                chunks[()].append(self.primitive(primitive, attrs, indices))
                continue
            tiles = defaultdict(list)
            for i in range(0, len(indices), 3):
                face = indices[i:i + 3]
                corners = [attrs["POSITION"][index] for index in face]
                x, _, z = (sum(axis) / 3 for axis in zip(*corners))
                tiles[floor(x / tile_width), floor(z / tile_width)].extend(face)
            for tile, faces in sorted(tiles.items()):
                chunks[tile].append(self.primitive(primitive, attrs, faces))
        for tile, primitives in sorted(chunks.items()):
            name = node["name"] + (f" {tile[0]} {tile[1]}" if tile else "")
            self.doc["scenes"][0]["nodes"].append(len(self.doc["nodes"]))
            self.doc["nodes"].append({"name": name, "mesh": len(self.doc["meshes"])})
            self.doc["meshes"].append({"name": name, "primitives": primitives})

    def save(self, path):
        self.raw.extend(b"\0" * (-len(self.raw) % 4))
        self.doc["buffers"][0]["byteLength"] = len(self.raw)
        payload = json.dumps(self.doc, separators=(",", ":"), ensure_ascii=False).encode()
        payload += b" " * (-len(payload) % 4)
        with path.open("wb") as stream:
            stream.write(struct.pack("<4sIII4s", b"glTF", 2, 28 + len(payload) + len(self.raw), len(payload), b"JSON"))
            stream.write(payload)
            stream.write(struct.pack("<I4s", len(self.raw), b"BIN\0"))
            stream.write(self.raw)
        print(path.name, len(self.doc["nodes"]), path.stat().st_size)


def is_hive(name):
    return name.startswith(("Cave_", "Hive", "Nest_"))


def pack_map(source, output):
    groups = {name: Glb(source) for name in ("ground", "cliffs", "scree", "hive")}
    contacts = ("Rock • Eastern divide", "Rock • Western divide", "Rock • West escarpment",
                "Rock • Eastern shoulder", "Rock • Fore arête", "Rock • Outer shelves",
                "Rock • Distant headwall", "Rock • Red bluff", "Rock • Sunstep fault",
                "Rock • Wind-cut screen", "Rock • The long crossing", "Rock • Twin windows",
                "Rock • Flint pinnacles", "Rock • West needles")
    for node in source.mesh_nodes:
        name = node["name"]
        if name in (NEAR, FAR, "Sand • Hinterland"):
            tiles = 56 if name != "Sand • Hinterland" else 0
            groups["ground"].add(node, tile_width=tiles)
        elif is_hive(name):
            groups["hive"].add(node)
        elif name.startswith(contacts):
            groups["cliffs"].add(node)
        elif name.startswith(("Rock • ", "Sand • ", "Distant • ")):
            groups["scree"].add(node)
    for name, pack in groups.items():
        pack.save(output / f"authored_{name}.glb")


def survey(source, output):
    with output.open("w") as stream:
        print('[gd_resource type="Resource" format=3]\n\n[resource]', file=stream)
        for tag, name, spacing in [("near", NEAR, 1.55), ("far", FAR, 3.10)]:
            surface = source.primitives(source.named[name])[0]
            points = source.stream(surface["attributes"]["POSITION"])
            west = min(p[0] for p in points)
            north = min(p[2] for p in points)
            cells = [(round((x - west) / spacing), round((z - north) / spacing)) for x, _, z in points]
            columns = max(i for i, _ in cells) + 1
            rows = max(j for _, j in cells) + 1
            heights = [None] * (columns * rows)
            for (_, height, _), (i, j) in zip(points, cells):
                heights[i * rows + j] = height * SCALE
            assert all(value is not None for value in heights)
            diagonal = [0] * ((columns - 1) * (rows - 1))
            indices = source.stream(surface["indices"])
            for face in zip(indices[::3], indices[1::3], indices[2::3]):
                corners = {cells[key[0]] for key in face}
                i = min(p[0] for p in corners)
                j = min(p[1] for p in corners)
                if {(i, j), (i + 1, j + 1)}.issubset(corners):
                    diagonal[i * (rows - 1) + j] = 1
            start_x, _, start_z = to_world((west, 0.0, north))
            print(f"metadata/{tag}_start = Vector2({start_x:.7f}, {start_z:.7f})", file=stream)
            print(f"metadata/{tag}_step = {spacing * SCALE:.7f}", file=stream)
            print(f"metadata/{tag}_size = Vector2i({columns}, {rows})", file=stream)
            print(f"metadata/{tag}_height = PackedFloat32Array(", file=stream)
            print(",\n".join(",".join(f"{h:.6f}" for h in heights[index:index + rows])
                              for index in range(0, len(heights), rows)) + ")", file=stream)
            print(f"metadata/{tag}_diagonal = PackedByteArray(", file=stream)
            print(",\n".join(",".join(map(str, diagonal[index:index + rows - 1]))
                              for index in range(0, len(diagonal), rows - 1)) + ")", file=stream)


def main():
    source, output = map(Path, sys.argv[1:3])
    output.mkdir(parents=True, exist_ok=True)
    model = Canyon(source / "Canyon.glb")
    pack_map(model, output)
    survey(model, output / "authored_height.tres")


if __name__ == "__main__":
    main()
