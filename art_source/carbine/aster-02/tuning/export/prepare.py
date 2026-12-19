"""Prepare the authored assets, omit lettering and fit the rangefinder."""
from collections import defaultdict
from functools import cached_property
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Export"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from partition import GLTF_TYPES, PARTS, read_glb, repack
from runtime_parts import lettering, range_batches


def components(xyz):
    # Join seams for connectivity only. The output uses the original indices.
    points = np.rint(xyz.reshape(-1, 3) * 1e6).astype("i4")
    ids = np.unique(points, axis=0, return_inverse=True)[1].reshape(-1, 3)
    roots = np.arange(ids.max() + 1)
    while True:
        before = roots.copy()
        np.minimum.at(roots, ids, roots[ids].min(axis=1)[:, None])
        roots = roots[roots]
        if np.array_equal(before, roots):
            break
    groups = roots[ids[:, 0]]
    for key in np.unique(groups):
        yield np.flatnonzero(groups == key)


def split_base(path, output):
    doc, data = read_glb(path)
    names = (*PARTS, "OpenTrim")

    def classify(name, material, triangles):
        result = np.full(len(triangles), names.index(name))
        if name == "Body" and material == 0:
            # Two complete trim pieces disappear behind the interchangeable window.
            local = (triangles[:, :, 0] > .1615) & (triangles[:, :, 0] < .1718)
            local &= (triangles[:, :, 1] > .1046) & (abs(triangles[:, :, 2]) < .0162)
            # Disc.140–151 belong to the stock magazine, despite being in
            # the static trim collection. Keep all three concentric shells
            # of the four corner screws on the moving magazine during reload.
            x, y, z = triangles.transpose(2, 0, 1)
            screws = (abs(x - .00875) < .0028) | (abs(x - .09939) < .0028)
            screws &= (abs(y + .05255) < .0028) & (abs(abs(z) - .0494) < .0012)
            for group in components(triangles):
                if local[group].all():
                    result[group] = names.index("OpenTrim")
                elif screws[group].all():
                    result[group] = names.index("Magazine")
            expected = 0 if any(m["name"] == "OpenTrim" for m in doc["meshes"]) else 824
            assert np.count_nonzero(result == names.index("OpenTrim")) == expected, "Review base trim"
            assert np.count_nonzero(result == names.index("Magazine")) in (0, 2160), "Review magazine screws"
        return result

    repack(doc, data, output, names, classify, 176488)


class Piece:
    def __init__(self, slot, triangles, faces):
        self.slot = slot
        self.branch, rank = slot[0].split("_R")
        self.first = int(rank)
        self.last = 5
        self.faces = faces
        self.tri = triangles[faces].astype(float)
        self.lo = self.tri.min(axis=(0, 1))
        self.hi = self.tri.max(axis=(0, 1))
        if self.branch != "Accuracy":
            return
        x, y, z = self.lo
        # Keep side plates. Supersede only the old ears, bridges and plaques.
        if self.first == 1 and y > .106:
            self.last = 2
        if self.first == 2 and y > .124:
            self.last = 2
        if self.first == 3 and y > .131 and abs(z + self.hi[2]) < .06:
            self.last = 3
        if self.first == 4 and y > .14 and x > .187 and abs(z + self.hi[2]) < .06:
            self.last = 4

    @cached_property
    def planes(self):
        # Only trust consistently wound, closed shells.
        points = self.tri.reshape(-1, 3)
        idx = np.unique(points, axis=0, return_inverse=True)[1].reshape(-1, 3)
        edges = np.stack((idx, np.roll(idx, -1, axis=1)), axis=-1).reshape(-1, 2)
        directed = set(map(tuple, edges))
        if len(directed) != len(edges) or any((b, a) not in directed for a, b in directed):
            return None
        a, b, c = self.tri.transpose(1, 0, 2)
        normals = np.cross(b - a, c - a)
        normals /= np.linalg.norm(normals, axis=1)[:, None]
        return normals.T, (a * normals).sum(axis=1) - 1e-6

    def covers(self, other):
        if not (np.all(self.lo < other.lo - 1e-6) and np.all(self.hi > other.hi + 1e-6)):
            return False
        if self.planes is None:
            return False
        normals, limits = self.planes
        return np.all(other.tri.reshape(-1, 3) @ normals < limits)


def prepare_layers(path, output, field_kit=None):
    doc, data = read_glb(path)

    def array(i):
        acc = doc["accessors"][i]
        view = doc["bufferViews"][acc["bufferView"]]
        assert "byteStride" not in view
        width = 3 if acc["type"] == "VEC3" else 1
        return np.frombuffer(data, GLTF_TYPES[acc["componentType"]], acc["count"] * width,
                             view.get("byteOffset", 0) + acc.get("byteOffset", 0))

    pieces = defaultdict(list)
    labels = {}
    marks = lettering()
    skipped = 0
    for mesh in doc["meshes"]:
        for p in mesh["primitives"]:
            slot = mesh["name"], p["material"]
            xyz = array(p["attributes"]["POSITION"]).reshape(-1, 3)[array(p["indices"]).reshape(-1, 3)]
            labels[slot] = np.full(len(xyz), -1)
            printed = np.zeros(len(xyz), dtype=bool)
            if p["material"] == 0:
                for low, high in marks.pop(mesh["name"], []):
                    mask = ((xyz >= low - 2e-6) & (xyz <= high + 2e-6)).all(axis=(1, 2))
                    assert mask.any(), (mesh["name"], low, high)
                    printed |= mask
                skipped += printed.sum()
            for faces in components(xyz):
                if printed[faces].any():
                    assert printed[faces].all(), "A printed mark overlaps adjacent geometry"
                    continue
                part = Piece(slot, xyz, faces)
                pieces[part.branch].append(part)

    groups = {}
    for parts in pieces.values():
        for part in parts:
            # Never cull across branches or against temporary cover.
            for cover in parts:
                if part.first < cover.first <= part.last and cover.last == 5 and cover.covers(part):
                    part.last = cover.first - 1
            name = f"{part.branch}_R{part.first}"
            if part.last < 5:
                name += f"_Until{part.last}"
            labels[part.slot][part.faces] = groups.setdefault(name, len(groups))
    assert len(doc["meshes"]) == 30 and not marks
    assert sum(np.count_nonzero(v < 0) for v in labels.values()) == skipped
    additions = list(range_batches(groups, [m["name"] for m in doc["materials"]], field_kit))
    added = sum(len(item[2]) // 3 for item in additions)
    print("Lettering excluded:", skipped, "rangefinder, reserve and early optics added:", added)
    total = sum(map(len, labels.values())) - skipped + added
    repack(doc, data, output, list(groups), lambda name, mat, xyz: labels[name, mat], total, additions)
    for rank in range(6):
        shown = [p for branch in pieces.values() for p in branch if p.first <= rank <= p.last]
        extra = 0
        for index, _, ids, _ in additions:
            _, first, *end = list(groups)[index].split("_")
            if int(first[1:]) <= rank <= (int(end[0][5:]) if end else 5):
                extra += len(ids) // 3
        print("Rank", rank, "triangles", sum(len(p.faces) for p in shown) + extra)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    base, layers, folder = map(Path, argv)
    split_base(base, folder / "carbine.glb")
    prepare_layers(layers, folder / "tuning.glb")
