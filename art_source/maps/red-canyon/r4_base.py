"""Extract only R4 fortress geometry, lights and section-owned socket inserts."""
from array import array
from collections import defaultdict
from copy import deepcopy
import argparse
import json
from pathlib import Path
from shutil import copyfile

from canyon_segments import IDENTITY, WIDTHS, Source, SegmentWriter, Transform
from canyon_mesh_edits import append_attribute
from r4_collision import SUPPORT

# Gameplay owns the operating leaves, gun assemblies and outdoor lighting.
SKIP = {"InnerGate", "OuterGate", "Lighting", "Landscape", "Cameras",
        "Markers", "FullOccupancy_Preview", "Defenses", "DeckSockets"}


def split_sockets(source, positions):
    """Keep the supplied triangles, vertex normals and colors on each owner."""
    primitive, = source.primitives("DeckSockets")
    attributes = {key: source.attribute(index) for key, index in primitive["attributes"].items()}
    points = attributes["POSITION"][1]
    indices = source.attribute(primitive["indices"])[1]
    groups = defaultdict(list)
    for face in zip(*[iter(indices)] * 3):
        center = [sum(points[3 * i + axis] for i in face) / 3 for axis in range(3)]
        slot = min(positions, key=lambda row: sum((a - b)**2 for a, b in zip(row["godot_m"], center)))
        groups[slot["id"]].extend(face)
    assert len(groups) == len(positions) == 23
    for slot, faces in groups.items():
        vertices = dict.fromkeys(faces)
        lookup = {point: index for index, point in enumerate(vertices)}
        remap = array("I", (lookup[point] for point in faces))
        piece = {"material": primitive["material"], "attributes": {},
                 "indices": append_attribute(source, remap, {"componentType": 5125, "type": "SCALAR"})}
        for key, (schema, values) in attributes.items():
            width = WIDTHS[schema["type"]]
            subset = array(values.typecode)
            for i in vertices:
                subset.extend(values[i * width:(i + 1) * width])
            piece["attributes"][key] = append_attribute(source, subset, schema, key)
        name = "Socket_" + slot
        source.add_primitives(name, [piece])
        yield SUPPORT.get(slot, "DeckSockets"), (name, IDENTITY)


class BaseWriter(SegmentWriter):
    def __init__(self, source):
        super().__init__(source)
        self.images = {}
        self.textures = {}

    def copy_texture(self, index):
        if index in self.textures:
            return self.textures[index]
        original = self.source.document
        texture = deepcopy(original["textures"][index])
        image_id = texture["source"]
        if image_id not in self.images:
            image = deepcopy(original["images"][image_id])
            view = original["bufferViews"][image["bufferView"]]
            start = view.get("byteOffset", 0)
            size = view["byteLength"]
            self.binary.extend(bytes(-len(self.binary) % 4))
            image["bufferView"] = len(self.document["bufferViews"])
            self.document["bufferViews"].append({"buffer": 0, "byteOffset": len(self.binary), "byteLength": size})
            self.binary.extend(self.source.binary[start:start + size])
            images = self.document.setdefault("images", [])
            self.images[image_id] = len(images)
            images.append(image)
        texture["source"] = self.images[image_id]
        self.document["samplers"] = original["samplers"]
        textures = self.document.setdefault("textures", [])
        self.textures[index] = len(textures)
        textures.append(texture)
        return self.textures[index]

    def _material(self, index):
        if index in self.material_indices:
            return self.material_indices[index]
        output = super()._material(index)
        material = self.document["materials"][output]
        for container in [material, material.get("pbrMetallicRoughness", {})]:
            for key, value in container.items():
                if key.endswith("Texture"):
                    value["index"] = self.copy_texture(value["index"])
                    for name in value.get("extensions", {}):
                        used = self.document.setdefault("extensionsUsed", [])
                        if name not in used:
                            used.append(name)
        return output

    def add_lights(self, lamps):
        key = "KHR_lights_punctual"
        self.document.setdefault("extensionsUsed", []).append(key)
        originals = self.source.document["extensions"][key]["lights"]
        lights = []
        self.document["extensions"] = {key: {"lights": lights}}
        for node in lamps:
            lamp = deepcopy(node)
            data = lamp["extensions"][key]
            lights.append(originals[data["light"]])
            data["light"] = len(lights) - 1
            self.document["scenes"][0]["nodes"].append(len(self.document["nodes"]))
            self.document["nodes"].append(lamp)


def export(package, destination):
    source = Source(package / "Red-Canyon-Current.glb")
    positions = json.loads((package / "Positions.json").read_text())
    fixed = defaultdict(list)
    movable = defaultdict(list)
    lamps = []

    def collect(node, parent=IDENTITY, section=None):
        name = node["name"]
        if name in SKIP:
            return
        if "KHR_lights_punctual" in node.get("extensions", {}):
            lamps.append(node)
            return
        if name.startswith(("Outwork", "MainWall", "BunkerSeal")) and "mesh" not in node:
            section = name
        assert "matrix" not in node and "rotation" not in node, name
        scale = tuple(a * b for a, b in zip(parent.scale, node.get("scale", (1, 1, 1))))
        origin = parent.point(*node.get("translation", (0, 0, 0)))
        transform = Transform(scale, origin)
        if "mesh" in node:
            item = (name, IDENTITY if transform == IDENTITY else transform)
            if section:
                movable[section].append(item)
            else:
                fixed[name].append(item)
            # SegmentWriter expects source primitives in local space.
            source.nodes[name] = {"name": name, "mesh": node["mesh"]}
        for child in node.get("children", []):
            collect(source.document["nodes"][child], transform, section)

    collect(source.nodes["Red_Canyon_Current"])
    assert len(movable) == 13 and len(lamps) == 19
    copyfile(package / "Positions.json", destination / "Positions.json")
    for key, item in split_sockets(source, positions):
        (fixed if key == "DeckSockets" else movable)[key].append(item)
    for group, filename in [(fixed, "fortress_static"), (movable, "fortress_sections")]:
        writer = BaseWriter(source)
        for key, contents in group.items():
            writer.mesh(key, contents)
        if group is fixed:
            writer.add_lights(lamps)
        writer.write(destination / (filename + ".glb"))
        print(filename, len(group), "meshes,", len(writer.images), "images,", len(writer.binary), "bytes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    export(args.package, args.destination)
