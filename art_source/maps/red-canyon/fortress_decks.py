"""Final R5 assembly in world metres. Keep shipped visual and physics parts paired."""

from array import array
from math import hypot

from canyon_mesh_edits import append_attribute, components, replace_components
from canyon_segments import CollisionWriter, IDENTITY, Transform
from command_headroom import finish_openings
from r4_base import BaseWriter


def write_assets(assets, destination):
    # Repack the affected geometry. Do not retain old stair triangles or
    # lamp definitions in the binary. Preserve the instanced hall trim.
    for key, source in assets.items():
        physical = key.endswith("collision")
        writer = CollisionWriter(source) if physical else BaseWriter(source)
        lights = []
        trim = None
        for name, node in source.nodes.items():
            if "mesh" not in node:
                if not name.startswith("RouteLamp_"):
                    lights.append(node)
            elif physical:
                writer.shape(name, [name])
            elif name == "OpsRoom_DeckTrim":
                trim = node
            else:
                writer.mesh(name, [(name, IDENTITY)])
        nodes = writer.document["nodes"]
        scene = writer.document["scenes"][0]["nodes"]
        if trim:
            mesh = next(n["mesh"] for n in nodes if n["name"] == "OpsRoom_AccessTrim")
            scene.append(len(nodes))
            nodes.append(dict(trim, mesh=mesh))
        if lights:
            writer.add_lights(lights)
        if sorted(scene) != list(range(len(nodes))):
            raise ValueError(f"Unlinked or duplicate scene node in {key}")
        writer.write(destination / f"fortress_{key}.glb")


def retain(source, name, keep):
    source.set_primitives(name, replace_components(source, name, lambda p: True if keep(p) else None))


def hull(source, name, a, b, floor, height, thickness):
    # Closed simplified collider, matching a straight run of joined panels.
    x, z = a
    u, v = b
    scale = .5 * thickness / hypot(u - x, v - z)
    dx, dz = (z - v) * scale, (u - x) * scale
    corners = [(x-dx, z-dz), (u-dx, v-dz), (u+dx, v+dz), (x+dx, z+dz)]
    points = array("f", (n for y in (floor, floor + height) for px, pz in corners for n in (px, y, pz)))
    indices = array("I", [0,1,2, 0,2,3, 4,6,5, 4,7,6])
    for i in range(4):
        j = (i + 1) % 4
        indices.extend([i,i+4,j+4, i,j+4,j])
    source.add_primitives(name, [{
        "attributes": {"POSITION": append_attribute(source, points, {"componentType": 5126, "type": "VEC3"}, "POSITION")},
        "indices": append_attribute(source, indices, {"componentType": 5125, "type": "SCALAR"}),
    }])


class CornerScreen:
    """Turn a second copy of the straight upper screen across the old stair opening."""
    @staticmethod
    def point(x, y, z):
        return 11.94 - (z + 5.75), y, -5.69 + (x - 11.94) * .79

    @staticmethod
    def normal(x, y, z):
        return -z, y, x


def remove_telemetry(assets):
    """Clear the retired four-bay cabinet behind the live camera station."""
    for key in ("static", "collision"):
        for name in ("OpsRoom_Telemetry", "OpsRoom_TelemetrySeats"):
            del assets[key].nodes[name]
    del assets["static"].nodes["OpsRoom_Telemetry.001"]  # Local lamp

    # Each rear case, vent backing, 15 slats and 9 indicators were baked
    # into the bridge. The indicator faces extend out to x = 9.797 m.
    for key, name in (("r5", "BridgeStructure"), ("r5_collision", "BridgeStructureCollision_Shape01")):
        removed = []

        def keep(part):
            x0, y0, z0 = part.low
            x1, y1, z1 = part.high
            if (9.79 < x0 and x1 < 10.52 and 16.18 < y0 and y1 < 17.86
                    and .89 < z0 and z1 < 5.72):
                removed.append(sum(len(faces) // 3 for faces in part.faces.values()))
                return False
            return True

        retain(assets[key], name, keep)
        if sorted(removed) != [12] * (4 * (1 + 15 + 9)) + [28] * 4:
            raise ValueError(f"Unexpected telemetry cabinet layout in {name}")


def remove_communications(assets):
    """Clear the east aisle from the command table to the flight deck."""
    for key in ("static", "collision"):
        for name in ("OpsRoom_Communications", "OpsRoom_CommunicationsSeats"):
            del assets[key].nodes[name]
    del assets["static"].nodes["OpsRoom_Communications.001"]

    # The four rear cases and their lit indicator strips belong to R5.
    for key, name in (("r5", "BridgeStructure"), ("r5_collision", "BridgeStructureCollision_Shape01")):
        removed = []

        def keep(part):
            x0, y0, z0 = part.low
            x1, y1, z1 = part.high
            if (22.75 < x0 and x1 < 23.50 and 16.18 < y0 and y1 < 17.86
                    and .89 < z0 and z1 < 5.72):
                removed.append(sum(len(faces) // 3 for faces in part.faces.values()))
                return False
            return True

        retain(assets[key], name, keep)
        if sorted(removed) != [12] * (4 * (1 + 15 + 9)) + [28] * 4:
            raise ValueError(f"Unexpected communications cabinet layout in {name}")


def command_landing(assets):
    static, collision = assets["static"], assets["collision"]
    finish_openings(assets)
    remove_telemetry(assets)
    remove_communications(assets)
    # Retain the L-shaped flight landing and its underside, returns, guides
    # and end screen. The six linked ramps shared a single collision island.
    name = "BridgeAccessStairs"
    retain(static, name, lambda p: p.low[0] > 11.875 and p.low[1] > 15.75)
    for source in (static, collision):
        node = source.nodes.pop(name)
        node["name"] = "CommandLanding"
        source.nodes[node["name"]] = node
    collision.set_primitives("CommandLanding", [])
    for a, b, y, height, width in [
        ((11.94,-3.79), (13.90,-3.79), 15.991, .205, 3.80),
        ((13.90,-4.755), (14.69,-4.755), 15.991, .205, 1.87),
        ((11.94,-1.942), (13.848,-1.942), 16.196, 1.82, .10),
        ((13.848,-1.942), (13.848,-3.82), 16.196, 1.82, .10),
        ((13.848,-3.82), (14.81,-3.82), 16.196, 1.82, .10),
        ((11.94,-1.942), (11.94,-3.82), 16.196, 1.82, .10),
    ]:
        hull(collision, "CommandLanding", a, b, y, height, width)
    screen = "CommandRoofScreen"
    for source in (static, collision):
        retain(source, screen, lambda p: p.low[0] > 11.86 and p.low[1] > 16.02)
        turn = list(replace_components(source, screen, lambda p: CornerScreen))
        source.add_primitives(screen, turn)
    # Only the clinic, base perimeter and technical walk keep their old lips.
    retain(collision, "OperatorOnlyGuardrails", lambda p: not (6.6 < p.center[0] < 14.6 and p.low[1] > 11 and -6 < p.center[2] < -1))
    retain(assets["r5"], "R2Guard_FlightRails", lambda p:
           p.center[0] < 6 or p.center[2] > 0 or (p.low[0] > 11.88 and p.low[1] > 17.2))
    for key, shape in (("r5", "StairServicePlinths"), ("r5_collision", "StairServicePlinths_Shape01")):
        retain(assets[key], shape, lambda p: p.center[2] > 0 or p.center[0] < 6)
    # Reuse the anodized jambs and guide lights from the two hall openings.
    for floor in (7.0044, 16.198):
        for side in (-1, 1):
            center = 15.3608 + side * .791
            transform = Transform.from_bounds(
                (16.875 + side * 1.177 - .0375, 16.1825, -.8585),
                (16.875 + side * 1.177 + .0375, 18.6175, -.6700),
                (center - .061, floor, -6.10), (center + .061, floor + 2.235, -5.945))
            static.add_primitives("CommandLiftShell", list(replace_components(static, "OpsRoom_AccessTrim",
                                   lambda p: transform if side * (p.center[0] - 16.875) > 0 else None)))
            hull(collision, "CommandLiftShell", (center - .061,-6.0225), (center + .061,-6.0225), floor, 2.235, .155)


class Panel:
    """Fit the tapered concrete, cap, wear plates and bolts of Outwork01."""
    def __init__(self, a, b, floor, height):
        self.x, self.z = a
        self.dx, self.dz = b[0] - self.x, b[1] - self.z
        self.length = hypot(self.dx, self.dz)
        self.floor, self.height = floor, height

    def point(self, x, y, z):
        # Remove the lower wall's rake and compress the 45 cm section to 21 cm.
        t = (x + 38.4634) / 2.2547
        across = (z - 10.77 - (x + 38.4634) * .5) * .47 / self.length
        if y >= 3.17:
            y -= .04
        up = (y - 2.4961) / (3.1892 - 2.4961)
        return (self.x + t * self.dx - across * self.dz, self.floor + up * self.height,
                self.z + t * self.dz + across * self.dx)

    def normal(self, x, y, z):
        along = (x + z * .5) * 2.2547 / self.length
        up = y * .6931 / self.height
        cross = z / .47
        length = hypot(along, up, cross)
        return ((along * self.dx - cross * self.dz) / self.length / length, up / length,
                (along * self.dz + cross * self.dx) / self.length / length)


def lower_panel(source):
    def keep(p):
        x, y, z = p.center
        return True if -38.45 < x < -36.21 and y > 2.49 and z > 10 and p.high[1] < 3.23 else None
    parts = list(replace_components(source, "Outwork01", keep))
    if len(parts) != 7:
        raise ValueError("Check Outwork01 parapet material islands")
    return parts


def install_panel(assets, parts, name, a, b, floor, height, guard="OperatorOnlyGuardrails"):
    visual = assets["sections" if name.startswith("MainWall") else "static"]
    material_ids = {m["name"]: i for i, m in enumerate(visual.document["materials"])}
    original = assets["sections"]
    count = max(1, round(hypot(b[0]-a[0], b[1]-a[1]) / 1.95))
    def at(t):
        return tuple(start + (end - start) * t for start, end in zip(a, b))
    for i in range(count):
        panel = Panel(at(i / count), at((i + 1) / count), floor, height)
        for part in parts:
            label = original.document["materials"][part["material"]]["name"]
            material = material_ids[label if original == visual else label.removesuffix("2")]
            attributes = {}
            for semantic, identifier in part["attributes"].items():
                schema, values = original.attribute(identifier)
                if semantic in ("POSITION", "NORMAL"):
                    method = panel.point if semantic == "POSITION" else panel.normal
                    values = array("f", (v for row in zip(*[iter(values)] * 3) for v in method(*row)))
                attributes[semantic] = append_attribute(visual, values, schema, semantic)
            schema, indices = original.attribute(part["indices"])
            visual.add_primitives(name, [{"material": material, "attributes": attributes,
                                          "indices": append_attribute(visual, indices, schema)}])
    hull(assets["collision"], name, a, b, floor, height, .21)
    # The safety lip belongs to the walking capsule, not the bullet ray.
    hull(assets["collision"], guard, a, b, floor, 1.82, .232)


def retain_deck_return(source, piece):
    # The upper capping extrusion crosses the chamfer onto the service
    # edge in the render mesh. Keep its east-facing return and end post.
    x, y, z = piece.center
    if piece.low[2] < 5.9 and piece.high[2] > 7.9 and piece.low[1] > 17.90:
        for index, faces in piece.faces.items():
            primitive = source.primitives("FlightDeckRim")[index]
            _, xyz = source.attribute(primitive["attributes"]["POSITION"])
            piece.faces[index] = [i for face in zip(*[iter(faces)] * 3)
                                  if min(xyz[3*j+2] for j in face) < 6.09
                                  or min(xyz[3*j] for j in face) > 36.49 for i in face]
        return True
    return z < 6.18 or (x > 36.49 and z < 6.30)


def parapets(assets, gate_offset):
    panels = lower_panel(assets["sections"])
    for key in ("static", "collision"):
        source = assets[key]
        for name in ("R2Guard_GalleryRails", "WestGallery"):
            retain(source, name, lambda p: not (p.low[2] > 6.30 and p.high[2] < 6.46
                                                and p.high[0] < -8.19 and p.low[1] > 12.29))
        retain(source, "FlightDeckRim", lambda p: retain_deck_return(source, p))
        retain(source, "GateApproach", lambda p: not (p.low[2] > 13.77 and p.low[1] > 9.634))
    install_panel(assets, panels, "WestGallery", (-21.43,6.384), (-8.32,6.384), 12.324, .68)
    install_panel(assets, panels, "FlightDeckRim", (25.38,8.011), (34.207,8.011), 16.193, .62)
    install_panel(assets, panels, "FlightDeckRim", (34.207,8.011), (36.62,6.13), 16.193, .62)
    # Both Stingers must cross the gate axis at Z43. The raised toe
    # plate and independent operator lip continue across each depression.
    port = .70
    for start, end, height in [
        (-5.18, -gate_offset-port, .49), (-gate_offset-port, -gate_offset+port, .13),
        (-gate_offset+port, -2.05, .49), (-2.05, 2.05, .61),
        (2.05, gate_offset-port, .49), (gate_offset-port, gate_offset+port, .13),
        (gate_offset+port, 5.18, .49),
    ]:
        install_panel(assets, panels, "GateApproach", (start,13.8044), (end,13.8044), 9.633, height)

    for side in (-5.18, 5.18):
        hull(assets["collision"], "OperatorOnlyGuardrails", (side,6.82), (side,13.805), 9.633, 1.82, .057)

    # Work from the original upright coordinates. Keep the low concrete
    # stretches and stair openings between rails, including the T-2 port.
    for bay in (1, 2, 3, 5, 6, 7):
        name = f"MainWall{bay:02}"
        floor = 7.02 if bay < 4 else 5.304
        posts = sorted((p.center[0], p.center[2]) for p in components(assets["collision"], name)
                       if abs(p.low[1] - floor) < .001 and abs(p.high[1] - floor - .4888) < .001)
        if len(posts) < 4:
            raise ValueError(f"Missing posts at {name}")
        for key in ("sections", "collision"):
            retain(assets[key], name, lambda p: not any(abs(p.center[1] - floor - offset) < .001
                   for offset in (.0494, .2444, .4888)))
        guard = name + "Lip"
        if bay == 2:
            install_panel(assets, panels, name, posts[0], posts[2], floor, .46, guard)
            install_panel(assets, panels, name, posts[3], posts[-1], floor, .46, guard)
        elif bay == 6:
            # At full depression the right Stinger exits 0.41 m above
            # this bend when firing obliquely to the left of the socket.
            install_panel(assets, panels, name, posts[0], posts[2], floor, .27, guard)
            install_panel(assets, panels, name, posts[2], posts[-1], floor, .46, guard)
        else:
            install_panel(assets, panels, name, posts[0], posts[-1], floor, .46, guard)
