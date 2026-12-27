"""Install the HQ-11 physical-world observer in a private A copy only."""
import hashlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[2]
BASE = PROJECT / ".tools/tmp/hq11/world"
ROOT = BASE / "source"


def inject(text, anchor, update):
    if text.count(anchor) != 1:
        raise ValueError(f"Expected one anchor {anchor!r}")
    return text.replace(anchor, update)


def install():
    if ROOT.resolve() != ROOT or ROOT.samefile(PROJECT):
        raise SystemExit("Require the isolated HQ-11 source copy")
    names = ("scripts/bug.gd", "scripts/assault.gd", "scripts/special_bug.gd",
             "scripts/anubis_ground.gd", "scripts/structure.gd", "tests/horde_field.gd")
    sources = {}
    for name in names:
        original, dest = PROJECT / name, ROOT / name
        if dest.resolve() != dest or dest.samefile(original):
            raise SystemExit("Linked source file " + name)
        sources[name] = original.read_text()
        if dest.read_text() != sources[name] and not dest.read_text().startswith("# HQ11 world copy\n"):
            raise SystemExit("Not a clean A copy " + name)
    for name in ("project.godot", "scripts/red_canyon.gd", "native/src/ground_spacing.cpp"):
        if (PROJECT / name).read_bytes() != (ROOT / name).read_bytes():
            raise SystemExit("A mismatch " + name)
    bug, assault, tank, burrow, structure, field = names
    src = inject(sources[bug], "var _look := Node3D.new()", """# The hooks are dormant outside a short recording. No result feeds movement.
static var hq_world
class ObservedLook extends Node3D:
	func _notification(what: int) -> void:
		if what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED and AsterBug.hq_world != null:
			AsterBug.hq_world._hq_change(get_parent(), 1, transform)

var _look: Node3D = ObservedLook.new()""")
    anchor = 'var state: StringName = &"front"'
    src = inject(src, anchor, anchor + """:
	set(value):
		state = value
		if hq_world != null:
			hq_world._hq_metadata(self)""")
    src = inject(src, "set_notify_local_transform(false)", "set_notify_local_transform(hq_world != null)")
    anchor = "if what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED:\n"
    src = inject(src, anchor, anchor + "\t\tif hq_world != null:\n\t\t\thq_world._hq_change(self, 0, transform)\n")
    anchor = "func _physics_process(delta: float) -> void:\n"
    src = inject(src, anchor, anchor + """	if hq_world != null:
		hq_world._hq_writer = get_instance_id()
	_hq_live_step(delta)
	if hq_world != null:
		hq_world._hq_writer = 0

func _hq_live_step(delta: float) -> void:
""")
    anchor = "\t_on_death()\n"
    sources[bug] = inject(src, anchor, anchor + """	if hq_world != null:
		hq_world._hq_metadata(self)
		hq_world._hq_metadata.call_deferred(self)
""")
    for name, anchor, extra in (
        (assault, "bug.setup(_game, kind, formation_offset)",
         "\n\tif AsterBug.hq_world != null:\n\t\tAsterBug.hq_world._hq_join(bug, true)"),
        (tank, "_tank_body.position = Vector3(0.0, collider.radius + 0.02, 0.04)",
         "\n\tif hq_world != null:\n\t\thq_world._hq_metadata(self)"),
        (burrow, "_direct_area.collision_layer = 0", "\n\t\tif hq_world != null:\n\t\t\thq_world._hq_metadata(self)"),
        (burrow, "_direct_area.collision_layer = AsterArt.BUG_ORGAN", "\n\t\tif hq_world != null:\n\t\t\thq_world._hq_metadata(self)"),
        (structure, "_solid.collision_layer = layer",
         "\n\t\tif AsterBug.hq_world != null:\n\t\t\tAsterBug.hq_world._hq_geometry(_solid)"),
        (field, "\t\tstep += 1\n\t\tvar now := Time.get_ticks_usec()",
         "\n\t\t_hq_tick()"),
        (field, "\tstarted = Time.get_ticks_usec()",
         "\n\t_hq_setup()"),
        (field, "\t\t\tbreak\n\tif samples.is_empty() or samples[-1].step != step:",
         "\n\t\tif _hq_windows.size() != (1 if _hq_check else 3):\n\t\t\terrors.append(\"missing HQ11 trace\")"),
    ):
        sources[name] = inject(sources[name], anchor, anchor + extra)
    common = (HERE / "common.inc").read_text()
    sources[field] += "\n" + common + (HERE / "record.inc").read_text()
    if (HERE / "replay.inc").exists():
        sources["tests/hq11_replay.gd"] = "extends SceneTree\n" + common + (HERE / "replay.inc").read_text()
    for name, src in sources.items():
        dest = ROOT / name
        if dest.resolve() != dest or dest.exists() and dest.stat().st_nlink != 1:
            raise SystemExit("Unsafe isolated path " + name)
        rendered = "# HQ11 world copy\n" + src
        if not dest.exists() or dest.read_text() != rendered:
            dest.write_text(rendered)
        print(name, hashlib.sha256(dest.read_bytes()).hexdigest())


if __name__ == "__main__":
    install()
