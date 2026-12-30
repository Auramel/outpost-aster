"""Bake full-width approach paths on the same relief used by the game meshes."""

from bisect import bisect_right
from heapq import heappop, heappush
from math import ceil, floor, hypot, sin
from pathlib import Path
import json
import sys

from authored_valley import FAR, NEAR, SCALE, to_world, valley_model

GRID = 2.0
DIRECTIONS = ((1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1))
ROCKS = ("Rock • The long crossing", "Rock • Twin windows", "Rock • Wind-cut screen",
         "Rock • Red bluff", "Rock • Sunstep fault", "Rock • Flint pinnacles", "Rock • West needles")


class Heights:
    def __init__(self, source, name, spacing):
        geometry = source.primitives(source.named[name])[0]
        points = [to_world(p) for p in source.stream(geometry["attributes"]["POSITION"])]
        self.origin = min(p[0] for p in points), min(p[2] for p in points)
        self.step = spacing * SCALE
        positions = [(round((x - self.origin[0]) / self.step), round((z - self.origin[1]) / self.step))
                     for x, _, z in points]
        self.last = tuple(map(max, zip(*positions)))
        self.height = {key: p[1] for key, p in zip(positions, points)}
        faces = source.stream(geometry["indices"])
        self.diagonal = set()
        for i in range(0, len(faces), 3):
            corners = {positions[key[0]] for key in faces[i:i + 3]}
            x, z = (min(axis) for axis in zip(*corners))
            if {(x, z), (x + 1, z + 1)}.issubset(corners):
                self.diagonal.add((x, z))

    def sample(self, x, z):
        x = min(self.last[0] - 1e-6, max(0, (x - self.origin[0]) / self.step))
        z = min(self.last[1] - 1e-6, max(0, (z - self.origin[1]) / self.step))
        i, j = int(x), int(z)
        u, v = x - i, z - j
        a, b, c, d = (self.height[corner] for corner in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)))
        if (i, j) in self.diagonal:
            return a + u * (b - a) + v * (c - b) if u >= v else a + v * (d - a) + u * (c - d)
        if u + v <= 1:
            return a + u * (b - a) + v * (d - a)
        return c + (1 - u) * (d - c) + (1 - v) * (b - c)


class Passages:
    def __init__(self, model):
        self.near = Heights(model, NEAR, 1.55)
        self.far = Heights(model, FAR, 3.10)
        self.edge_cache = {}
        self.obstacles = set()
        # Rasterize projected faces at one metre for the obstacle clearance test.
        for node in model.mesh_nodes:
            if node["name"].startswith(ROCKS):
                for primitive in model.primitives(node):
                    positions = [to_world(p) for p in model.stream(primitive["attributes"]["POSITION"])]
                    indices = model.stream(primitive["indices"])
                    for i in range(0, len(indices), 3):
                        self.add_face(*(positions[index[0]] for index in indices[i:i + 3]))

    def height(self, x, z):
        ground = self.far if z >= self.far.origin[1] else self.near
        return ground.sample(x, z)

    def add_face(self, a, b, c):
        dx, dz = b[0] - a[0], b[2] - a[2]
        ex, ez = c[0] - a[0], c[2] - a[2]
        det = dx * ez - dz * ex
        if abs(det) < 1e-7:
            return
        xs = range(max(-117, floor(min(a[0], b[0], c[0]))), min(123, ceil(max(a[0], b[0], c[0]))) + 1)
        zs = range(max(28, floor(min(a[2], b[2], c[2]))), min(668, ceil(max(a[2], b[2], c[2]))) + 1)
        for x in xs:
            for z in zs:
                u = ((x - a[0]) * ez - (z - a[2]) * ex) / det
                v = (dx * (z - a[2]) - dz * (x - a[0])) / det
                if u >= 0 and v >= 0 and u + v <= 1:
                    y = a[1] + u * (b[1] - a[1]) + v * (c[1] - a[1])
                    if y > self.height(x, z) + .28:
                        self.obstacles.add((x, z))

    def walkable(self, a, b, width):
        x, z = a
        dx, dz = b[0] - x, b[1] - z
        length = hypot(dx, dz)
        if length < 1e-5:
            return True
        tangent_x, tangent_z = dx / length, dz / length
        count = ceil(length / .41)
        initial = self.height(x, z)
        for i in range(count + 1):
            t = i / count
            px, pz = x + t * dx, z + t * dz
            for edge in (-width, 0, width):
                if (round(px - tangent_z * edge), round(pz + tangent_x * edge)) in self.obstacles:
                    return False
            if i:
                y = self.height(px, pz)
                # Body must be able to climb the true source triangles.
                if (y - initial) / (length / count) > .58:
                    return False
                ahead = self.height(px + .08 * tangent_x, pz + .08 * tangent_z)
                cross = self.height(px - .08 * tangent_z, pz + .08 * tangent_x)
                forward_slope = (ahead - y) / .08
                lateral_slope = (cross - y) / .08
                if forward_slope > .07 and hypot(forward_slope, lateral_slope) > .84:
                    return False
                initial = y
        return True

    def connector(self, point, entering, width):
        x, z = map(lambda value: round(value / GRID), point)
        nearby = [(i, j) for i in range(x - 3, x + 4) for j in range(z - 3, z + 4)]
        nearby.sort(key=lambda pos: hypot(pos[0] * GRID - point[0], pos[1] * GRID - point[1]))
        for candidate in nearby:
            exact = tuple(n * GRID for n in candidate)
            a, b = (point, exact) if entering else (exact, point)
            if self.walkable(a, b, width):
                return candidate
        raise RuntimeError(f"No walkable connector at {point}")

    def route(self, prefix, suffix, guide, width):
        start = self.connector(prefix, True, width)
        goal = self.connector(suffix, False, width)
        least_z = min(start[1], goal[1]) - 5
        max_z = max(start[1], goal[1]) + 3
        along = sorted((z, x) for x, _, z in guide)
        depths = [position[0] for position in along]
        scores = {start: 0.0}
        previous = {}
        queue = [(hypot(start[0] - goal[0], start[1] - goal[1]), 0.0, start)]
        while queue:
            _, score, current = heappop(queue)
            if current == goal:
                break
            if score > scores[current]:
                continue
            for dx, dz in DIRECTIONS:
                adjacent = current[0] + dx, current[1] + dz
                if not (-58 <= adjacent[0] <= 61 and least_z <= adjacent[1] <= max_z):
                    continue
                x, z = adjacent[0] * GRID, adjacent[1] * GRID
                close = min(len(along) - 1, bisect_right(depths, z))
                penalty = .025 * abs(x - along[close][1])
                cost = score + hypot(dx, dz) * (1.0 + penalty)
                if cost >= scores.get(adjacent, float("inf")):
                    continue
                edge = current, adjacent, width
                safe = self.edge_cache.get(edge)
                if safe is None:
                    safe = self.walkable((current[0] * GRID, current[1] * GRID), (x, z), width)
                    self.edge_cache[edge] = safe
                if safe:
                    scores[adjacent] = cost
                    previous[adjacent] = current
                    distance = hypot(adjacent[0] - goal[0], adjacent[1] - goal[1])
                    heappush(queue, (cost + distance, cost, adjacent))
        if goal not in previous and start != goal:
            raise RuntimeError(f"No full route from {prefix} to {suffix}")
        points = [suffix, (goal[0] * GRID, goal[1] * GRID)]
        cursor = goal
        while cursor != start:
            cursor = previous[cursor]
            points.append((cursor[0] * GRID, cursor[1] * GRID))
        points.append(prefix)
        points.reverse()
        result = []
        index = 0
        while index < len(points) - 1:
            result.append(points[index])
            for target in range(min(index + 6, len(points) - 1), index, -1):
                if self.walkable(points[index], points[target], width):
                    index = target
                    break
            else:
                raise RuntimeError(f"A validated path contains a blocked step at {points[index]}")
        return [(x, self.height(x, z), z) for x, z in result[1:]]


# Desired outside files of the twelve exits, in world metres. Keep
# broad shoulders upstream, then converge on the existing wall targets.
FRONT = ((60, -45, 53), (100, -57, 65), (150, -68, 76), (200, -81, 89),
         (300, -94, 102), (400, -96, 104), (430, -95, 102),
         (488, -93, 85), (535, -89, 84), (570, -86, 91), (600, -83, 90))


def guide(index, entry, finish):
    mouth = index // 2
    fraction = mouth / 11 if index < 24 else .45
    side = (index % 2 - .5) * 2.4 if index < 24 else 0
    start_x, _, start_z = entry
    end_x, _, end_z = finish
    knots = [(end_z, end_x)]
    for z, left, right in FRONT:
        x = left + fraction * (right - left) + side
        knots.append((z, x))
    knots.append((start_z, start_x))
    def centre(z):
        i = bisect_right(knots, (z, float("inf")))
        low, a = knots[i-1]
        high, b = knots[i]
        t = (z - low) / (high - low)
        x = a + t * (b - a)
        # Keep the original mouth tangent and blend into the fan.
        if z > 540:
            weight = (z-540) / (start_z-540)
            x += (start_x-x) * weight * weight
        if 110 < z < 540:
            x += 1.6 * sin(mouth * .84 + z * .031) * sin((z-110) / 430 * 3.14159265)
        # Two files pass either side of the wind-cut buttress.
        if 59 < z < 110:
            weight = min(1., (z-59)/14., (110-z)/18.)
            edge = min(x,6.) if fraction <= 6/11 else max(x,23.)
            x += (edge-x)*weight
        return x
    # Short segments support deviations along the path. The endpoint
    # remains the original one for each of the two branches per exit.
    return [(start_x,start_z)] + [(centre(z), z) for z in range(int(start_z-6)//10*10, 39, -10)
                                   if z-end_z >= 6.] + [(end_x,end_z)]


def approach(corridor, index, entry, finish, width):
    line = guide(index, entry, finish)
    result = []
    step = 0
    while step + 1 < len(line):
        start = line[step]
        step += 1
        x, z = line[step]
        if corridor.walkable(start,(x,z),width):
            result.append((x, corridor.height(x,z), z))
            continue
        # A local bend around an outcrop must rejoin this file, not
        # become a shortcut across the other eleven routes.
        while step + 1 < len(line) and not corridor.walkable(line[step],line[step+1],width):
            step += 1
        detour = corridor.route(start,line[step],[(a,0,b) for a,b in line],width)
        result.extend(detour)
        x, z = line[step]
        if not detour or hypot(detour[-1][0]-x,detour[-1][2]-z) > .01:
            result.append((x,corridor.height(x,z),z))
    return result


def adapted_routes(model, paths):
    corridor = Passages(model)
    result = []
    for index, path in enumerate(paths[:25]):
        source = [to_world((x, h, -z)) for x, z, h in path]
        heavy = index == 24
        prefix = [source[0]]
        for x, y, z in source[1:]:
            a, _, b = prefix[-1]
            if hypot(x - a, z - b) >= .9:
                prefix.append((x, y, z))
            if source[0][2] - z > 26.0:
                break
        width = 2.15 if heavy else 1.13
        path = prefix + approach(corridor, index, prefix[-1], source[-1], width)
        result.append(path)
        print(f"Guide {index+1:02d}: {len(path)} points", flush=True)
    return result


def main():
    directory, output = map(Path, sys.argv[1:3])
    source = valley_model(directory)
    paths = json.loads((directory / "Source/swarm.json").read_text())["paths"]
    guides = adapted_routes(source, paths)
    nests = [to_world((p[0][0], p[0][2], -p[0][1])) for p in paths[25:]]
    vector = lambda path: "PackedVector3Array(" + ", ".join(f"{n:.5f}" for p in path for n in p) + ")"
    with output.open("w") as stream:
        print('[gd_resource type="Resource" format=3]\n\n[resource]\nmetadata/ground = [', file=stream)
        for guide in guides[:24]:
            print(vector(guide) + ",", file=stream)
        print("]\nmetadata/heavy = " + vector(guides[24]), file=stream)
        print("metadata/nests = " + vector(nests), file=stream)


if __name__ == "__main__":
    main()
