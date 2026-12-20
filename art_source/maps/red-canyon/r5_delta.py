"""Prepare Godot assets for the three approved Red Canyon R5 changes.

Pass the unpacked R5 package, a directory with the runtime R4 GLBs produced
by r4_base.py and r4_collision.py, and a separate output directory. The
wall socket inserts, markings and positions are fitted after the R5
replacement pass. Each R5 collision shape retains its manifest name.
"""

from array import array
import argparse
from copy import deepcopy
import json
from pathlib import Path

from canyon_mesh_edits import append_attribute, replace_components
from command_headroom import fit_room
from canyon_segments import CollisionWriter, IDENTITY, Source, Transform
from r4_base import BaseWriter
from r4_collision import body_name, shapes
from wall_sockets import fit_wall_sockets


def descendants(document, index, ancestors=()):
    node = document["nodes"][index]
    path = ancestors + (node,)
    yield path
    for child in node.get("children", []):
        yield from descendants(document, child, path)


def scene_paths(source):
    document = source.document
    for index in document["scenes"][document.get("scene", 0)]["nodes"]:
        yield from descendants(document, index)


def world_transform(path):
    """Compose the authored positive scales and offsets in glTF coordinates."""
    transform = IDENTITY
    for node in path:
        if "matrix" in node:
            matrix = node["matrix"]
            diagonal = {0, 5, 10, 12, 13, 14, 15}
            if matrix[15] != 1.0 or any(value for i, value in enumerate(matrix) if i not in diagonal):
                raise ValueError(f"Expected a scale and translation in {node['name']}")
            scale = (matrix[0], matrix[5], matrix[10])
            offset = matrix[12:15]
        else:
            if "rotation" in node:
                raise ValueError(f"Unexpected rotation in {node['name']}")
            scale = node.get("scale", (1, 1, 1))
            offset = node.get("translation", (0, 0, 0))
        if min(scale) <= 0.0:
            raise ValueError(f"Expected positive scale in {node['name']}")
        transform = Transform(tuple(a * b for a, b in zip(transform.scale, scale)), transform.point(*offset))
    return IDENTITY if transform == IDENTITY else transform


def mesh_reference(source, node):
    name = node["name"]
    source.nodes[name] = {"name": name, "mesh": node["mesh"]}
    return name


def write_visual_delta(source, mesh_names, light_names, target):
    writer = BaseWriter(source)
    lamps = []
    found = set()
    for path in scene_paths(source):
        node = path[-1]
        name = node["name"]
        if name in mesh_names:
            writer.mesh(name, [(mesh_reference(source, node), world_transform(path))])
            found.add(name)
        if name in light_names:
            lamp = deepcopy(node)
            lamp.pop("matrix", None)
            lamp.pop("scale", None)
            lamp["translation"] = world_transform(path).bias
            lamps.append(lamp)
            found.add(name)
    if found != mesh_names | light_names:
        raise ValueError(f"Missing R5 visual nodes: {sorted((mesh_names | light_names) - found)}")
    writer.add_lights(lamps)
    writer.write(target)


def write_collision_delta(source, names, target):
    writer = CollisionWriter(source)
    found = set()
    for path in scene_paths(source):
        node = path[-1]
        name = node["name"]
        if name not in names:
            continue
        transform = world_transform(path)
        additions = []
        for primitive in source.document["meshes"][node["mesh"]]["primitives"]:
            vertex_id = primitive["attributes"]["POSITION"]
            if transform is not IDENTITY:
                schema, vertices = source.attribute(vertex_id)
                points = zip(vertices[::3], vertices[1::3], vertices[2::3])
                vertices = array("f", (axis for point in points for axis in transform.point(*point)))
                vertex_id = append_attribute(source, vertices, schema, "POSITION")
            additions.append({"attributes": {"POSITION": vertex_id}, "indices": primitive["indices"]})
        export_name = name + "_Metres"
        source.add_primitives(export_name, additions)
        writer.shape(name, [export_name])
        found.add(name)
    if found != names:
        raise ValueError(f"Missing R5 collision shapes: {sorted(names - found)}")
    writer.write(target)


def remove_old_visuals(source, removed, target):
    writer = BaseWriter(source)
    lamps = []
    for path in scene_paths(source):
        node = path[-1]
        name = node["name"]
        if name in removed:
            continue
        if "mesh" in node:
            writer.mesh(name, [(mesh_reference(source, node), world_transform(path))])
        elif "KHR_lights_punctual" in node.get("extensions", {}):
            lamps.append(node)
    writer.add_lights(lamps)
    writer.write(target)


def remove_old_collisions(source, removed, target):
    writer = CollisionWriter(source)
    for path in scene_paths(source):
        node = path[-1]
        name = node["name"]
        if "mesh" in node and name not in removed:
            writer.shape(name, [mesh_reference(source, node)])
    writer.write(target)


def old_body_names(r5_collision, changes):
    """Resolve how the R4 runtime combined the replaced source shapes."""
    replaced = set(changes["modified"]["collider"])
    result = set()
    document = r5_collision.document
    for root in document["scenes"][document.get("scene", 0)]["nodes"]:
        for path in shapes(document, root):
            if path[-1]["name"] in replaced:
                result.add(body_name(path))
    # R4 used a separate interaction trigger for supply and excluded that
    # source collider before exporting fortress_collision.glb.
    result.add("Warehouse")
    if len(result) != len(replaced) + 1:
        raise ValueError("An R5 collision replacement shares a runtime R4 body")
    return result


def fit_arsenal(directory):
    """Join the two forward west depot bays into one recessed weapons wall."""
    mid = -9.573
    # Keep both capacity lights on the original lintel. The actual cartridges
    # slide back behind the weapon rails, together with their physical shells.
    stowed = Transform((1., 1., 1.), (-.56, 0., 0.))

    def cassette(part):
        return True if part.low[1] > 9.60 else stowed

    def frame(part):
        x, y, z = part.center
        if x < .33 and abs(z-mid) < .27 and part.high[1] > 7.21:
            # Remove the middle upright, its braces and the two inner guides.
            return None
        return True

    def carriers(part):
        if frame(part) is None:
            return None
        x, y, z = part.center
        if x < 0 and abs(abs(z-mid)-.9575) < .001 and part.high[2]-part.low[2] > 1.65:
            # Meet the base, sill and lintel at the centre of the old post.
            lo, hi = list(part.low), list(part.high)
            if z > mid:
                lo[2] = mid
            else:
                hi[2] = mid
            return Transform.from_bounds(part.low, part.high, lo, hi)
        return True

    for physics in (False, True):
        path = directory / ("fortress_r5_collision.glb" if physics else "fortress_r5.glb")
        source = Source(path)
        source.document.setdefault("materials", [])
        prefix = "R5Depot_Physics_" if physics else "R5Depot_"
        edits = {"Shell" if physics else "Room": frame, "Carriers": carriers}
        for rank in (3, 5):
            edits[f"Rank{rank}" if physics else f"C{rank}_Carousel"] = cassette
        for key, select in edits.items():
            name = prefix + key
            source.set_primitives(name, list(replace_components(source, name, select)))
        export_meshes = remove_old_collisions if physics else remove_old_visuals
        export_meshes(source, set(), path)


def export(package, original, destination):
    if destination.resolve() == original.resolve():
        raise ValueError("The output directory must differ from the R4 asset directory")
    destination.mkdir(parents=True, exist_ok=True)
    changes = json.loads((package / "Changes-from-R4.json").read_text(encoding="utf-8"))
    visual = Source(package / "Red-Canyon-Current.glb")
    collision = Source(package / "Red-Canyon-Collision.glb")
    meshes = set(changes["modified"]["mesh"] + changes["added"]["mesh"])
    lights = set(changes["added"]["light"])
    shapes = set(changes["modified"]["collider"] + changes["added"]["collider"])
    old_meshes = set(changes["modified"]["mesh"] + changes["removed"]["mesh"])
    remove_old_visuals(Source(original / "fortress_static.glb"), old_meshes, destination / "fortress_static.glb")
    remove_old_collisions(Source(original / "fortress_collision.glb"), old_body_names(collision, changes),
                         destination / "fortress_collision.glb")
    write_visual_delta(visual, meshes, lights, destination / "fortress_r5.glb")
    write_collision_delta(collision, shapes, destination / "fortress_r5_collision.glb")
    fit_room(destination)
    fit_arsenal(destination)
    fit_wall_sockets(original, destination)
    print(f"R5: {len(meshes)} meshes, {len(lights)} lights and {len(shapes)} collision shapes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("original", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    export(args.package, args.original, args.destination)
