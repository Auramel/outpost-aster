"""Extract and rebase the seven authored Red Canyon floodlight fittings."""

import argparse
import copy
import json
from pathlib import Path
import struct
from zipfile import ZipFile


def unpack_glb(data):
    magic, version, byte_length, json_length, kind = struct.unpack_from("<4sIII4s", data)
    assert (magic, version, byte_length, kind) == (b"glTF", 2, len(data), b"JSON")
    end = 20 + json_length
    bin_length, kind = struct.unpack_from("<I4s", data, end)
    assert kind == b"BIN\0" and end + 8 + bin_length == len(data)
    return json.loads(data[20:end]), memoryview(data)[end + 8:]


def pack_glb(document, payload):
    chars = json.dumps(document, separators=(",", ":"), ensure_ascii=False).encode()
    chars += b" " * (-len(chars) % 4)
    byte_length = 20 + len(chars) + 8 + len(payload)
    return (struct.pack("<4sIII4s", b"glTF", 2, byte_length, len(chars), b"JSON") + chars +
            struct.pack("<I4s", len(payload), b"BIN\0") + payload)


# Blender-authored attachment anchors in glTF coordinates (X, Z, −Y).
ANCHORS = (
    (-54.0, 40.0, -3.207), (-25.05, 35.5, -3.238),
    (-17.5, 17.4, 20.447), (1.5, 17.4, 20.447),
    (13.0, 28.38, 15.68), (24.0, 28.38, 17.43), (35.0, 28.38, 16.12),
)


def minus(a, b):
    return [x - y for x, y in zip(a, b)]


def pivot_for(style, anchor):
    if style == "Bridge":
        return [anchor[0], anchor[1] - 1.40, anchor[2] + 1.02]
    scale = {"Drum": 1.16, "Gate": 0.88}[style]
    return [anchor[0], anchor[1] - 0.65 * scale, anchor[2] + 1.74 * scale]


def extract(document, original_bytes):
    result = {
        "asset": document["asset"],
        "scene": 0,
        "scenes": [{"name": "Red Canyon Floodlights", "nodes": []}],
        "nodes": [],
        "meshes": [],
        "materials": [],
        "accessors": [],
        "bufferViews": [],
        "extensionsUsed": ["KHR_materials_emissive_strength", "KHR_materials_specular"],
        "buffers": [],
    }
    packed = bytearray()
    remapped = {"accessors": {}, "bufferViews": {}, "materials": {}, "meshes": {}}

    def append(key, value):
        index = len(result[key])
        result[key].append(value)
        return index

    def transfer(key, index):
        if index in remapped[key]:
            return remapped[key][index]
        value = copy.deepcopy(document[key][index])
        if key == "bufferViews":
            assert value["buffer"] == 0
            offset = value.get("byteOffset", 0)
            size = value["byteLength"]
            packed.extend(b"\0" * (-len(packed) % 4))
            value["byteOffset"] = len(packed)
            packed.extend(original_bytes[offset:offset+size])
            assert packed[value["byteOffset"]:] == original_bytes[offset:offset+size]
        elif key == "accessors":
            assert "sparse" not in value
            value["bufferView"] = transfer("bufferViews", value["bufferView"])
        elif key == "meshes":
            for primitive in value["primitives"]:
                assert not primitive.get("extensions")
                primitive["material"] = transfer("materials", primitive["material"])
                primitive["indices"] = transfer("accessors", primitive["indices"])
                for attribute, source in primitive["attributes"].items():
                    primitive["attributes"][attribute] = transfer("accessors", source)
        destination = append(key, value)
        remapped[key][index] = destination
        return destination

    nodes_by_name = {node["name"]: node for node in document["nodes"] if "name" in node}
    ext = "KHR_lights_punctual"
    provenance = []
    for index, anchor in enumerate(ANCHORS):
        rank = index + 1
        style = ["Drum", "Drum", "Gate", "Gate", "Bridge", "Bridge", "Bridge"][index]
        source_name = f"Flood_{rank:02d}_{style}"
        native = nodes_by_name[source_name]
        pivot = pivot_for(style, anchor)
        angle = document["extensions"][ext]["lights"][native["extensions"][ext]["light"]]["spot"]["outerConeAngle"]
        mount = nodes_by_name[f"{source_name} • mount"]
        optic = nodes_by_name[f"{source_name} • optic"]
        assert set(mount) == {"mesh", "name"} and set(optic) == {"mesh", "name"}

        panel = append("nodes", {"name": "Mount", "mesh": transfer("meshes", mount["mesh"]),
                                 "translation": [-x for x in anchor]})
        head = append("nodes", {"name": "Optic", "mesh": transfer("meshes", optic["mesh"]),
                                "translation": [-x for x in pivot]})
        emitter = append("nodes", {"name": "Emitter", "translation": minus(native["translation"], pivot),
                                   "rotation": native["rotation"]})
        hinge = append("nodes", {"name": "Hinge", "children": [head, emitter], "translation": minus(pivot, anchor)})
        lamp = append("nodes", {"name": f"Lamp{rank:02d}", "children": [panel, hinge],
                                "translation": anchor})
        result["scenes"][0]["nodes"].append(lamp)
        provenance.append({"source_name": source_name, "origin": native["translation"],
                           "rotation": native["rotation"], "degrees": angle * 180.0 / 3.141592653589793, "anchor": anchor})

    packed.extend(b"\0" * (-len(packed) % 4))
    result["buffers"] = [{"byteLength": len(packed)}]
    assert len(result["meshes"]) == 14 and len(result["scenes"][0]["nodes"]) == 7
    return pack_glb(result, bytes(packed)), provenance


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Canyon.glb or the delivered ZIP")
    parser.add_argument("destination", type=Path, help="output floodlights.glb")
    args = parser.parse_args()
    if args.source.suffix == ".zip":
        with ZipFile(args.source) as archive:
            model = archive.read("Canyon.glb")
    else:
        model = args.source.read_bytes()
    geometry, binary = unpack_glb(model)
    result, provenance = extract(geometry, binary)
    args.destination.write_bytes(result)
    print(f"Extracted seven fixture groups and 14 meshes ({len(result):,} bytes).")
    print(json.dumps(provenance, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
