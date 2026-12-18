"""Fit the command room and drone-deck opening to the R5 runtime GLBs."""

from math import sqrt
from pathlib import Path
import sys

from canyon_segments import SegmentWriter, Source

# Godot world metres. Keep the outside roof, both T-5 sockets and the parked fleet fixed.
CEILING = 18.1428
ROOF = 18.9592
RISE = .60
DOOR_CENTER = 4.381
HALF_WIDTH = (18.0138 - 15.7362) / 2
LINTEL = 16.1928 + (18.137 - 16.198)  # Match clear height above each local floor.


def court_edge(x, y, z):
    # Move the shared seam of both slabs and their foundations together.
    # The raked base reaches x=10.86 at the corner of the 7.02 m landing.
    if abs(x - 8.84) < .01:
        x += 2.08
    return x, y, z


def bridge(x, y, z):
    # The east portal has separate jambs, a header and an inset light strip.
    if 25.06 < x < 25.80 and 2.92 < z < 5.84:
        if abs(z - 3.1694) < .001:
            z = DOOR_CENTER - HALF_WIDTH
        elif abs(z - 5.5926) < .001:
            z = DOOR_CENTER + HALF_WIDTH
        if 17.65 < y < 17.71:
            if abs(y - 17.6904) < .001:
                return x, LINTEL + .003, z
            return x, y + LINTEL - 17.6537, z
        if abs(y - 18.0752) < .001:
            return x, CEILING + RISE + .02, z
    # Lengthen uprights and glazing above the floor-mounted equipment. The
    # upper seals and light rails move together with the soffit.
    if 17.90 < y < ROOF:
        y += RISE * min(1., (ROOF - y) / (ROOF - CEILING))
    return x, y, z


def rear(x, y, z):
    # Close the joint above the main entrance, leaving the lift passage intact.
    if 14.47 < x < 18.81 and -7.82 < z < -.94 and abs(y - 18.369) < .001:
        y = CEILING + RISE + .02
    return x, y, z


def replace(source, index, values):
    accessor = source.document["accessors"][index]
    view = source.document["bufferViews"][accessor["bufferView"]]
    if view.get("byteStride", 12) != 12 or accessor["type"] != "VEC3" or values.typecode != "f":
        raise ValueError("Expected packed R5 float vectors")
    start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    if "min" in accessor:
        accessor["min"] = [min(values[i::3]) for i in range(3)]
        accessor["max"] = [max(values[i::3]) for i in range(3)]
    if sys.byteorder != "little":
        values.byteswap()
    source.binary[start:start + len(values) * 4] = values.tobytes()


def remap(source, name, transform):
    # Work in the existing buffer so the material boundaries, UVs and index
    # buffers stay identical. Collision meshes use the same point mapping.
    for prim in source.primitives(name):
        attrs = prim["attributes"]
        _, old = source.attribute(attrs["POSITION"])
        new = old[:]
        for i in range(0, len(old), 3):
            new[i], new[i + 1], new[i + 2] = transform(*old[i:i + 3])
        if new == old:
            continue
        replace(source, attrs["POSITION"], new)
        if "NORMAL" not in attrs:
            continue
        # Inverse transpose on slanted faces of the resized slab and frames.
        # Each split normal belongs to a local planar patch of the export.
        _, normals = source.attribute(attrs["NORMAL"])
        _, indices = source.attribute(prim["indices"])
        spans = {}
        for a, b, c in zip(*[iter(indices)] * 3):
            for i, j in ((a, b), (b, c), (c, a)):
                dy = old[3*j+1] - old[3*i+1]
                if abs(dy) < .001:
                    continue
                for vertex in (i, j):
                    if vertex not in spans or abs(dy) > spans[vertex][0]:
                        spans[vertex] = abs(dy), (new[3*j+1] - new[3*i+1]) / dy
        for vertex, (_, scale) in spans.items():
            if abs(scale - 1) < .0001:
                continue
            i = vertex * 3
            x, y, z = normals[i:i + 3]
            y /= scale
            length = sqrt(x*x + y*y + z*z)
            normals[i], normals[i + 1], normals[i + 2] = x/length, y/length, z/length
        replace(source, attrs["NORMAL"], normals)


def fit_room(directory: Path):
    for filename in ("fortress_static.glb", "fortress_collision.glb", "fortress_r5.glb", "fortress_r5_collision.glb"):
        path = directory / filename
        source = Source(path)
        source.binary = bytearray(source.binary)
        if filename in ("fortress_static.glb", "fortress_collision.glb"):
            remap(source, "CentralCourt", court_edge)
        if filename == "fortress_static.glb":
            if "OpsRoom_DeckTrim" in source.nodes:
                raise ValueError("Start from an unmodified R5 export")
            remap(source, "OpsRoom_ServiceCeiling", lambda x, y, z: (x, y + RISE, z))
            for i in range(5):
                source.nodes[f"OpsRoom_Bay{i:02}"]["translation"][1] += RISE
            # Reuse the main entry surround, facing into the room from the east.
            doc = source.document
            doc["scenes"][doc["scene"]]["nodes"].append(len(doc["nodes"]))
            doc["nodes"].append({"name": "OpsRoom_DeckTrim", "mesh": source.nodes["OpsRoom_AccessTrim"]["mesh"],
                                 "rotation": [0, -sqrt(.5), 0, sqrt(.5)],
                                 "translation": [25.1157 - .8585, .0104, DOOR_CENTER - 16.875]})
        elif filename == "fortress_r5.glb":
            for name in ("BridgeStructure", "R5BridgeWindowSeals", "R5BridgeGlazing"):
                remap(source, name, bridge)
            remap(source, "RearWall", rear)
        elif filename == "fortress_r5_collision.glb":
            for name in ("BridgeStructure", "BridgeWindow", "R5BridgeGlazing"):
                remap(source, name + "Collision_Shape01", bridge)
            remap(source, "RearWallCollision_Shape01", rear)
        writer = SegmentWriter(source)
        writer.document = source.document
        writer.binary = source.binary
        writer.write(path)
