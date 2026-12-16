"""Export the saved Red Canyon practical lights from the open Blender scene.

Usage: blender --background Canyon.blend --disable-autoexec \
    --python-exit-code 1 --python extract_practicals.py -- night_practicals.tres
"""

import argparse
import json
from pathlib import Path
import sys

import bpy
from mathutils import Matrix


COLLECTION = "16 | Nightfall"
BLENDER_TO_GLTF = Matrix(((1, 0, 0), (0, 0, 1), (0, -1, 0)))


def literal(kind, values):
    return f"{kind}({', '.join(format(value, '.9g') for value in values)})"


def write_emitters(destination):
    records = []
    for lamp in bpy.data.collections[COLLECTION].objects:
        data = lamp.data
        assert data.type == "AREA" and data.shape == "DISK", lamp.name
        location = BLENDER_TO_GLTF @ lamp.matrix_world.translation
        rotation = (BLENDER_TO_GLTF @ lamp.matrix_world.to_quaternion().to_matrix()).to_quaternion()
        records.append(
            '{"name": %s, "position": %s, "rotation": %s, "color": %s, '
            '"watts": %.9g, "diameter": %.9g, "spread": %.9g}' % (
                json.dumps(lamp.name, ensure_ascii=False), literal("Vector3", location),
                literal("Quaternion", (rotation.x, rotation.y, rotation.z, rotation.w)),
                literal("Color", (*data.color, 1.0)), data.energy, data.size, data.spread))
    destination.write_text('[gd_resource type="Resource" format=3]\n\n[resource]\nmetadata/emitters = [\n' +
                           ',\n'.join(records) + '\n]\n', encoding="utf-8")
    print(f"Exported {len(records)} practical lights from {COLLECTION}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    options = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    write_emitters(options.destination)
