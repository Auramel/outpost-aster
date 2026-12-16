#!/usr/bin/env python3
"""Extract runtime mesh blocks from the approved Red Canyon GLB.

The render chunks retain the delivered GLB vertex data, indices and PBR
materials in their original coordinate space. Godot places the entire map
through one scale and origin. A position-only mesh stores physical surfaces.
"""
from __future__ import annotations

from array import array
import argparse
from copy import deepcopy
from dataclasses import dataclass
import json
from math import sqrt
from pathlib import Path
import struct
import sys

GLB_HEADER = struct.Struct("<4sII")
CHUNK_HEADER = struct.Struct("<I4s")
TYPES = {5121: "B", 5123: "H", 5125: "I", 5126: "f"}
WIDTHS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


class Source:
    def __init__(self, path: Path):
        with path.open("rb") as stream:
            magic, version, _ = GLB_HEADER.unpack(stream.read(GLB_HEADER.size))
            if magic != b"glTF" or version != 2:
                raise ValueError(f"{path} is not glTF 2")
            length, kind = CHUNK_HEADER.unpack(stream.read(CHUNK_HEADER.size))
            if kind != b"JSON":
                raise ValueError("Missing GLB manifest")
            self.document = json.loads(stream.read(length))
            length, kind = CHUNK_HEADER.unpack(stream.read(CHUNK_HEADER.size))
            if kind != b"BIN\0":
                raise ValueError("Missing GLB binary buffer")
            self.binary = stream.read(length)
        self.nodes = {node["name"]: node for node in self.document["nodes"]}
        self.virtual_attributes = {}

    def primitives(self, name):
        node = self.nodes[name]
        if set(node) & {"translation", "rotation", "scale", "matrix", "children"}:
            raise ValueError(f"Node {name} has a transform or children")
        return self.document["meshes"][node["mesh"]]["primitives"]

    def add_primitives(self, name, additions):
        if name in self.nodes:
            self.primitives(name).extend(additions)
            return
        self.nodes[name] = {"name": name, "mesh": len(self.document["meshes"])}
        self.document["meshes"].append({"name": name, "primitives": list(additions)})

    def set_primitives(self, name, replacement):
        self.primitives(name)[:] = list(replacement)

    def attribute(self, index):
        accessor = self.document["accessors"][index]
        if index in self.virtual_attributes:
            return accessor, self.virtual_attributes[index]
        view = self.document["bufferViews"][accessor["bufferView"]]
        start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        values = array(TYPES[accessor["componentType"]])
        width = WIDTHS[accessor["type"]]
        row_size = values.itemsize * width
        stride = view.get("byteStride", row_size)
        if stride == row_size:
            values.frombytes(self.binary[start:start + accessor["count"] * row_size])
        else:
            for offset in range(start, start + accessor["count"] * stride, stride):
                values.frombytes(self.binary[offset:offset + row_size])
        if sys.byteorder != "little":
            values.byteswap()
        return accessor, values

    def bounds(self, names):
        xs = [self.document["accessors"][prim["attributes"]["POSITION"]]
              for name in names for prim in self.primitives(name)]
        return (tuple(min(value["min"][i] for value in xs) for i in range(3)),
                tuple(max(value["max"][i] for value in xs) for i in range(3)))


@dataclass
class Transform:
    scale: tuple[float, float, float]
    bias: tuple[float, float, float]
    # Deflect Z per unit authored X and Y. This straightens mitered bays and
    # aligns the collision-bearing face without changing the sloped sections.
    shear: tuple[float, float] = (0.0, 0.0)

    @classmethod
    def from_bounds(cls, low, high, target_low, target_high):
        scale = tuple((target_high[i] - target_low[i]) / (high[i] - low[i]) for i in range(3))
        return cls(scale, tuple(target_low[i] - low[i] * scale[i] for i in range(3)))

    def point(self, x, y, z):
        sx, sy, sz = self.scale
        return (sx * x + self.bias[0], sy * y + self.bias[1],
                sz * z + self.shear[0] * x + self.shear[1] * y + self.bias[2])

    def normal(self, x, y, z):
        sx, sy, sz = self.scale
        nz = z / sz
        nx, ny = (x - self.shear[0] * nz) / sx, (y - self.shear[1] * nz) / sy
        length = sqrt(nx * nx + ny * ny + nz * nz)
        return nx / length, ny / length, nz / length


IDENTITY = Transform((1.0, 1.0, 1.0), (0.0, 0.0, 0.0))


class SegmentWriter:
    def __init__(self, source):
        self.source = source
        self.binary = bytearray()
        self.document = {
            "asset": {"version": "2.0", "generator": "Outpost Aster · Red Canyon segment export"},
            "scene": 0, "scenes": [{"nodes": []}], "nodes": [],
            "meshes": [], "materials": [], "accessors": [], "bufferViews": [],
            "buffers": [{"byteLength": 0}],
        }
        self.material_indices = {}

    def write(self, path):
        self.document["buffers"][0]["byteLength"] = len(self.binary)
        content = json.dumps(self.document, ensure_ascii=False, separators=(",", ":")).encode()
        content += b" " * (-len(content) % 4)
        self.binary.extend(b"\0" * (-len(self.binary) % 4))
        with path.open("wb") as stream:
            stream.write(GLB_HEADER.pack(b"glTF", 2, 28 + len(content) + len(self.binary)))
            stream.write(CHUNK_HEADER.pack(len(content), b"JSON"))
            stream.write(content)
            stream.write(CHUNK_HEADER.pack(len(self.binary), b"BIN\0"))
            stream.write(self.binary)

    def mesh(self, name, objects):
        merged = {}
        for node, transform in objects:
            for primitive in self.source.primitives(node):
                components = {}
                for semantic, index in primitive["attributes"].items():
                    accessor, values = self.source.attribute(index)
                    if semantic in {"POSITION", "NORMAL"} and transform is not IDENTITY:
                        convert = transform.point if semantic == "POSITION" else transform.normal
                        values = array("f", (n for row in zip(values[::3], values[1::3], values[2::3])
                                             for n in convert(*row)))
                    components[semantic] = (accessor, values)
                _, indices = self.source.attribute(primitive["indices"])
                material = primitive["material"]
                signature = tuple((key, attr["componentType"], attr["type"], attr.get("normalized", False))
                                  for key, (attr, _) in sorted(components.items()))
                key = (material, signature)
                if key not in merged:
                    merged[key] = ({attr: (schema, array(data.typecode)) for attr, (schema, data)
                                    in components.items()}, array("I"))
                attributes, combined_indices = merged[key]
                vertex_count = len(attributes["POSITION"][1]) // 3
                for attr, (_, data) in components.items():
                    attributes[attr][1].extend(data)
                combined_indices.extend(vertex_count + index for index in indices)
        mesh = {"name": name, "primitives": []}
        for (material, _), (attributes, indices) in merged.items():
            output_indices = array("H", indices) if len(attributes["POSITION"][1]) // 3 <= 65536 else indices
            mesh["primitives"].append({
                "attributes": {semantic: self._write_accessor(values, schema, semantic)
                               for semantic, (schema, values) in attributes.items()},
                "indices": self._write_accessor(output_indices, {
                    "componentType": 5123 if output_indices.typecode == "H" else 5125, "type": "SCALAR",
                }, "", target=34963),
                "material": self._material(material),
            })
        index = len(self.document["meshes"])
        self.document["meshes"].append(mesh)
        self.document["nodes"].append({"name": name, "mesh": index})
        self.document["scenes"][0]["nodes"].append(index)

    def _material(self, index):
        if index not in self.material_indices:
            material = deepcopy(self.source.document["materials"][index])
            for extension in material.get("extensions", {}):
                used = self.document.setdefault("extensionsUsed", [])
                if extension not in used:
                    used.append(extension)
            self.material_indices[index] = len(self.document["materials"])
            self.document["materials"].append(material)
        return self.material_indices[index]

    def _write_accessor(self, values, schema, semantic, target=34962):
        accessor = {key: schema[key] for key in ("componentType", "type", "normalized") if key in schema}
        accessor["count"] = len(values) // WIDTHS[schema["type"]]
        self.binary.extend(b"\0" * (-len(self.binary) % 4))
        if sys.byteorder != "little":
            values.byteswap()
        encoded = values.tobytes()
        if sys.byteorder != "little":
            values.byteswap()
        views = self.document["bufferViews"]
        accessor["bufferView"] = len(views)
        views.append({"buffer": 0, "byteOffset": len(self.binary), "byteLength": len(encoded), "target": target})
        self.binary.extend(encoded)
        if semantic == "POSITION":
            accessor["min"] = [min(values[i::3]) for i in range(3)]
            accessor["max"] = [max(values[i::3]) for i in range(3)]
        accessors = self.document["accessors"]
        accessors.append(accessor)
        return len(accessors) - 1


def matching(source, *prefixes):
    return [name for name in source.nodes if name.startswith(prefixes)]


def fortress_groups(source):
    groups = {
        "GateApproach": ["Bored transit • quay", "Breakwater • forecourt", "Lock • ribbed gallery",
                         "MainLine_04", "Porte • sloping cowl and inspection slit", "Wedge • inclined abutments"],
        "GateDetails": ["Portal • deck inlays", "Ramp • lights and pads"],
        "CentralCourt": ["Quay • central court"],
        "CourtMarkings": ["Apron • deck joints"],
        "BridgeStructure": ["Citadel • pier and bearings", "Prow • service gills", "Bridge • cast roof panels",
                            "Operations • overhead and floor"],
        "BridgeConsoles": ["Bridge_ConsoleDesk", *matching(source, "StationUI_", "Status_", "Terminal_")],
        "RearWall": matching(source, "Batter •", "Thrust block •", "Elevated spine", "Shell • maintenance",
                             "Observation • strike lighting", "Ventilation crown •", "Radio links"),
        "WestGallery": matching(source, "West • crossing", "Gallery 23.7", "Fire stair", "Cliff ties"),
        "TowersWest": matching(source, "Crown 00", "Crown 01", "Crown 02", "Crown • catwalk"),
        "TowersEast": matching(source, "Crown 03", "Crown 04", "Crown 05"),
        "CommandLiftShell": ["CommandLift"],
        "Warehouse": ["Warehouse"],
        "Medical": ["Clinic • roof"],
        "CargoPad": ["UnloadPad"],
        "FlightDeck": matching(source, "RearFlightDeck", "Skylance • flight deck", "Station_KSM", "Station_Loader"),
        "FlightPads": matching(source, "Pad_"),
        "FreightStructures": matching(source, "Freight", "Garage_", "Hangar_", "Reservoir_", "Header ",
                                      "Extraction • converters", "Maintenance • sealed passage", "Line poles •"),
    }
    groups["RearWall"] += matching(source, "B   ", "E   ", "H   ", "L   ", "M E D", "SKL   ")
    groups["DefensePlinths"] = [name for name in matching(source, "T2.", "T3.", "T4.", "T5.")
                                if name.endswith(" | plinth")]
    for side in ("West", "East"):
        groups[side + "March"] = matching(source, side + " descent |")
    return groups


OUTWORK_ORDINAL = (3, 1, 5, 6, 2, 4)
MAIN_BAYS = (
    (1, "West • bowed wall", (0, 1), -69, -53),
    (2, "West • bowed wall", (2, 3, 4), -53, -30),
    (3, "West • bowed wall", (5, 6), -30, -17),
    (5, "East • crescent", (0, 1), 1, 21),
    (6, "East • crescent", (2, 3, 4), 21, 49),
    (7, "East • crescent", (5, 6), 49, 70),
)


def section_groups(source):
    sections = {"BunkerSeal": ["BunkerSeal"]}
    for bay, ordinal in enumerate(OUTWORK_ORDINAL, 1):
        suffix = f"{bay:02d}"
        sections["Outwork" + suffix] = ["Outwork_" + suffix, "Skirt_" + suffix, "Skirt_walk_" + suffix,
                                        "Parapet_" + suffix, f"T1.{ordinal:02d} | plinth"]
    for slot, lead, numbers, _, _ in MAIN_BAYS:
        key = f"MainWall{slot:02d}"
        sections[key] = [f"MainLine_{slot:02d}"]
        for number in numbers:
            sections[key] += matching(source, *(f"{lead} | {part} {number:02d}"
                                                for part in ("cast", "coping", "spines")))
    return sections


class CollisionWriter(SegmentWriter):
    def shape(self, name, objects, *, glass=False):
        vertices = array("f")
        indices = array("I")
        lookup = {}
        for node in objects:
            for primitive in self.source.primitives(node):
                is_window = (node == "Prow • service gills" and
                             self.source.document["materials"][primitive["material"]]["name"] in {"glass", "blueglass"})
                if is_window != glass:
                    continue
                _, positions = self.source.attribute(primitive["attributes"]["POSITION"])
                points = list(zip(positions[::3], positions[1::3], positions[2::3]))
                _, element = self.source.attribute(primitive["indices"])
                for index in element:
                    vertex = points[index]
                    if vertex not in lookup:
                        lookup[vertex] = len(lookup)
                        vertices.extend(vertex)
                    indices.append(lookup[vertex])
        if not indices:
            raise ValueError(f"Collision group {name} has no triangles")
        mesh = {"name": name, "primitives": [{
            "attributes": {"POSITION": self._write_accessor(vertices, {
                "componentType": 5126, "type": "VEC3",
            }, "POSITION")},
            "indices": self._write_accessor(indices, {"componentType": 5125, "type": "SCALAR"}, "", 34963),
        }]}
        index = len(self.document["meshes"])
        self.document["meshes"].append(mesh)
        self.document["nodes"].append({"name": name, "mesh": index})
        self.document["scenes"][0]["nodes"].append(index)


def export_fortress(source, destination):
    from canyon_access import configure_access_collisions, prepare_access
    from canyon_architecture import prepare_architecture

    static = fortress_groups(source)
    prepare_architecture(source, static, Transform)
    prepare_access(source, static)
    sections = section_groups(source)
    keep_bodies = ["West • bowed wall | body", "East • crescent | body"]
    static["TerraceDecks"] = keep_bodies
    accounted = set()
    for filename, groups in [("fortress_static.glb", static), ("fortress_sections.glb", sections)]:
        writer = SegmentWriter(source)
        for label, names in groups.items():
            duplicates = accounted.intersection(names)
            if duplicates:
                raise ValueError(f"Authored nodes in two render chunks: {duplicates}")
            accounted.update(names)
            writer.mesh(label, [(name, IDENTITY) for name in names])
        writer.write(destination / filename)
    available = {name for name, node in source.nodes.items() if "mesh" in node}
    delegated = set(matching(source, "Cave_", "Nest_", "Distant •", "Rock •", "Sand •", "Hive", "Flood_",
                            "EntryInner_", "EntryOuter_", "Swarm_", "MaxOnly_", "Loader_", "KSM_"))
    delegated.update(name for name in available if name.endswith(" | silhouette"))
    delegated.add("FieldHospital")
    if omitted := available - accounted - delegated:
        raise ValueError(f"Unassigned authored nodes: {sorted(omitted)}")
    print(f"Packed {len(accounted)} fortress meshes in the source coordinate frame")

    physical = CollisionWriter(source)
    collisions = {
        "GateApproach": static["GateApproach"],
        "CentralCourt": static["CentralCourt"],
        "BridgeStructure": static["BridgeStructure"],
        "BridgeConsoles": ["Bridge_ConsoleDesk"],
        "RearWall": [name for name in static["RearWall"] if not name.endswith(" | facade")
                     and not name.startswith(("Radio links", "Observation •"))],
        "WestGallery": static["WestGallery"],
        "TowersWest": static["TowersWest"],
        "TowersEast": static["TowersEast"],
        "Warehouse": static["Warehouse"],
        "Medical": static["Medical"],
        "CargoPad": static["CargoPad"],
        "FlightDeck": static["FlightDeck"],
        "FreightStructures": [name for name in static["FreightStructures"] if not name.startswith("Line poles")],
        "DefensePlinths": static["DefensePlinths"],
        "TerraceDecks": keep_bodies,
    }
    for side in ("West", "East"):
        collisions[side + "March"] = [side + " descent | stringers"]
    for label, names in sections.items():
        if label.startswith("Outwork"):
            collisions[label] = [name for name in names if not name.startswith(("Skirt_",))]
        else:
            collisions[label] = [name for name in names if " | spines " not in name]
    configure_access_collisions(collisions)
    for label, names in collisions.items():
        physical.shape(label, names)
    physical.shape("BridgeWindow", ["Prow • service gills"], glass=True)
    physical.write(destination / "fortress_collision.glb")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=True)
    export_fortress(Source(args.source), args.destination)


if __name__ == "__main__":
    main()
