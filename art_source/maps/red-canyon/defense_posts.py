"""Build the three extra AA mounts and a shared outwork riser from R4 hardware."""
import json
from pathlib import Path

from canyon_mesh_edits import components, replace_components
from fortress_decks import retain, write_assets
from canyon_segments import IDENTITY, SegmentWriter, Source, Transform


def clear_old_sockets(directory):
    # In R4 each of the six sections had one flush socket. The nine raised
    # bearings now follow the section that supports them during a breach.
    changed = {}
    for key, triangles in (("sections", 956), ("collision", 188)):
        asset = Source(directory / f"fortress_{key}.glb")
        for index in range(1, 7):
            name = f"Outwork{index:02d}"
            def socket(p):
                return abs(p.low[1] - 2.434) < .001 and abs(p.high[1] - 2.456) < .001
            inserts = [p for p in components(asset, name) if socket(p)]
            if not inserts:
                continue
            if len(inserts) != 1 or sum(map(len, inserts[0].faces.values())) != triangles * 3:
                raise ValueError(f"Unexpected insert in {name}")
            retain(asset, name, lambda p: not socket(p))
            changed[key] = asset
        # The outer edge of the low firing port clipped both T-1/07
        # trajectories on the near approach. Keep the operator lip intact.
        name = "MainWall03"
        port = [p for p in components(asset, name) if abs(p.center[0] + 9.612) < .002
                and abs(p.center[2] - 10.552) < .002 and p.low[1] > 7.01 and p.high[1] < 7.29]
        if len(port) != 2:
            raise ValueError(f"Unexpected firing port in {name}")
        if max(p.high[1] for p in port) > 7.28:
            def lower(p):
                if p not in port:
                    return True
                if p.low[1] > 7.2:
                    return Transform((1,1,1), (0,-.045,0))
                scale = 1 - .045 / (p.high[1] - p.low[1])
                return Transform((1,scale,1), (0,p.low[1] * (1-scale),0))
            asset.set_primitives(name, replace_components(asset, name, lower))
            changed[key] = asset
    write_assets(changed, directory)


def export(directory):
    source = Source(directory / "fortress_static.glb")
    writer = SegmentWriter(source)
    sites = {item["id"]: item for item in json.loads((directory / "Positions.json").read_text())}

    def part(key, block, select, center, top, bottom, height, width, offset=0.):
        x, _, z = center
        stretch = height / (top - bottom)
        local = Transform((width, stretch, width), (-x * width, -top * stretch + offset, -z * width))
        def pick(piece):
            px, _, pz = piece.center
            if abs(px - x) < 3.7 and abs(pz - z) < 3.7 and select(piece):
                return local
        source.add_primitives(key, list(replace_components(source, block, pick)))
        if not source.primitives(key):
            raise ValueError(key)
        return key, IDENTITY

    # Keep the contact plate at its original diameter, irrespective of tower height.
    donor = sites["DRAGONFLY_06"]["godot_m"]
    socket = part("Bearing", "DeckSockets", lambda p: True, donor, donor[1], 22.48, .022, 1.)
    for number in (7, 8, 9):
        name = f"DRAGONFLY_{number:02d}"
        site = sites[name]
        short = number == 9
        height = site["godot_m"][1] - site["foundation_m"]
        width = site["tower_scale"]
        # Keep a single cabin at its natural proportions. Scale only the
        # continuous fluted shaft, leaving out the intermediate lookout.
        cap_height = height if short else 3.21 * width
        def cabin(p):
            return p.low[1] >= 19.291 and p.high[1] < donor[1] + .4
        cap = part(name + "Cabin", "TowersEast", cabin, donor, donor[1], 19.292, cap_height, width)
        pieces = [cap, socket]
        if not short:
            def shaft(p):
                return (12.625 <= p.low[1] < 13.4 and
                        (p.high[1] >= 19.3 or p.high[1] < 13.17))
            pieces.append(part(name + "Shaft", "TowersEast", shaft, donor, 19.292, 12.626,
                               height - cap_height, width, -cap_height))
        writer.mesh(name, pieces)

    # The uncut parapet between the original embrasures needs a raised bearing.
    plate = part("Pad", "DeckSockets", lambda p: True, donor, donor[1], 22.48, .022, .76)
    def collar(p):
        return p.low[1] > 21.7 and p.high[1] <= 22.491 and p.high[0] - p.low[0] > 4.
    base = part("Collar", "TowersEast", collar, donor, donor[1], 21.744, .46, .38)
    writer.mesh("OutworkBearing", [base, plate])
    writer.write(directory / "defense_posts.glb")


if __name__ == "__main__":
    directory = Path(__file__).resolve().parents[3] / "assets/art/models/red_canyon"
    clear_old_sockets(directory)
    export(directory)
