"""Move the R4 wall mounts and their R5 deck markings as rigid units."""
import argparse
import json
from math import cos, sin
from pathlib import Path
import sys

from canyon_mesh_edits import components, replace_components
from canyon_segments import Source, Transform, WIDTHS
from fortress_decks import command_landing, parapets, write_assets
from command_headroom import replace
from r4_collision import SUPPORT
from gate_gallery import widen_gate

# Local wall normal (AsterCanyonFortress, radians) and advance in metres.
# The two end outworks narrow towards their corners. The Stingers need
# separate setbacks for the longer barrel and the frame over the gate.
OFFSETS = {
    "THRESHER_01": (-.13354, .30), "THRESHER_02": (.06590, .30),
    "THRESHER_03": (-.46365, .25), "THRESHER_04": (.57095, .20),
    "THRESHER_05": (-.06937, .30), "THRESHER_06": (-.13540, .30),
    "THRESHER_07": (-.24, .60), "THRESHER_08": (-.30, .60),
    "THRESHER_09": (-.63, .60), "THRESHER_10": (.65, .60),
    "STINGER_01": (0., .30), "STINGER_02": (-.055, .10), "STINGER_03": (.23, .55),
}


def move_insert(source, name, center, delta, radius, triangles):
    # Sockets share a mesh with the wall, rings share a mesh with deck trim.
    # Refuse a changed source layout rather than stretching an adjacent face.
    x, y, z = center
    count = 0
    for primitive in source.primitives(name):
        index = primitive["attributes"]["POSITION"]
        _, points = source.attribute(index)
        vertices = {i for i, (px, py, pz) in enumerate(zip(*[iter(points)] * 3))
                    if abs(py - y) < .025 and (px - x)**2 + (pz - z)**2 < radius**2}
        if not vertices:
            continue
        _, indices = source.attribute(primitive["indices"])
        for a, b, c in zip(*[iter(indices)] * 3):
            if not (a in vertices) == (b in vertices) == (c in vertices):
                raise ValueError(f"Partial face in {name}")
            count += a in vertices
        for i in vertices:
            points[3*i] += delta[0]
            points[3*i+2] += delta[1]
        replace(source, index, points)
    if count != triangles:
        raise ValueError(f"Unexpected insert in {name}: {count} triangles")


def extend_view(source, index, values):
    # Grow a packed R5 accessor in place so the new halves use the original
    # primitive and material. All following views retain their byte alignment.
    accessor = source.document["accessors"][index]
    views = source.document["bufferViews"]
    view = views[accessor["bufferView"]]
    if sys.byteorder != "little":
        values.byteswap()
    data = values.tobytes()
    offset = view["byteOffset"]
    size = view["byteLength"]
    growth = len(data) - size
    if growth <= 0 or growth % 4 or accessor.get("byteOffset", 0) or "byteStride" in view:
        raise ValueError("Expected an aligned packed R5 accessor")
    source.binary[offset:offset+size] = data
    view["byteLength"] = len(data)
    accessor["count"] = len(values) // WIDTHS[accessor["type"]]
    for other in views:
        if other["byteOffset"] > offset:
            other["byteOffset"] += growth


def firing_port(source, name, center, angle, depth):
    # Shorten each rail from both ends of a 56 cm embrasure. The original
    # upright becomes two jambs. Their clear span stays below the 66 cm
    # operator diameter. The new parapet follows these two jambs.
    cx, cy, cz = center
    dx, dz = cos(angle), -sin(angle)
    gap = .28
    selected = {}
    count = 0
    for part in components(source, name):
        x, y, z = part.center
        along = (x-cx)*dx + (z-cz)*dz
        front = (z-cz)*dx - (x-cx)*dz
        if abs(along) > .3 or abs(front-depth) > .02 or not cy < y < cy+.59:
            continue
        count += 1
        half = (part.high[0]-part.low[0]) / (2*dx)
        for primitive, faces in part.faces.items():
            selected.setdefault(primitive, []).append((faces, along, half))
    if count != 4:
        raise ValueError(f"Unexpected rail layout in {name}")
    for index, parts in selected.items():
        primitive = source.primitives(name)[index]
        attrs = {key: source.attribute(key)[1] for key in primitive["attributes"].values()}
        positions = attrs[primitive["attributes"]["POSITION"]]
        _, indices = source.attribute(primitive["indices"])
        for faces, along, half in parts:
            copies = {}
            for i in dict.fromkeys(faces):
                j = copies[i] = len(positions) // 3
                for values in attrs.values():
                    values.extend(values[3*i:3*i+3])
                if half < .1:
                    left, right = -gap-along, gap-along
                elif (positions[3*i]-cx)*dx + (positions[3*i+2]-cz)*dz > along:
                    left, right = -gap-along-half, 0.
                else:
                    left, right = 0., gap-along+half
                for k, shift in ((i, left), (j, right)):
                    positions[3*k] += dx * shift
                    positions[3*k+2] += dz * shift
            indices.extend(copies[i] for i in faces)
        for key, values in attrs.items():
            extend_view(source, key, values)
        extend_view(source, primitive["indices"], indices)


def load_assets(original, destination):
    assets = {}
    for key in ("sections", "static", "collision", "r5", "r5_collision"):
        directory = original if key == "sections" else destination
        source = Source(directory / f"fortress_{key}.glb")
        source.binary = bytearray(source.binary)
        assets[key] = source
    return assets


def fit_wall_sockets(original, destination):
    assets = load_assets(original, destination)
    positions = json.loads((original / "Positions.json").read_text())
    mounts = {item["id"]: item for item in positions}
    for key, (angle, distance) in OFFSETS.items():
        mount = mounts[key]
        center = mount["godot_m"]
        x, y, z = center
        delta = sin(angle) * distance, cos(angle) * distance
        section = SUPPORT.get(key, "DeckSockets")
        radius = .673 if mount["tier"] == 1 else 1.012
        visual = assets["static" if section == "DeckSockets" else "sections"]
        move_insert(visual, section, center, delta, radius, 956)
        move_insert(assets["collision"], section, center, delta, radius, 188)
        if section == "DeckSockets":
            move_insert(visual, "GateDetails", center, delta, 2.13, 648)
        elif section.startswith("MainWall"):
            move_insert(assets["r5"], "RearWall", center, delta, 1.33, 672)
            move_insert(assets["r5_collision"], "RearWallCollision_Shape01", center, delta, 1.33, 672)
        else:
            # Keep the original attack anchor at the foot of the sloped wall.
            mount["wall_contact_m"] = [x, 0, round(z + 8.29 * .52, 6)]
        x, z = round(x + delta[0], 6), round(z + delta[1], 6)
        mount["godot_m"] = [x, y, z]
        mount["blender_m"] = [x, -z, y]
        if key == "STINGER_02":
            for asset in (visual, assets["collision"]):
                firing_port(asset, section, mount["godot_m"], angle, 2.453)

    finish_decks(assets, positions, destination)


def finish_decks(assets, positions, destination):
    # The fixed gate sockets share the arch, independent of the moving doors.
    offset = 3.55
    mounts = {item["id"]: item for item in positions}
    if "STINGER_04" in mounts:
        raise ValueError("Start from the single centre mount")
    first = mounts["STINGER_01"]
    x, y, z = first["godot_m"]
    if x != 0:
        raise ValueError("Unexpected gate centre")
    for key, name, expected in (("static", "DeckSockets", 956), ("collision", "DeckSockets", 188),
                                ("static", "GateDetails", 648)):
        asset = assets[key]

        def selected(p):
            u, v, w = p.center
            return abs(v-y) < .025 and abs(u) < 1.5 and abs(w-z) < 1.6

        left = Transform((1,1,1), (-offset,0,0))
        right = Transform((1,1,1), (offset,0,0))
        extra = list(replace_components(asset, name, lambda p: right if selected(p) else None))
        if sum(asset.attribute(p["indices"])[0]["count"] for p in extra) != 3 * expected:
            raise ValueError(f"Unexpected centre mount in {name}")
        asset.set_primitives(name, replace_components(asset, name, lambda p: left if selected(p) else True))
        asset.add_primitives(name, extra)
    first.update(godot_m=[-offset,y,z], blender_m=[-offset,-z,y])
    fourth = dict(first, id="STINGER_04", model_node="STINGER_04", marker="STINGER_04_Available",
                  godot_m=[offset,y,z], blender_m=[offset,-z,y])
    positions.insert(positions.index(mounts["STINGER_03"])+1, fourth)
    command_landing(assets)
    parapets(assets, offset)
    widen_gate(assets)
    write_assets(assets, destination)
    (destination / "Positions.json").write_text(json.dumps(positions, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Repeat the final R5 pass from the 5b71910c runtime assets.")
    parser.add_argument("baseline", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    if args.baseline.resolve() == args.destination.resolve():
        parser.error("Use a separate output directory")
    args.destination.mkdir(parents=True, exist_ok=True)
    data = json.loads((args.baseline / "Positions.json").read_text())
    finish_decks(load_assets(args.baseline, args.baseline), data, args.destination)
