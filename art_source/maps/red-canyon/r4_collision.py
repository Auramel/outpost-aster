"""Extract R4 base physics from the unpacked Red Canyon package in Godot metres."""
from array import array
import argparse
from collections import defaultdict
import json
from pathlib import Path
import re

from canyon_mesh_edits import append_attribute
from canyon_segments import CollisionWriter, Source


# A socket disappears in the same frame as the supporting destructible section.
# STINGER_01 sits on the fixed arch above moving doors.
SUPPORT = {
    "THRESHER_01": "Outwork02", "THRESHER_02": "Outwork05",
    "THRESHER_03": "Outwork01", "THRESHER_04": "Outwork06",
    "THRESHER_05": "Outwork03", "THRESHER_06": "Outwork04",
    "THRESHER_09": "MainWall01", "STINGER_02": "MainWall02",
    "THRESHER_07": "MainWall03", "THRESHER_08": "MainWall05",
    "STINGER_03": "MainWall06", "THRESHER_10": "MainWall07",
}


def world_point(point, chain):
    x, y, z = point
    for node in reversed(chain):
        if "matrix" in node:
            raise ValueError(f"Expected R4 TRS in {node['name']}")
        if "scale" in node:
            sx, sy, sz = node["scale"]
            x, y, z = x * sx, y * sy, z * sz
        if "rotation" in node:
            qx, qy, qz, qw = node["rotation"]
            if qx or qz:
                raise ValueError(f"Expected vertical axis in {node['name']}")
            cosine, sine = 1 - 2 * qy * qy, 2 * qy * qw
            x, z = cosine * x + sine * z, cosine * z - sine * x
        if "translation" in node:
            tx, ty, tz = node["translation"]
            x, y, z = x + tx, y + ty, z + tz
    return x, y, z


def shapes(document, index, parents=()):
    node = document["nodes"][index]
    # The existing map, moving gates and interactive triggers own these bodies.
    if node["name"].startswith(("TerrainAndHive", "ClosedGateLeaves", "Supply_Collider", "CommandRoom_")):
        return
    chain = parents + (node,)
    if "mesh" in node:
        yield chain
    for child in node.get("children", []):
        yield from shapes(document, child, chain)


def body_name(chain):
    group = chain[1]["name"]
    if group in ("SolidGuardrails", "OperatorOnlyGuardrails"):
        return group
    shape = chain[-1]["name"]
    key = re.sub(r"(Collision|_Collider)?_Shape\d+$", "", shape)
    if key.startswith(("MainWall", "Outwork")):
        return key.split("_")[0]
    return key


def split_sockets(points, indices, positions):
    owners = []
    for x, y, z in points:
        def distance(item):
            cx, cy, cz = item["godot_m"]
            return (cx - x) ** 2 + (cy - y) ** 2 + (cz - z) ** 2
        owners.append(min(positions, key=distance)["id"])
    if set(owners) != {item["id"] for item in positions}:
        raise ValueError("Missing R4 deck sockets")
    grouped = defaultdict(list)
    for i, j, k in zip(indices[::3], indices[1::3], indices[2::3]):
        if not owners[i] == owners[j] == owners[k]:
            raise ValueError("Triangle spans two R4 sockets")
        grouped[SUPPORT.get(owners[i], "DeckSockets")].extend((i, j, k))
    return grouped


def screen_facing(name, points, indices):
    """Cover the handrail lip up to the screen, using the screen's sloped faces.

    In R4 the climbable lip projects 10 cm into the stairwell. Consecutive
    diagonal jumps can land on it and clear the screen. Only the player needs
    the inside face, so other collision layers keep the supplied geometry.
    """
    inside = {
        "ClinicRoofScreen": [(2, -4.001, -3.895), (0, -13.378, -13.275), (0, -4.151, -4.253)],
        "CommandRoofScreen": [(2, -5.692, -5.585), (0, 6.779, 6.885)],
    }
    for axis, plane, rail in inside.get(name, []):
        face = []
        for triple in zip(indices[::3], indices[1::3], indices[2::3]):
            if all(abs(points[i][axis] - plane) < .001 for i in triple):
                for i in triple:
                    point = list(points[i])
                    point[axis] = rail
                    face.extend(point)
        if not face:
            raise ValueError(f"Missing {name} screen surface at {plane}")
        yield array("f", face)


def export(package, destination):
    positions = json.loads((package / "Positions.json").read_text())
    source = Source(package / "Red-Canyon-Collision.glb")
    doc = source.document
    bodies = defaultdict(list)
    count = 0
    for root in doc["scenes"][doc.get("scene", 0)]["nodes"]:
        for chain in shapes(doc, root):
            count += 1
            shape = chain[-1]
            name = body_name(chain)
            for primitive in doc["meshes"][shape["mesh"]]["primitives"]:
                schema, values = source.attribute(primitive["attributes"]["POSITION"])
                points = [world_point(point, chain) for point in zip(values[::3], values[1::3], values[2::3])]
                vertices = array("f", (axis for point in points for axis in point))
                vertex_id = append_attribute(source, vertices, schema, "POSITION")
                _, indices = source.attribute(primitive["indices"])
                for number, face in enumerate(screen_facing(name, points, indices)):
                    part = f"{name}_Lip{number}"
                    face_id = append_attribute(source, face, schema, "POSITION")
                    order = array("I", range(len(face) // 3))
                    order_id = append_attribute(source, order, {"componentType": 5125, "type": "SCALAR"})
                    source.add_primitives(part, [{"attributes": {"POSITION": face_id}, "indices": order_id}])
                    bodies["OperatorOnlyGuardrails"].append(part)
                groups = split_sockets(points, indices, positions) if name == "DeckSockets" else {name: indices}
                for key, elements in groups.items():
                    index_id = append_attribute(source, array("I", elements), {"componentType": 5125, "type": "SCALAR"})
                    part = f"R4_{key}_{len(bodies[key])}"
                    source.add_primitives(part, [{"attributes": {"POSITION": vertex_id}, "indices": index_id}])
                    bodies[key].append(part)
    writer = CollisionWriter(source)
    for name in sorted(bodies):
        writer.shape(name, bodies[name])
    writer.write(destination)
    print(f"R4 base: {count} source shapes, {len(bodies)} bodies")
    print(", ".join(sorted(bodies)))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    export(args.package, args.destination)
