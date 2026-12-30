"""Prepare the broad sand approach from the original Red Canyon export."""

from array import array
from collections import defaultdict
from copy import deepcopy
import json
from math import floor, hypot, sin, sqrt
from pathlib import Path
import struct
import sys

SCALE = .52
ORIGIN = (4.16, 0.0, 4.096)
NEAR = "Sand • Wadi and iron sands"
FAR = "Sand • Salt pan and distant ridge"
COMPONENTS = {5121: "B", 5123: "H", 5125: "I", 5126: "f"}
ATTRIBUTES = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def to_world(position):
    return tuple(value * SCALE + offset for value, offset in zip(position, ORIGIN))


class Canyon:
    def __init__(self, path):
        with path.open("rb") as stream:
            magic, version, _ = struct.unpack("<4sII", stream.read(12))
            length, tag = struct.unpack("<I4s", stream.read(8))
            assert (magic, version, tag) == (b"glTF", 2, b"JSON")
            self.doc = json.loads(stream.read(length))
            length, tag = struct.unpack("<I4s", stream.read(8))
            assert tag == b"BIN\0"
            self.binary = stream.read(length)
        self.edits = {}
        self.mesh_nodes = [node for node in self.doc["nodes"] if "mesh" in node]
        self.named = {node["name"]: node for node in self.mesh_nodes}

    def primitives(self, node):
        assert not any(attr in node for attr in ("translation", "scale", "rotation", "matrix", "children"))
        return self.doc["meshes"][node["mesh"]]["primitives"]

    def stream(self, accessor_id):
        if accessor_id in self.edits:
            return self.edits[accessor_id]
        accessor = self.doc["accessors"][accessor_id]
        view = self.doc["bufferViews"][accessor["bufferView"]]
        assert "sparse" not in accessor
        elements = ATTRIBUTES[accessor["type"]]
        field = struct.Struct("<" + COMPONENTS[accessor["componentType"]] * elements)
        start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        stride = view.get("byteStride", field.size)
        return [field.unpack_from(self.binary, start + row * stride) for row in range(accessor["count"])]


class Glb:
    def __init__(self, source):
        self.source = source
        self.raw = bytearray()
        self.material_ids = {}
        self.doc = {
            "asset": deepcopy(source.doc["asset"]), "scene": 0, "scenes": [{"nodes": []}],
            "extensionsUsed": ["KHR_materials_emissive_strength", "KHR_materials_specular"],
            "nodes": [], "meshes": [], "materials": [], "accessors": [], "bufferViews": [],
            "buffers": [{"byteLength": 0}],
        }

    def attribute(self, values, fields, template):
        flat = array(COMPONENTS[template["componentType"]], (value for item in values for value in item))
        self.raw.extend(b"\0" * (-len(self.raw) % 4))
        stride = flat.tobytes()
        slot = len(self.doc["bufferViews"])
        self.doc["bufferViews"].append({"buffer": 0, "byteOffset": len(self.raw), "byteLength": len(stride),
                                        "target": fields})
        self.raw.extend(stride)
        spec = {key: template[key] for key in ("componentType", "type", "normalized") if key in template}
        spec.update({"bufferView": slot, "count": len(values)})
        if "min" in template:
            zipped = list(zip(*values))
            spec["min"] = [min(values) for values in zipped]
            spec["max"] = [max(values) for values in zipped]
        target = len(self.doc["accessors"])
        self.doc["accessors"].append(spec)
        return target

    def primitive(self, source, attrs, indices):
        mapping = {}
        ordered = []
        index_data = []
        for vertex in indices:
            if vertex not in mapping:
                mapping[vertex] = len(ordered)
                ordered.append(vertex)
            index_data.append((mapping[vertex],))
        streams = {}
        for tag, values in attrs.items():
            template = self.source.doc["accessors"][source["attributes"][tag]]
            streams[tag] = self.attribute([values[index] for index in ordered], 34962, template)
        material = source["material"]
        if material not in self.material_ids:
            self.material_ids[material] = len(self.doc["materials"])
            self.doc["materials"].append(deepcopy(self.source.doc["materials"][material]))
        stored = self.attribute(index_data, 34963, {"componentType": 5125, "type": "SCALAR"})
        return {"attributes": streams, "indices": stored, "material": self.material_ids[material]}

    def add(self, node, *, tile_width=0):
        chunks = defaultdict(list)
        for primitive in self.source.primitives(node):
            attrs = {key: self.source.stream(idx) for key, idx in primitive["attributes"].items()}
            attrs["POSITION"] = [to_world(p) for p in attrs["POSITION"]]
            indices = [value[0] for value in self.source.stream(primitive["indices"])]
            if tile_width <= 0:
                chunks[()].append(self.primitive(primitive, attrs, indices))
                continue
            tiles = defaultdict(list)
            for i in range(0, len(indices), 3):
                face = indices[i:i + 3]
                corners = [attrs["POSITION"][index] for index in face]
                x, _, z = (sum(axis) / 3 for axis in zip(*corners))
                tiles[floor(x / tile_width), floor(z / tile_width)].extend(face)
            for tile, faces in sorted(tiles.items()):
                chunks[tile].append(self.primitive(primitive, attrs, faces))
        for tile, primitives in sorted(chunks.items()):
            name = node["name"] + (f" {tile[0]} {tile[1]}" if tile else "")
            self.doc["scenes"][0]["nodes"].append(len(self.doc["nodes"]))
            self.doc["nodes"].append({"name": name, "mesh": len(self.doc["meshes"])})
            self.doc["meshes"].append({"name": name, "primitives": primitives})

    def save(self, path):
        self.raw.extend(b"\0" * (-len(self.raw) % 4))
        self.doc["buffers"][0]["byteLength"] = len(self.raw)
        payload = json.dumps(self.doc, separators=(",", ":"), ensure_ascii=False).encode()
        payload += b" " * (-len(payload) % 4)
        with path.open("wb") as stream:
            stream.write(struct.pack("<4sIII4s", b"glTF", 2, 28 + len(payload) + len(self.raw), len(payload), b"JSON"))
            stream.write(payload)
            stream.write(struct.pack("<I4s", len(self.raw), b"BIN\0"))
            stream.write(self.raw)
        print(path.name, len(self.doc["nodes"]), path.stat().st_size)


def is_hive(name):
    return name.startswith(("Cave_", "Hive", "Nest_"))


# Cross sections in Godot metres, measured from the fort. A gentle rise
# towards the galleries keeps the floor in sight from the parapet. Outside
# the walking surface the original dunes climb back into the cliff bases.
WIDTHS = ((35, 27.8, 34), (60, 45, 53), (100, 57, 65), (150, 68, 76),
          (200, 81, 89), (300, 94, 102), (400, 96, 104), (500, 92, 100),
          (600, 83, 90))
SCREEN_MOVES = ((-19, 3), (-43, 20), (-70, 56), (0, 0), (36, 17), (11, -11))
ARCH_MOVES = {"Rock • The long crossing": (-16, 0), "Rock • Twin windows": (9, 0)}
PIERS = ("Rock • West needles", "Rock • Flint pinnacles", "Rock • Broken strata")
LEDGES = ("Rock • Cleaved sandstone", "Rock • Highland bedding")
GRAVEL = ("Sand • Gravel and scrub", "Sand • Talus", "Sand • Flakes of shale",
          "Rock • Talus fans", "Rock • Fallen ledges")


def ramp(t):
    t = max(0., min(1., t))
    return t * t * (3 - 2 * t)


def radius(z, east):
    k = 2 if east else 1
    for a, b in zip(WIDTHS, WIDTHS[1:]):
        if z <= b[0]:
            return a[k] + (b[k] - a[k]) * (z - a[0]) / (b[0] - a[0])
    return WIDTHS[-1][k]


def basin(x, z, original):
    if z <= 26 or z >= 615:
        return original
    margin = abs(x) - radius(z, x > 0)
    weight = (1 - ramp((margin - 6) / 32)) * ramp((z - 26) / 16) * ramp((615 - z) / 40)
    # The eastern mineral spires belong to the unchanged hive. Their
    # foundations reach Y=18.2 at X=99, well in front of the cave mouths.
    weight *= 1 - ramp((x - 88) / 10) * ramp((z - 430) / 59) * ramp((570 - z) / 33)
    # Preserve the local rock notch and its source contact triangles.
    distance = hypot(x - 14.5, z - 82.4)
    weight *= ramp((distance - 6.4) / 4.5)
    if not weight:
        return original
    dune = .135 * sin(.117 * x + .087 * z + 1.4 * sin(.034 * z - .02 * x))
    ripple = .057 * sin(.243 * x - .154 * z + .86 * sin(.09 * x))
    grain = .024 * sin(.334 * z + .265 * x + sin(.173 * z))
    height = 11.4 * ((z - 26) / 594) ** 1.55 + dune + ripple + grain
    y = original + weight * (height - original)
    # A shallow crest at the foot of the hive hides the central
    # release points from the parapet. Blend the opposite face into
    # the existing cave floor, keeping both apertures and foundations.
    crest = ramp((z - 355) / 224) * (1 - ramp((abs(x - 4.) - 30.) / 74.))
    crest *= 1 - ramp((x - 86) / 12) * ramp((z - 430) / 59) * ramp((570 - z) / 33)
    if z >= 579.:
        rim = 12.97 + .40 * (dune + ripple + grain)
        crest *= 1 - ramp((z - 579) / 36)
        return y + crest * (rim - y)
    lift = 12.97 - 11.4 * ((579 - 26) / 594) ** 1.55
    return y + crest * (lift - .60 * (dune + ripple + grain))


class Sand:
    """One indexed source grid shared by rendering, contacts and the survey."""

    def __init__(self, source, name, spacing):
        mesh = source.primitives(source.named[name])[0]
        self.attrs = mesh["attributes"]
        self.vertices = source.stream(self.attrs["POSITION"])
        self.step = spacing * SCALE
        self.x0 = min(p[0] for p in self.vertices) * SCALE + ORIGIN[0]
        self.z0 = min(p[2] for p in self.vertices) * SCALE + ORIGIN[2]
        cells = [(round((x * SCALE + ORIGIN[0] - self.x0) / self.step),
                  round((z * SCALE + ORIGIN[2] - self.z0) / self.step)) for x, _, z in self.vertices]
        self.nx = max(i for i, j in cells) + 1
        self.nz = max(j for i, j in cells) + 1
        self.slots = [i * self.nz + j for i, j in cells]
        self.old = [None] * (self.nx * self.nz)
        for k, (_, y, _) in zip(self.slots, self.vertices):
            self.old[k] = y * SCALE
        assert None not in self.old
        self.height = self.old.copy()
        self.diagonal = bytearray((self.nx - 1) * (self.nz - 1))
        faces = iter(source.stream(mesh["indices"]))
        for a, b, c in zip(faces, faces, faces):
            tri = (self.slots[a[0]], self.slots[b[0]], self.slots[c[0]])
            first = min(tri)
            if max(tri) - first == self.nz + 1:
                self.diagonal[first - first // self.nz] = 1

    def sample(self, x, z, before=False):
        x = max(0., min(self.nx - 1.0000001, (x - self.x0) / self.step))
        z = max(0., min(self.nz - 1.0000001, (z - self.z0) / self.step))
        i, j = int(x), int(z)
        u, v = x - i, z - j
        k = i * self.nz + j
        h = self.old if before else self.height
        a, b, c, d = h[k], h[k + self.nz], h[k + self.nz + 1], h[k + 1]
        if self.diagonal[k - i]:
            return a + u * (b - a) + v * (c - b) if u >= v else a + v * (d - a) + u * (c - d)
        if u + v <= 1:
            return a + u * (b - a) + v * (d - a)
        return c + (1 - u) * (d - c) + (1 - v) * (b - c)

    def shape(self, source, other, near):
        for slot, p in zip(self.slots, self.vertices):
            x, y, z = to_world(p)
            h = basin(x, z, y)
            if near and slot % self.nz == self.nz - 1:
                # The two original meshes differ by a factor of two. Put
                # odd vertices on the coarse edge, not on a new wave crest.
                h = other.sample(x, other.z0)
            self.height[slot] = h
        source.edits[self.attrs["POSITION"]] = [(p[0], self.height[k] / SCALE, p[2])
                                                for k, p in zip(self.slots, self.vertices)]

    def normals(self, source, near, far):
        normals = source.stream(self.attrs["NORMAL"])
        for idx, k in enumerate(self.slots):
            i, j = divmod(k, self.nz)
            if self.height[k] == self.old[k] or not (0 < i < self.nx - 1):
                continue
            x, _, z = to_world(self.vertices[idx])
            if abs(z - far.z0) < .001:
                dx = far.sample(x - far.step, z) - far.sample(x + far.step, z)
                dz = near.sample(x, z - far.step) - far.sample(x, z + far.step)
                dy = 2 * far.step
            else:
                dx = self.height[k - self.nz] - self.height[k + self.nz]
                dz = self.height[k - 1] - self.height[k + 1]
                dy = 2 * self.step
            length = sqrt(dx * dx + dy * dy + dz * dz)
            normals[idx] = (dx / length, dy / length, dz / length)
        source.edits[self.attrs["NORMAL"]] = normals


def components(points, indices):
    """Weld split normals only when finding a stone. Keep the GLB indices."""
    links = list(range(len(points)))
    def root(k):
        while links[k] != k:
            links[k] = links[links[k]]
            k = links[k]
        return k
    first = {}
    for k, p in enumerate(points):
        links[k] = first.setdefault(p, k)
    faces = iter(indices)
    for a, b, c in zip(faces, faces, faces):
        i = root(a[0])
        links[root(b[0])] = i
        links[root(c[0])] = i
    groups = defaultdict(list)
    for k in range(len(points)):
        groups[root(k)].append(k)
    return groups.values()


def settle(source, node, near, far):
    name = node["name"]
    screen = name.startswith("Rock • Wind-cut screen")
    if not screen and name not in ARCH_MOVES and not name.startswith(PIERS + LEDGES + GRAVEL):
        return
    move = SCREEN_MOVES[int(name[-2:]) - 1] if screen else ARCH_MOVES.get(name, (0, 0))
    if screen and move == (0, 0):
        return

    def floor_y(x, z, before=False):
        return (near if z < far.z0 else far).sample(x, z, before)

    for mesh in source.primitives(node):
        slot = mesh["attributes"]["POSITION"]
        material = source.doc["materials"][mesh["material"]]["name"]
        shale = name.startswith(LEDGES + ("Sand • Flakes of shale",))
        pebble = name.startswith(("Sand • Gravel and scrub", "Sand • Talus")) and material not in ("grass", "reed", "salt")
        vertices = source.stream(slot)
        for group in components(vertices, source.stream(mesh["indices"])):
            points = [to_world(vertices[k]) for k in group]
            xs, ys, zs = zip(*points)
            x, z = (min(xs) + max(xs)) * .5, (min(zs) + max(zs)) * .5
            if max(zs) <= 26 or min(zs) >= 615:
                continue
            dx, dz = move
            if name.startswith(PIERS):
                # Translate whole pinnacles, never stretch their strata.
                shift = max((radius(pz, px > 0) + 4 - abs(px)
                             for px, _, pz in points if 35 <= pz <= 600), default=0.)
                dx = max(0., shift) * (1 if x > 0 else -1)
            if shale:
                # Carry the broad plates back onto their eastern shelf, where
                # their original bedding angle still follows the hillside.
                dx = (11 * ramp((x - 77) / 9) * ramp((122 - x) / 24)
                      * ramp((z - 420) / 44) * ramp((570 - z) / 28))
            old_y = floor_y(x, z, True)
            y = floor_y(x + dx, z + dz)
            dy = y - old_y
            if not dx and not dz and abs(dy) < 1e-7:
                continue
            # The arches keep their original roofline. Gravel follows the
            # sand, including undercut fragments near the old dune crests.
            if name in ARCH_MOVES and max(zs) - min(zs) + max(xs) - min(xs) > 10:
                dy = 0.
            offsets = [py - floor_y(px + dx, pz + dz) for px, py, pz in points]
            if shale or pebble:
                # Static decoration has no collider. Seat the exposed lip in
                # the sand throughout the traversable width. Grass stays tall.
                exposed = [gap for gap, (px, _, pz) in zip(offsets, points)
                           if abs(px + dx) <= radius(pz + dz, px + dx > 0) + 2]
                if exposed:
                    cap = (.155 if shale else .122) + .038 * sin(x * 2.3 - z)
                    dy = min(dy, cap - max(exposed))
            dy -= max(0., min(offsets) + dy + .012)
            for k in group:
                px, py, pz = vertices[k]
                vertices[k] = px + dx / SCALE, py + dy / SCALE, pz + dz / SCALE
        source.edits[slot] = vertices


def valley_model(source: Path):
    """Prepare a fresh copy. All coordinates in Canyon streams stay in source units."""
    model = Canyon(source / "Canyon.glb")
    near, far = Sand(model, NEAR, 1.55), Sand(model, FAR, 3.10)
    far.shape(model, near, False)
    near.shape(model, far, True)
    near.normals(model, near, far)
    far.normals(model, near, far)
    model.survey = (near, far)
    for node in model.mesh_nodes:
        settle(model, node, near, far)
    return model


def pack_map(source, output, *, include_hive=False):
    groups = {name: Glb(source) for name in ("ground", "cliffs", "scree", "hive")}
    contacts = ("Rock • Eastern divide", "Rock • Western divide", "Rock • West escarpment",
                "Rock • Eastern shoulder", "Rock • Fore arête", "Rock • Outer shelves",
                "Rock • Distant headwall", "Rock • Red bluff", "Rock • Sunstep fault",
                "Rock • Wind-cut screen", "Rock • The long crossing", "Rock • Twin windows",
                "Rock • Flint pinnacles", "Rock • West needles")
    for node in source.mesh_nodes:
        name = node["name"]
        if name in (NEAR, FAR, "Sand • Hinterland"):
            tiles = 56 if name != "Sand • Hinterland" else 0
            groups["ground"].add(node, tile_width=tiles)
        elif is_hive(name):
            if include_hive:
                groups["hive"].add(node)
        elif name.startswith(contacts):
            groups["cliffs"].add(node)
        elif name.startswith(("Rock • ", "Sand • ", "Distant • ")):
            groups["scree"].add(node)
    for name, pack in groups.items():
        if pack.doc["nodes"]:
            pack.save(output / f"authored_{name}.glb")


def survey(source, output):
    with output.open("w") as stream:
        print('[gd_resource type="Resource" format=3]\n\n[resource]', file=stream)
        for tag, grid in zip(("near", "far"), source.survey):
            print(f"metadata/{tag}_start = Vector2({grid.x0:.7f}, {grid.z0:.7f})", file=stream)
            print(f"metadata/{tag}_step = {grid.step:.7f}", file=stream)
            print(f"metadata/{tag}_size = Vector2i({grid.nx}, {grid.nz})", file=stream)
            print(f"metadata/{tag}_height = PackedFloat32Array(", file=stream)
            print(",\n".join(",".join(f"{h:.6f}" for h in grid.height[index:index + grid.nz])
                              for index in range(0, len(grid.height), grid.nz)) + ")", file=stream)
            print(f"metadata/{tag}_diagonal = PackedByteArray(", file=stream)
            print(",\n".join(",".join(map(str, grid.diagonal[index:index + grid.nz - 1]))
                              for index in range(0, len(grid.diagonal), grid.nz - 1)) + ")", file=stream)


def main():
    source, output = map(Path, sys.argv[1:3])
    output.mkdir(parents=True, exist_ok=True)
    model = valley_model(source)
    pack_map(model, output, include_hive="--with-hive" in sys.argv[3:])
    survey(model, output / "authored_height.tres")


if __name__ == "__main__":
    main()
