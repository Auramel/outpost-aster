"""Split the supplied static Aster-02 GLB without changing any vertex or map.

Collect evaluated source positions with the supplied Export/collect.py before
running this script. It uses the original exporter's verified triangle order to
recover source-object provenance, then changes only index ownership.

Run with Python and NumPy (including Blender's bundled Python):
blender -b --python asset_partition.py -- Aster-02.glb asset-source Aster-02-runtime.glb
"""
import collections
import json
import struct
import sys
from pathlib import Path

import numpy as np


ORIGINAL_GROUPS = ("Spine", "Fairing", "Block", "Contour", "Tail", "Trim")
ATTRIBUTES = {
    "POSITION": "VEC3",
    "NORMAL": "VEC3",
    "TANGENT": "VEC4",
    "TEXCOORD_0": "VEC2",
}
PARTS = ("Body", "Magazine", "Bolt")
BOLT_OBJECTS = {"Panel.413", "Panel.415", "Panel.417", "Panel.419"}
MAGAZINE_OBJECTS = (
    {"Contour.001"}
    | {f"Panel.{i:03d}" for i in (*range(218, 259), *range(297, 301))}
    | {f"Disc.{i:03d}" for i in range(90, 102)}
)
TYPE_LENGTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
GLTF_TYPES = {5123: "<u2", 5125: "<u4", 5126: "<f4"}


def read_glb(path):
    with path.open("rb") as file:
        magic, version, _ = struct.unpack("<4sII", file.read(12))
        assert (magic, version) == (b"glTF", 2)
        size, kind = struct.unpack("<I4s", file.read(8))
        assert kind == b"JSON"
        document = json.loads(file.read(size))
        size, kind = struct.unpack("<I4s", file.read(8))
        assert kind == b"BIN\0"
        return document, file.read(size)


def part_id(collection, name):
    if collection.startswith("03") and name in MAGAZINE_OBJECTS:
        return 1
    if collection.startswith("05b") and name in BOLT_OBJECTS:
        return 2
    return 0


def recover_source_triangles(source_folder):
    """Reproduce only the input order and position math from Export/export.py."""
    manifest, materials = json.loads((source_folder / "source.json").read_text())
    raw = np.fromfile(source_folder / "scene.bin", "<f4").reshape(-1, 3, 7)
    axis = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], dtype=np.float32)
    long_axis_size = float(np.ptp(raw[:, :, 0]))
    batches = collections.defaultdict(list)
    source_keys = sorted({item[0] for item in manifest})
    assert len(source_keys) == len(ORIGINAL_GROUPS)
    group_names = dict(zip(source_keys, ORIGINAL_GROUPS))

    start = 0
    for collection, name, num_triangles, material_names in manifest:
        triangles = raw[start:start + num_triangles]
        start += num_triangles
        positions = triangles[:, :, :3]
        face_normals = np.cross(positions[:, 1] - positions[:, 0], positions[:, 2] - positions[:, 0])
        lengths = np.linalg.norm(face_normals, axis=1)
        valid = lengths > 1e-11
        face_normals /= np.maximum(lengths[:, None], 1e-16)
        dominant_axis = np.argmax(abs(face_normals), axis=1)
        group = group_names[collection]
        part = part_id(collection, name)
        for material_index, material in enumerate(material_names):
            emissive = int(materials[material][-1] > 0)
            for axis_index in range(3):
                selected = (triangles[:, 0, 6] == material_index) & valid & (dominant_axis == axis_index)
                coords = (positions[selected].reshape(-1, 3) @ axis.T / long_axis_size).reshape(-1, 3, 3)
                emitted = np.linalg.norm(np.cross(coords[:, 1] - coords[:, 0], coords[:, 2] - coords[:, 0]), axis=1) > 1e-13
                if emitted.any():
                    batches[group, emissive].append((coords[emitted], part))
    return batches


def write_glb(path, document, buffer):
    encoded = json.dumps(document, separators=(",", ":"), allow_nan=False).encode()
    encoded += b" " * (-len(encoded) % 4)
    header = struct.pack("<4sII", b"glTF", 2, 28 + len(encoded) + len(buffer))
    with path.open("wb") as file:
        file.write(header)
        file.write(struct.pack("<I4s", len(encoded), b"JSON"))
        file.write(encoded)
        file.write(struct.pack("<I4s", len(buffer), b"BIN\0"))
        file.write(buffer)


def label_triangles(terms, actual_positions):
    authored_positions = np.concatenate([coords for coords, _ in terms])
    raw_labels = np.concatenate([np.full(len(coords), part, np.int8) for coords, part in terms])
    if authored_positions.shape == actual_positions.shape and np.max(abs(authored_positions - actual_positions)) <= 2e-6:
        return raw_labels

    # Blender versions can choose different quad diagonals or triangle order.
    # Recover the object owning all three corners; source positions are not
    # substituted into the GLB and never affect the runtime vertex values.
    scale = 200000.0
    source_cells = np.rint(authored_positions * scale).astype(np.int32)
    desired_cells = np.rint(actual_positions * scale).astype(np.int32)
    owners = {}
    source_faces = {}
    for triangle, part in zip(source_cells, raw_labels):
        points = tuple(tuple(point) for point in triangle)
        mask = 1 << int(part)
        for key in points:
            owners[key] = owners.get(key, 0) | mask
        key = tuple(sorted(points))
        source_faces[key] = source_faces.get(key, 0) | mask

    labels = []
    for triangle in desired_cells:
        points = tuple(tuple(point) for point in triangle)
        mask = owners.get(points[0], 0) & owners.get(points[1], 0) & owners.get(points[2], 0)
        if mask not in (1, 2, 4):
            mask = source_faces.get(tuple(sorted(points)), 0)
        assert mask in (1, 2, 4), (points, mask, [owners.get(point) for point in points])
        labels.append(mask.bit_length() - 1)
    return np.array(labels, np.int8)


def partition(source_path, source_folder, destination):
    source, source_data = read_glb(source_path)
    ownership = recover_source_triangles(source_folder)
    def classify(name, material, positions):
        terms = ownership.pop((name, material))
        if {part for _, part in terms} == {0}:
            return np.zeros(len(positions), np.int8)
        return label_triangles(terms, positions)

    repack(source, source_data, destination, PARTS, classify, 176488)
    assert not ownership


def repack(source, source_data, destination, parts, classify, expected, additions=()):
    """Regroup source triangles by visibility, keeping vertex attributes and images."""
    output = dict(source)
    output["nodes"] = [{"name": source["nodes"][0]["name"], "children": list(range(1, len(parts) + 1))}]
    output["meshes"] = []
    output["accessors"] = []
    output["bufferViews"] = []
    data = bytearray()

    def unpack_accessor(index):
        accessor = source["accessors"][index]
        view = source["bufferViews"][accessor["bufferView"]]
        width = TYPE_LENGTH[accessor["type"]]
        return np.frombuffer(
            source_data,
            dtype=GLTF_TYPES[accessor["componentType"]],
            offset=view.get("byteOffset", 0) + accessor.get("byteOffset", 0),
            count=accessor["count"] * width,
        ).reshape(accessor["count"], width)

    def add_view(payload, target=None):
        view = {"buffer": 0, "byteOffset": len(data), "byteLength": len(payload)}
        if target is not None:
            view["target"] = target
        output["bufferViews"].append(view)
        data.extend(payload)
        data.extend(bytes(-len(data) % 4))
        return len(output["bufferViews"]) - 1

    def add_accessor(array, accessor_type, component, position=False):
        target = 34963 if accessor_type == "SCALAR" else 34962
        accessor = {
            "bufferView": add_view(array.tobytes(), target),
            "componentType": component,
            "count": len(array),
            "type": accessor_type,
        }
        if position:
            accessor.update(min=array.min(axis=0).tolist(), max=array.max(axis=0).tolist())
        output["accessors"].append(accessor)
        return len(output["accessors"]) - 1

    # Preserve the source's encoded PNG bytes, PBR materials, sampler and textures.
    output["images"] = []
    for image in source["images"]:
        view = source["bufferViews"][image["bufferView"]]
        start = view.get("byteOffset", 0)
        payload = source_data[start:start + view["byteLength"]]
        output["images"].append(dict(image, bufferView=add_view(payload)))

    batches = collections.defaultdict(list)
    for mesh in source["meshes"]:
        for primitive in mesh["primitives"]:
            material = primitive["material"]
            original_attributes = {name: unpack_accessor(index) for name, index in primitive["attributes"].items()}
            assert tuple(original_attributes) == tuple(ATTRIBUTES)
            original_triangles = unpack_accessor(primitive["indices"]).reshape(-1, 3)
            labels = classify(mesh["name"], material, original_attributes["POSITION"][original_triangles])
            for selected_part in np.unique(labels):
                if selected_part == -1:  # excluded from the runtime model
                    continue
                indices = original_triangles[labels == selected_part]
                used, remapped = np.unique(indices, return_inverse=True)
                attributes = {name: values[used] for name, values in original_attributes.items()}
                batches[selected_part, material].append((remapped.reshape(-1), attributes))
    for part, material, indices, attributes in additions:
        batches[part, material].append((indices, attributes))

    total = 0
    for part, name in enumerate(parts):
        output["nodes"].append({"name": name, "mesh": part})
        mesh = {"name": name, "primitives": []}
        output["meshes"].append(mesh)
        for material in range(len(source["materials"])):
            pieces = batches.get((part, material))
            if not pieces:
                continue
            indices = []
            offset = 0
            for index, attributes in pieces:
                indices.append(index + offset)
                offset += len(attributes["POSITION"])
            index_size, index_type = ("<u2", 5123) if offset <= 65535 else ("<u4", 5125)
            vertices = {key: np.concatenate([attributes[key] for _, attributes in pieces]) for key in ATTRIBUTES}
            positions = vertices["POSITION"]
            count = sum(map(len, indices)) // 3
            print(f"{name} material {material}: {count} triangles; bbox {positions.min(axis=0)} to {positions.max(axis=0)}")
            mesh["primitives"].append({
                "attributes": {key: add_accessor(vertices[key], layout, 5126, key == "POSITION") for key, layout in ATTRIBUTES.items()},
                "indices": add_accessor(np.concatenate(indices).astype(index_size), "SCALAR", index_type),
                "material": material,
            })
            total += count
    assert total == expected
    output["buffers"] = [{"byteLength": len(data)}]
    write_glb(destination, output, data)
    print(f"{destination}: {total} source triangles; original attributes, UVs and PNGs retained")


if __name__ == "__main__":
    arguments = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    partition(*map(Path, arguments))
