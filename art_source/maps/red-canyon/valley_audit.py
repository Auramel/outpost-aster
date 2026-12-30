"""Check the packed valley against the source topology and shipped height map."""

from math import ceil, floor, hypot
from pathlib import Path
import sys

from authored_valley import (ARCH_MOVES, FAR, GRAVEL, LEDGES, NEAR, PIERS,
                             Canyon, Sand, components, radius)


def read_grid(source, metadata, tag, name, spacing):
    grid = Sand(source, name, spacing)
    for field, read in (("height", float), ("diagonal", int)):
        encoded = metadata.split(f"metadata/{tag}_{field} = ", 1)[1].split("(", 1)[1].split(")", 1)[0]
        values = list(map(read, encoded.split(",")))
        if field == "diagonal":
            assert bytes(values) == grid.diagonal
        else:
            assert len(values) == grid.nx * grid.nz
            grid.height = values
    face = source.primitives(source.named[name])[0]
    grid.material = source.doc["materials"][face["material"]]
    grid.colors = dict(zip(grid.slots, source.stream(grid.attrs["COLOR_0"])))
    return grid


def ground_check(ground, near, far):
    covered = {near: set(), far: set()}
    highest_error = 0.
    peak_slope = 0.
    count = 0
    for node in ground.mesh_nodes:
        name = node["name"]
        if not name.startswith((NEAR, FAR)):
            continue
        grid = near if name.startswith(NEAR) else far
        for mesh in ground.primitives(node):
            points = ground.stream(mesh["attributes"]["POSITION"])
            normals = ground.stream(mesh["attributes"]["NORMAL"])
            assert ground.doc["materials"][mesh["material"]] == grid.material
            assert mesh["attributes"].keys() == grid.attrs.keys()
            colors = ground.stream(mesh["attributes"]["COLOR_0"])
            slots = []
            for (x, y, z), normal, color in zip(points, normals, colors):
                i, j = round((x - grid.x0) / grid.step), round((z - grid.z0) / grid.step)
                slot = i * grid.nz + j
                slots.append(slot)
                covered[grid].add(slot)
                assert color == grid.colors[slot]
                highest_error = max(highest_error, abs(y - grid.height[slot]))
                assert abs(sum(t*t for t in normal)-1) < .001 and normal[1] > 0
            indices = iter(ground.stream(mesh["indices"]))
            for ia, ib, ic in zip(indices, indices, indices):
                corners = (slots[ia[0]], slots[ib[0]], slots[ic[0]])
                i = min(k // grid.nz for k in corners)
                j = min(k % grid.nz for k in corners)
                diagonal = max(corners) - min(corners) == grid.nz + 1
                assert diagonal == grid.diagonal[i * (grid.nz - 1) + j]
                a, b, c = points[ia[0]], points[ib[0]], points[ic[0]]
                u = tuple(t-s for t, s in zip(b, a))
                v = tuple(t-s for t, s in zip(c, a))
                ny = u[2]*v[0] - u[0]*v[2]
                assert ny > 0
                x, z = a[0], a[2]
                if (44 <= z <= 570 and abs(x) <= radius(z, x > 0) and
                        not (x >= 86 and 428 < z < 572) and hypot(x-14.5, z-82.4) > 13):
                    nx, nz = u[1]*v[2] - u[2]*v[1], u[0]*v[1] - u[1]*v[0]
                    peak_slope = max(peak_slope, hypot(nx, nz)/ny)
                count += 1
    for grid in covered:
        assert len(covered[grid]) == len(grid.height)
    assert count == 2 * sum(len(g.diagonal) for g in covered)
    seam = max(abs(near.height[(i+1)*near.nz-1] - far.sample(near.x0 + i*near.step, far.z0))
               for i in range(near.nx))
    print("sand triangles", count, "max height error", highest_error, "seam", seam, "max grade", peak_slope)
    assert highest_error < .000005 and seam < .00003 and peak_slope < .10


def rocks_check(pack, source, floor_y):
    failures = 0
    for node in pack.mesh_nodes:
        name = node["name"]
        if not name.startswith(PIERS + LEDGES + GRAVEL + ("Rock • Wind-cut screen",)) and name not in ARCH_MOVES:
            continue
        count = floating = 0
        high = -1.e9
        samples = []
        reference = source.primitives(source.named[name])
        assert len(pack.primitives(node)) == len(reference)
        for mesh, old in zip(pack.primitives(node), reference):
            assert pack.doc["materials"][mesh["material"]] == source.doc["materials"][old["material"]]
            assert mesh["attributes"].keys() == old["attributes"].keys()
            points = pack.stream(mesh["attributes"]["POSITION"])
            indices = pack.stream(mesh["indices"])
            original = source.stream(old["indices"])
            assert len(indices) == len(original)
            for tag in old["attributes"]:
                if tag == "POSITION":
                    continue
                new = pack.stream(mesh["attributes"][tag])
                past = source.stream(old["attributes"][tag])
                assert all(new[i] == past[j] for (i,), (j,) in zip(indices, original))
            for group in components(points, indices):
                shape = [points[k] for k in group]
                xs, _, zs = zip(*shape)
                x, z = (min(xs)+max(xs))*.5, (min(zs)+max(zs))*.5
                if not 30 < z < 609 or abs(x) > radius(z, x > 0)+32:
                    continue
                offsets = [py - floor_y(px, pz) for px, py, pz in shape]
                high = max(high, max(offsets))
                if min(offsets) > .005:
                    floating += 1
                    if len(samples) < 3:
                        samples.append(tuple(round(a, 2) for a in (x, z, min(offsets))))
                count += 1
        print(name, "components", count, "unsupported", floating, "max high", round(high, 3), samples)
        failures += floating
    return failures


def visibility(near, far, cliffs, scree, hive):
    # Compare the terrain horizon both before and after the edit, plus
    # a conservative skyline from the final stone, gravel and hive meshes.
    # An arch counts as solid beneath its roof. No fog or game actors.
    eye_y, eye_z = 11.168, 13.18
    resolution = 150
    columns = range(-resolution, resolution+1)
    events = {col: [] for col in columns}
    for model in (cliffs, scree, hive):
        for node in model.mesh_nodes:
            for mesh in model.primitives(node):
                bounds = model.doc["accessors"][mesh["attributes"]["POSITION"]]
                if bounds["max"][2] < 26 or bounds["min"][2] > 600:
                    continue
                points = model.stream(mesh["attributes"]["POSITION"])
                faces = iter(model.stream(mesh["indices"]))
                edges = set()
                for (a,), (b,), (c,) in zip(faces, faces, faces):
                    for i, j in ((a, b), (b, c), (c, a)):
                        if i > j:
                            i, j = j, i
                        if (i, j) in edges:
                            continue
                        edges.add((i, j))
                        x, y, z = points[i]
                        x2, y2, z2 = points[j]
                        if min(z, z2) <= eye_z or max(z, z2) < 26 or min(z, z2) > 600:
                            continue
                        a0 = resolution * x / (z-eye_z)
                        a1 = resolution * x2 / (z2-eye_z)
                        low = max(-resolution, ceil(min(a0, a1)))
                        high = min(resolution, floor(max(a0, a1)))
                        for col in range(low, high+1):
                            ray = col / resolution
                            div = x2-x - (z2-z)*ray
                            if abs(div) < 1e-10:
                                continue
                            t = ((z-eye_z)*ray - x) / div
                            depth = z + t*(z2-z)
                            if 26 <= depth <= 600:
                                events[col].append((depth, (y+t*(y2-y)-eye_y)/(depth-eye_z)))
    counts = [0, 0, 0]
    total = 0
    for col in columns:
        edges = sorted(events[col], reverse=True)
        horizons = [-1e9, -1e9, -1e9]
        for z in range(26, 601):
            depth = z - eye_z
            x = col * depth / resolution
            while edges and edges[-1][0] <= z:
                horizons[2] = max(horizons[2], edges.pop()[1])
            grid = near if z < far.z0 else far
            old = (grid.sample(x, z, True)-eye_y)/depth
            new = (grid.sample(x, z)-eye_y)/depth
            inside = z >= 45 and abs(x) <= radius(z, x > 0)
            total += int(inside)
            for i, elevation in enumerate((old, new, new)):
                if inside and elevation + .64/depth > horizons[i]:
                    counts[i] += 1
                horizons[i] = max(horizons[i], elevation)
    for count, name in zip(counts, ("old sand", "new sand", "new sand + skyline")):
        print("sampled sightlines", name, count, total, f"{100 * count / total:.1f}%")
    assert counts[2] > counts[0]


def main(source, output):
    original = Canyon(source / "Canyon.glb")
    metadata = (output / "authored_height.tres").read_text()
    near = read_grid(original, metadata, "near", NEAR, 1.55)
    far = read_grid(original, metadata, "far", FAR, 3.10)
    ground_check(Canyon(output / "authored_ground.glb"), near, far)
    cliffs = Canyon(output / "authored_cliffs.glb")
    scree = Canyon(output / "authored_scree.glb")
    visibility(near, far, cliffs, scree, Canyon(output / "authored_hive.glb"))

    def height(x, z):
        return (near if z < far.z0 else far).sample(x, z)
    failures = sum(rocks_check(pack, original, height) for pack in (cliffs, scree))
    assert not failures, failures


if __name__ == "__main__":
    main(*map(Path, sys.argv[1:3]))
