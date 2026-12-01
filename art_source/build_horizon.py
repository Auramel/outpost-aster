"""Bake the three USGS 3DEP height tiles into Aster's distant skyline."""

import argparse
import json
from math import cos, isfinite, pi, sin, sqrt
from pathlib import Path
from struct import pack, unpack_from


OUTPUT = Path(__file__).resolve().parents[1] / "assets/art/models/canyon_horizon.glb"
# Tile, azimuth range, distance range, height scale, base elevation
LAYERS = (
    ("chisos", (-103.0, -4.0), (219.0, 500.0), 91.0, -13.0),
    ("organ", (4.0, 105.0), (234.0, 531.0), 98.0, -15.0),
    ("henry", (-111.0, 110.0), (398.0, 624.0), 140.0, -24.0),
)


def read_heights(path):
    data = path.read_bytes()
    if data[:4] != b"II*\0":
        raise ValueError(f"{path}: expected little-endian USGS GeoTIFF")
    offset, = unpack_from("<I", data, 4)
    count, = unpack_from("<H", data, offset)
    entries = {}
    for entry in range(count):
        tag, kind, length, value = unpack_from("<HHII", data, offset + 2 + entry * 12)
        if kind == 3 and length == 1:
            value &= 0xffff
        entries[tag] = (length, value)

    def field(tag):
        return entries[tag][1]

    if (field(259), field(258), field(277), field(339)) != (1, 32, 1, 3):
        raise ValueError(f"{path}: expected uncompressed single-band F32 samples")
    width, height = field(256), field(257)
    tile_width, tile_height = field(322), field(323)
    columns = (width + tile_width - 1) // tile_width
    tile_count, offsets = entries[324]
    tiles = unpack_from(f"<{tile_count}I", data, offsets) if tile_count > 1 else (offsets,)
    rows = []
    for z in range(0, height, 2):
        row = []
        for x in range(0, width, 2):
            tile = z // tile_height * columns + x // tile_width
            sample = (z % tile_height) * tile_width + x % tile_width
            value, = unpack_from("<f", data, tiles[tile] + sample * 4)
            if not isfinite(value) or abs(value) > 9000.0:
                raise ValueError(f"{path}: invalid elevation at {x}, {z}")
            row.append(value)
        rows.append(row)
    return rows


def smoothstep(start, end, value):
    t = min(1.0, max(0.0, (value - start) / (end - start)))
    return t * t * (3.0 - 2.0 * t)


def terrain(rows, azimuth, radius, height, base):
    cols = len(rows[0])
    count = len(rows)
    ranked = sorted(value for row in rows for value in row)
    low = ranked[len(ranked) // 8]
    relief = ranked[int(len(ranked) * 0.994)] - low
    points = []
    for row_index, row in enumerate(rows):
        v = row_index / (count - 1)
        distance = radius[0] + (radius[1] - radius[0]) * v
        toe = smoothstep(0.0, 0.21, v)
        for column, value in enumerate(row):
            u = column / (cols - 1)
            angle = (azimuth[0] + (azimuth[1] - azimuth[0]) * u) * pi / 180.0
            edge = smoothstep(0.0, 0.19, min(u, 1.0 - u)) * (1.0 - smoothstep(0.78, 1.0, v))
            crest = max(0.0, (value - low) / relief)
            points.append((sin(angle) * distance, base + crest * height * edge * toe, cos(angle) * distance))
    normals = []
    triangles = []
    for z in range(count):
        for x in range(cols):
            index = z * cols + x
            left = points[z * cols + max(0, x - 1)]
            right = points[z * cols + min(cols - 1, x + 1)]
            near = points[max(0, z - 1) * cols + x]
            far = points[min(count - 1, z + 1) * cols + x]
            a = tuple(upper - lower for upper, lower in zip(far, near))
            b = tuple(upper - lower for upper, lower in zip(right, left))
            normal = (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
            magnitude = sqrt(sum(axis * axis for axis in normal))
            normals.append(tuple(axis / magnitude for axis in normal))
            if x < cols - 1 and z < count - 1:
                triangles.extend((index, index + cols, index + cols + 1, index, index + cols + 1, index + 1))
    return points, normals, triangles


def write_glb(vertices, normals, indices):
    positions = b"".join(pack("<3f", *point) for point in vertices)
    lighting = b"".join(pack("<3f", *normal) for normal in normals)
    triangles = pack(f"<{len(indices)}H", *indices)
    binary = positions + lighting + triangles
    binary += b"\0" * (-len(binary) % 4)
    views = []
    offset = 0
    for data, target in ((positions, 34962), (lighting, 34962), (triangles, 34963)):
        views.append({"buffer": 0, "byteOffset": offset, "byteLength": len(data), "target": target})
        offset += len(data)
    document = {
        "asset": {"version": "2.0", "generator": "Outpost Aster · USGS 3DEP"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"name": "CanyonHorizon", "mesh": 0}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1}, "indices": 2, "material": 0}]}],
        "materials": [{"name": "HorizonStone"}],
        "buffers": [{"byteLength": len(binary)}],
        "bufferViews": views,
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(vertices), "type": "VEC3",
             "min": [min(axis) for axis in zip(*vertices)], "max": [max(axis) for axis in zip(*vertices)]},
            {"bufferView": 1, "componentType": 5126, "count": len(normals), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5123, "count": len(indices), "type": "SCALAR"},
        ],
    }
    header = json.dumps(document, separators=(",", ":")).encode()
    header += b" " * (-len(header) % 4)
    with OUTPUT.open("wb") as file:
        file.write(pack("<4sII", b"glTF", 2, 28 + len(header) + len(binary)))
        file.write(pack("<I4s", len(header), b"JSON") + header)
        file.write(pack("<I4s", len(binary), b"BIN\0") + binary)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tiles", type=Path, help="directory with the three 3DEP TIFFs")
    args = parser.parse_args()
    vertices, normals, indices = [], [], []
    for name, azimuth, radius, height, base in LAYERS:
        points, directions, triangles = terrain(read_heights(args.tiles / f"{name}.tif"), azimuth, radius, height, base)
        indices.extend(index + len(vertices) for index in triangles)
        vertices.extend(points)
        normals.extend(directions)
    write_glb(vertices, normals, indices)
    print(f"{OUTPUT.name}: {len(indices) // 3:,} triangles")


if __name__ == "__main__":
    main()
