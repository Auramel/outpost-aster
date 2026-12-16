"""Access corrections on the original gate, terraces and command bridge meshes."""

from dataclasses import dataclass
from math import ceil, hypot, sqrt

from canyon_mesh_edits import add_box, replace_components


@dataclass
class Rise:
    """Vertical resize about a fixed height, then optional XYZ translation."""

    scale: float = 1.0
    fixed_height: float = 0.0
    dy: float = 0.0
    dz: float = 0.0

    def point(self, x, y, z):
        return x, (y - self.fixed_height) * self.scale + self.fixed_height + self.dy, z + self.dz

    def normal(self, x, y, z):
        y /= self.scale
        length = sqrt(x * x + y * y + z * z)
        return x / length, y / length, z / length


def _change(source, name, selector):
    source.set_primitives(name, replace_components(source, name, selector))


def _transit_slab(piece):
    # This overhead plate ends immediately above the steepest part of the ramp.
    if abs(piece.low[1] - 7.90) < .02 and abs(piece.high[1] - 8.08) < .02 and piece.high[0] - piece.low[0] > 12:
        return Rise(dy=1.04)
    return True


def _transit_wedge(piece):
    # Keep the outer sill and top of the original abutment at their original datum.
    if abs(piece.low[1] - 8.05) < .02 and abs(piece.high[1] - 18.02) < .02 and abs(piece.center[0] + 8.0) < .2:
        return Rise(scale=(18.02 - 9.16) / (18.02 - 8.05), fixed_height=18.02)
    return True


def _command_ceiling(piece):
    if piece.low[1] >= 34.30:
        return Rise(dy=.52)
    return True


def _spine_edge(piece):
    low, high = piece.low, piece.high
    # Move the branch railing onto its extended deck strip, around the lift shaft.
    if (11.26 <= low[0] <= 20.60 and high[0] <= 20.62
            and -18.81 <= low[2] <= high[2] <= -18.53
            and 31.09 <= low[1] <= high[1] <= 32.25):
        return Rise(dz=.94)
    # The post at the branch entrance occupies the only usable standing lane.
    if (20.29 <= low[0] <= 20.34 and 20.66 <= high[0] <= 20.71
            and abs(piece.center[2] + 18.8) < .06 and low[1] < 31.0 and high[1] > 34.0):
        return Rise(dz=-.80)
    # Replace the crooked base strip and splice with one straight continuous rail.
    if (27.43 <= low[0] <= high[0] <= 27.64 and -23.23 <= low[2] <= high[2] <= -20.95
            and 31.09 <= low[1] <= high[1] <= 32.25):
        return None
    return True


def _world_box(source, name, low, high, material):
    """Build trim in metres, then preserve its original-frame placement in the export."""
    origin = (4.16, 0.0, 4.096)
    low = tuple((value - offset) / .52 for value, offset in zip(low, origin))
    high = tuple((value - offset) / .52 for value, offset in zip(high, origin))
    add_box(source, name, low, high, material)


def _rail(source, name, start, end, floor):
    # Two rails and inset feet, matching the proportions of the bridge rail.
    rail_gauge = .043
    for rise in (.09, .54, 1.03):
        _world_box(source, name,
                   (min(start[0], end[0]) - rail_gauge, floor + rise - rail_gauge,
                    min(start[1], end[1]) - rail_gauge),
                   (max(start[0], end[0]) + rail_gauge, floor + rise + rail_gauge,
                    max(start[1], end[1]) + rail_gauge),
                   "Oxide | iron" if rise != 1.03 else "Oxide | rim")
    count = max(1, ceil(hypot(end[0] - start[0], end[1] - start[1]) / 1.22))
    for index in range(count + 1):
        alpha = index / count
        x, z = (first + alpha * (last - first) for first, last in zip(start, end))
        _world_box(source, name, (x - .048, floor, z - .048), (x + .048, floor + 1.055, z + .048),
                   "Oxide | armor")


def _west_access(source):
    name = "WestGalleryAccess"
    gallery = "Gallery 23.7 • suspended walkway"
    floor = 12.328

    def front_rail(piece):
        # The forward-facing rail is a separate run. Rebuild around the new opening.
        if (piece.low[1] >= 23.68 and -2.13 < piece.low[2] <= piece.high[2] < -1.99):
            return None
        return True

    _change(source, gallery, front_rail)
    _world_box(source, name, (-12.03, floor - .21, -1.94), (-10.76, floor, 3.57), "Oxide | armor")
    for start, end in [
        ((-12.00, -1.90), (-12.00, 3.07)),
        ((-10.79, -1.90), (-10.79, 3.07)),
        ((-22.14, 3.027), (-12.00, 3.027)),
        ((-10.79, 3.027), (-10.03, 3.027)),
    ]:
        _rail(source, name, start, end, floor)
    return name


def _lift_junction(source):
    name = "Elevated spine"
    floor = 16.203
    # Retain the wide standing lane alongside the face of the original shaft.
    _world_box(source, name, (9.99, floor - .175, -5.76), (15.82, floor, -5.00), "Oxide | armor")
    _rail(source, name, (18.49, -7.94), (18.49, -6.86), floor)
    _rail(source, name, (16.88, -7.94), (18.49, -7.94), floor)


def prepare_access(source, static):
    _change(source, "Bored transit • quay", _transit_slab)
    _change(source, "Wedge • inclined abutments", _transit_wedge)
    _change(source, "Operations • overhead and floor", _command_ceiling)
    _change(source, "Elevated spine", _spine_edge)
    static["WestGallery"].append(_west_access(source))
    _lift_junction(source)


def configure_access_collisions(collisions):
    collisions["CommandLiftShell"] = ["CommandLift"]
