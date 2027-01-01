"""Check the geometry assumed by the officer's roof shadow optimization.

Run with Python 3.9+ and zstd on PATH. The inputs are the two source GLBs
and their existing Godot 4.7 little-endian RSCC scene imports (Zstandard).
This check never starts Godot or reimports a scene. An absent, stale or
unsupported import fails the check. It does not certify runtime poses,
object transforms, renderer state, light layers or shadow maps.
"""

import hashlib
import json
import math
from pathlib import Path
import re
import struct
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "assets/art/models"
OFFICER = ASSETS / "canyon23/garrison/officer.glb"
FORTRESS = ASSETS / "red_canyon/fortress_r5.glb"
BONE_COUNT = 59
OFFICER_SURFACES = 24
BONE_RADIUS_LIMIT = .464
EXPANDED_RADIUS = .50
POSE_SCALE_LIMIT = 1.02
ROOF_Y = 18.918
ROOF_Y_TOLERANCE = .002
MIN_LIGHT_Y = .65
MIN_ROOF_MARGIN = .74
ROOF_CORNERS = [(x, 0., z) for x in (10.9, 22.35) for z in (.9, 11.45)]
BRIDGE_SURFACES = 21
# Each tuple gives the stream index, XZ winding, expected format and LODs.
ROOF_STREAMS = ((2, 1, 0x820001001, 3), (7, -1, 0x820001001, 2),
                (23, 1, 0x82000704F, 3), (28, -1, 0x82000704F, 2))


def require(condition, message):
    if not condition:
        raise ValueError(message)


def quoted_field(text, name):
    matches = re.findall(rf'^{name}="([^"\n]+)"$', text, re.MULTILINE)
    require(len(matches) == 1, f"Expected one import field {name}")
    return matches[0]


def load_scene(source):
    metadata = source.with_suffix(".glb.import").read_text(encoding="utf-8")
    relative = source.relative_to(ROOT).as_posix()
    require(quoted_field(metadata, "source_file") == f"res://{relative}", "Wrong GLB import source")
    remap = quoted_field(metadata, "path")
    require(remap.startswith("res://.godot/imported/"), "Expected a Godot scene import")
    imported = (ROOT / remap.removeprefix("res://")).resolve()
    require(imported.parent == ROOT / ".godot/imported" and imported.suffix == ".scn" and
            imported.name.startswith(source.name + "-"), "Unexpected imported scene path")

    glb = source.read_bytes()
    receipt = imported.with_suffix(".md5").read_text(encoding="utf-8")
    raw = imported.read_bytes()
    require(hashlib.md5(glb).hexdigest() == quoted_field(receipt, "source_md5"),
            f"Stale import for {relative}, reimport with the project's Godot before checking")
    require(hashlib.md5(raw).hexdigest() == quoted_field(receipt, "dest_md5"),
            f"Imported scene differs from its receipt for {relative}")

    magic, version, size, json_size, chunk = struct.unpack_from("<4s4I", glb)
    require((magic, version, size, chunk) == (b"glTF", 2, len(glb), 0x4E4F534A) and
            20 + json_size <= size, "Unsupported GLB layout")
    model = json.loads(glb[20:20 + json_size])

    magic, mode, step, size = struct.unpack_from("<4s3I", raw)
    require(magic == b"RSCC" and mode == 2 and step == 4096 and 0 < size < 128 * 1024**2,
            "Unsupported RSCC compression or block size")
    count = size // step + 1
    lengths = struct.unpack_from(f"<{count}I", raw, 16)
    start = 16 + 4 * count
    end = start + sum(lengths)
    require(raw[end:] == b"RSCC", "Invalid RSCC block table")
    blob = subprocess.check_output(["zstd", "-qdc"], input=raw[start:end], timeout=15)
    require(len(blob) == size and struct.unpack_from("<5I", blob) == (0, 0, 4, 7, 6),
            "Unsupported Godot scene resource version or precision")
    receipt = {"source_sha256": hashlib.sha256(glb).hexdigest(),
               "scene_sha256": hashlib.sha256(blob).hexdigest()}
    return model, blob, receipt


def fields(data, name, tag):
    pattern = re.escape(name.encode() + b"\0" + struct.pack("<I", tag))
    return [match.end() for match in re.finditer(pattern, data)]


def u32(data, pos):
    return struct.unpack_from("<I", data, pos)[0]


def stream(data, pos):
    size = u32(data, pos)
    require(pos + 4 + size <= len(data), "Truncated packed array")
    return memoryview(data)[pos + 4:pos + 4 + size]


def skin_binds(data):
    require(b"mesh_to_skeleton_xform" not in data, "Officer uses an extra mesh-to-skeleton transform")
    label = b"Skin\0"
    start = data.index(label, data.index(label) + 1) + len(label)
    _, tag, count = struct.unpack_from("<3I", data, start)
    require(tag == 3 and count == BONE_COUNT, "Expected 59 named Godot skin bindings")
    cursor = start + 12
    joints = []
    for _ in range(count):
        _, tag, length = struct.unpack_from("<3I", data, cursor)
        cursor += 12
        require(tag == 44 and length > 1 and data[cursor + length - 1] == 0,
                "Invalid named binding")
        name = data[cursor:cursor + length - 1].decode("utf-8")
        cursor += length
        _, field, index, _, tag, *transform = struct.unpack_from("<2Ii2I12f", data, cursor)
        cursor += 68
        require((field, index, tag) == (3, -1, 17) and all(map(math.isfinite, transform)),
                f"Invalid inverse bind transform for {name}")
        joints.append((name, transform))
    return joints


def officer(model, data):
    require(len(model["skins"]) == len(model["meshes"]) == 1, "Expected one officer skin and mesh")
    primitives = model["meshes"][0]["primitives"]
    require(len(primitives) == OFFICER_SURFACES and not any(p.get("targets") for p in primitives),
            "Officer surface layout changed or contains morph targets")
    names = [model["nodes"][index]["name"] for index in model["skins"][0]["joints"]]
    binds = skin_binds(data)
    require(names == [name for name, _ in binds] and len(set(names)) == BONE_COUNT,
            "The named skin joints differ between the GLB and the scene")

    boxes = fields(data, "bone_aabbs", 30)
    weights = fields(data, "skin_data", 31)
    vertices = fields(data, "vertex_count", 3)
    formats = fields(data, "format", 40)
    require(len(boxes) == len(weights) == len(vertices) == len(formats) == OFFICER_SURFACES,
            "Expected 24 officer surfaces with bone AABBs and four weights per vertex")
    radii = [0.] * BONE_COUNT
    weight_sums = {}
    for number, (aabbs, skin, count, fmt) in enumerate(zip(boxes, weights, vertices, formats)):
        label = f"Officer surface {number}"
        vertex_count = u32(data, count)
        packed = stream(data, skin)
        require(fmt < count < skin < aabbs and
                struct.unpack_from("<Q", data, fmt)[0] == 0x800001C1F and
                len(packed) == vertex_count * 16, f"{label}: unsupported skin stream layout")
        box_count = u32(data, aabbs)
        require(0 < box_count <= BONE_COUNT, f"{label}: invalid bone box count")
        bounded = set()
        for index in range(box_count):
            tag, *box = struct.unpack_from("<I6f", data, aabbs + 4 + index * 28)
            require(tag == 15 and all(map(math.isfinite, box)), f"{label}: invalid bone box {index}")
            if box[3:] == [-1.] * 3:
                continue
            require(min(box[3:]) >= 0, f"{label}: inverted bone box {index}")
            bounded.add(index)
            # Godot stores the three rows of Basis followed by the origin.
            matrix = binds[index][1]
            for mask in range(8):
                point = [box[k] + (box[k + 3] if mask & (1 << k) else 0) for k in range(3)]
                local = [sum(matrix[row * 3 + k] * q for k, q in enumerate(point)) + matrix[row + 9]
                         for row in range(3)]
                radii[index] = max(radii[index], math.hypot(*local))
        influenced = set()
        for row in struct.iter_unpack("<8H", packed):
            require(max(row[:4]) < BONE_COUNT, f"{label}: invalid bind index")
            influenced.update(joint for joint, weight in zip(row[:4], row[4:]) if weight)
            total = sum(row[4:])
            weight_sums[total] = weight_sums.get(total, 0) + 1
        require(influenced <= bounded, f"{label}: a weighted bone has no AABB")
    radius = max(radii)
    require(0 < min(radii) <= radius < BONE_RADIUS_LIMIT,
            f"Officer bone radius {radius:.6f} reaches the {BONE_RADIUS_LIMIT:.3f} limit")
    require(weight_sums and min(weight_sums) >= 65532 and max(weight_sums) == 65535,
            "Officer skin quantization is outside [65532, 65535]")
    return {"joints": BONE_COUNT, "surface_count": OFFICER_SURFACES,
            "vertices": sum(weight_sums.values()), "weight_sums": weight_sums,
            "radius": radius, "farthest": binds[radii.index(radius)][0],
            "expanded_radius": EXPANDED_RADIUS,
            "scaled_radius_reserve": EXPANDED_RADIUS - radius * POSE_SCALE_LIMIT}


def roof_lods(data, begin, stop, fmt):
    def at(key, tag):
        offsets = fields(data[begin:stop], key, tag)
        require(len(offsets) == 1, f"Missing or ambiguous roof field {key}")
        return begin + offsets[0]

    require(struct.unpack_from("<Q", data, at("format", 40))[0] == fmt,
            "Unsupported roof surface layout")
    bounds = struct.unpack_from("<6f", data, at("aabb", 15))
    count = u32(data, at("vertex_count", 3))
    raw = stream(data, at("vertex_data", 31))
    require(all(map(math.isfinite, bounds)) and min(bounds[3:]) >= 0 and
            0 < count < 65536 and len(raw) >= 8 * count, "Invalid roof vertex stream")
    vertices = [tuple(bounds[k] + value / 65535 * bounds[k + 3]
                      for k, value in enumerate(item[:3]))
                for item in struct.iter_unpack("<4H", raw[:8 * count])]
    arrays = [stream(data, at("index_data", 31))]
    lods = at("lods", 30)
    items = u32(data, lods)
    require(items % 2 == 0, "Invalid roof LOD count")
    pointer = lods + 4
    for _ in range(items // 2):
        require(u32(data, pointer) == 4 and u32(data, pointer + 8) == 31, "Invalid roof LOD entry")
        packed = stream(data, pointer + 12)
        arrays.append(packed)
        pointer += 16 + (len(packed) + 3) // 4 * 4
    for packed in arrays:
        yield [tuple(vertices[i] for i in tri) for tri in struct.iter_unpack("<3H", packed)]


def certify_sheet(triangles, direction):
    sheet = [t for t in triangles if all(abs(point[1] - ROOF_Y) < ROOF_Y_TOLERANCE for point in t)]
    require(len(sheet) == 10, "Expected ten roof triangles in the certified plane")

    def margin(a, b, point):
        dx, dz = b[0] - a[0], b[2] - a[2]
        return direction * (dx * (point[2] - a[2]) - dz * (point[0] - a[0])) / math.hypot(dx, dz)

    edges = {}
    for tri in sheet:
        require(margin(*tri) > 0, "Roof triangle has the wrong winding or is degenerate")
        for a, b in zip(tri, tri[1:] + tri[:1]):
            require((a, b) not in edges, "Duplicate directed edge in the roof sheet")
            edges[a, b] = True
    outer = [(a, b) for a, b in edges if (b, a) not in edges]
    cycle = dict(outer)
    require(len(outer) == len(cycle) == 12, "Invalid oriented roof boundary")
    start = point = next(iter(cycle))
    for _ in range(len(outer)):
        require(point in cycle, "Roof boundary is open or has multiple components")
        point = cycle.pop(point)
    require(point == start, "Roof boundary does not close")
    require(all(margin(a, b, p) >= -1e-8 for a, b in outer for p, _ in outer),
            "Roof boundary is not convex")

    clearance = min(margin(a, b, p) for a, b in outer for p in ROOF_CORNERS)
    # Account for the lateral travel between the nominal projection plane
    # and the mesh for the least vertical ray admitted by the game.
    height_error = max(abs(p[1] - ROOF_Y) for tri in sheet for p in tri)
    projected_error = height_error * math.sqrt(1 - MIN_LIGHT_Y**2) / MIN_LIGHT_Y
    certified = clearance - projected_error
    require(certified >= MIN_ROOF_MARGIN,
            f"Roof margin {certified:.6f} m falls below {MIN_ROOF_MARGIN:.2f} m")
    return {"triangle_count": len(sheet), "margin_m": clearance, "certified_margin_m": certified}


def roof(model, data):
    bridges = [node for node in model["nodes"] if node.get("name") == "BridgeStructure"]
    require(len(bridges) == 1, "Expected one BridgeStructure node")
    primitives = model["meshes"][bridges[0]["mesh"]]["primitives"]
    require(len(primitives) == BRIDGE_SURFACES, "BridgeStructure surface count changed")
    for index in (2, 7):
        material = model["materials"][primitives[index]["material"]]
        require(material.get("alphaMode", "OPAQUE") == "OPAQUE", "Roof material is not opaque")

    # The scene stores 21 shadow surfaces before the BridgeStructure name,
    # then 21 regular surfaces. Locate each descriptor by its format field.
    formats = [position - len(b"format\0") - 4 for position in fields(data, "format", 40)]
    bridge = data.index(b"BridgeStructure\0")
    require(formats[20] < bridge < formats[21], "BridgeStructure imported layout changed")
    results = []
    for index, direction, fmt, expected in ROOF_STREAMS:
        levels = list(roof_lods(data, formats[index], formats[index + 1], fmt))
        require(len(levels) == expected, f"Unexpected roof LODs in stream {index}")
        for level, triangles in enumerate(levels):
            try:
                result = certify_sheet(triangles, direction)
            except ValueError as exc:
                raise ValueError(f"Roof stream {index}, LOD {level}: {exc}") from exc
            results.append({"stream": index, "lod": level, **result})
    return {"faces": results, "min_margin_m": min(entry["margin_m"] for entry in results),
            "min_certified_margin_m": min(entry["certified_margin_m"] for entry in results)}


def main():
    report = {}
    for label, source, check in (("officer", OFFICER, officer), ("roof", FORTRESS, roof)):
        try:
            model, data, receipt = load_scene(source)
            report[label] = {**receipt, **check(model, data)}
        except (OSError, ValueError, IndexError, KeyError, struct.error, subprocess.SubprocessError) as exc:
            print(f"{label}: {exc}", file=sys.stderr)
            return 1
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
