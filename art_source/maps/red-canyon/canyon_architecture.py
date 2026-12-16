"""Approved Red Canyon map-mark changes, in original GLB coordinates."""

from canyon_mesh_edits import add_box, replace_components

REAR_SHELLS = ("M E D", "SKL   01", "B   01", "L   07", "H   08")
# Only the bottom service shutters go. Roof rails, glass, posts and strips
# above the lower opening remain in their exact authored locations.
LOWER_SHUTTERS = {
    "B   12 | facade": 18.45,
    "E   4 | facade": 18.45,
    "H   08 | facade": 15.15,
    "L   07 | facade": 18.45,
}
WEST_DRUM_FOOT = 23.70
WEST_DRUM_CAP = 44.35


def _is_east_service_stair(piece):
    return (50.30 <= piece.low[0] and piece.high[0] <= 53.75
            and -21.25 <= piece.low[2] and piece.high[2] <= -14.80)


def _fit_wall_depth(source, name, rear, transform_type):
    low, high = source.bounds([name])
    stretch = (high[2] - rear) / (high[2] - low[2])
    extension = transform_type((1.0, 1.0, stretch), (0.0, 0.0, high[2] * (1.0 - stretch)))
    source.set_primitives(name, replace_components(source, name, lambda _: extension))


def _extend_rear_shells(source, static, transform_type):
    rear_depth = -51.25
    for label in REAR_SHELLS:
        shell = label + " | shell"
        low, high = source.bounds([shell])
        _fit_wall_depth(source, shell, rear_depth, transform_type)
        # The new back of the building meets the retaining wall down to the
        # terrain. This leaves no walkable slit underneath the existing court.
        name = f"Rear abutment {label}"
        add_box(source, name, (low[0] + .42, -.36, rear_depth + .34),
                (high[0] - .42, low[1] + .16, low[2] + .75), "Oxide | shale")
        static["RearWall"].append(name)


def _lower_crown(source, transform_type):
    squash = transform_type((1.0, .50, 1.0), (0.0, WEST_DRUM_FOOT * .50, 0.0))
    plinth = transform_type((1.0, 1.0, 1.0), (0.0, (WEST_DRUM_FOOT - WEST_DRUM_CAP) * .50, 0.0))
    for section in ("drum", "galleries", "glazed gallery"):
        name = f"Crown 02 • {section}"
        def choose(piece):
            # Remove the protruding middle room and the circular separator.
            if section == "galleries" and 29.30 < piece.low[1] and piece.high[1] < 35.60:
                return None
            if (section == "drum" and 29.15 < piece.low[1] and piece.high[1] < 30.80
                    and piece.high[0] - piece.low[0] > 8.00):
                return None
            return squash
        source.set_primitives(name, replace_components(source, name, choose))
    name = "T3.03 | plinth"
    source.set_primitives(name, replace_components(source, name, lambda _: plinth))


def prepare_architecture(source, static, transform_type):
    name = "Apron • deck joints"
    source.set_primitives(name, replace_components(source, name,
                                                   lambda piece: None if _is_east_service_stair(piece) else True))

    for name, below in LOWER_SHUTTERS.items():
        source.set_primitives(name, replace_components(source, name,
                                                       lambda piece: True if piece.high[1] > below else None))

    name = "BunkerSeal"
    source.set_primitives(name, replace_components(source, name, lambda piece:
                          True if piece.materials.issubset({"Oxide | shale", "Oxide | stone"}) else None))
    # Keep the existing damageable bunker section and replace the appearance
    # of doors with a continuous panel between the original concrete jambs.
    add_box(source, name, (6.70, 13.50, -23.65), (17.10, 20.60, -22.74), "Oxide | shale")

    # Stand beside the field hospital without running into the service shed.
    # Preserve the courtyard facade and the tower's roof/support datum.
    _fit_wall_depth(source, "E   4 | shell", -9.0, transform_type)
    _extend_rear_shells(source, static, transform_type)
    _lower_crown(source, transform_type)
