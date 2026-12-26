#!/usr/bin/env python3
"""Install observers in a fresh diagnostic copy and run a fixed 60 Hz siege.

Run tests/hq10/prepare.py first. Use the script in .tools/tmp/<task>/siege.
From that folder, after cloning B/source as DB, run the following commands.

    python3.13 -B siege.py install DB B
    python3.13 -B siege.py run DB shadow control1 heavy mixed --keys 71 83
    python3.13 -B siege.py run DB fast candidate1 heavy mixed --keys 71 83

The shadow uses reference movement. Use release_probe.py for frame timings.
"""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess

HERE = Path(__file__).resolve().parent
HQ = HERE.parent
ROOT = HQ.parents[2]
if HERE.name != "siege" or HQ.parent != ROOT / ".tools/tmp" or not (ROOT / "project.godot").is_file():
    raise SystemExit("Copy tests/hq10/siege to .tools/tmp/<task>/siege before running this fixture.")

FILES = ("scripts/bug.gd", "scripts/special_bug.gd", "scripts/special_flyer.gd",
         "scripts/game.gd", "scripts/structure.gd", "tests/horde_field.gd")
MANIFEST = "hq10-observer.json"


def splice(text, anchor, updated):
    count = text.count(anchor)
    if count != 1:
        raise ValueError(f"{count} matches for {anchor!r}")
    return text.replace(anchor, updated)


def observe(sources):
    bug, tank, carrier, game, wall, field = [sources[k] for k in FILES]
    anchor = "\thitbox.position.y = 0.58\n"
    bug = splice(bug, anchor, anchor + "\t_siege_offset = hitbox.position\n")
    # Get a single owner and start/end pair around actual movement. The
    # scripts retain all early exits, windup cancellation and state switches.
    anchor = "\t_move(delta)\n\tif not _attack_contact:"
    bug = splice(bug, anchor, """\tvar siege_origin := global_position
\tvar siege_state := state
\tif kind == Kind.GROUND:
\t\t_siege_start(siege_origin)
\t_move(delta)
\tif not _attack_contact:""")
    anchor = "\t_update_pose(delta)\n\nfunc is_ground_target"
    bug = splice(bug, anchor, """\t_update_pose(delta)
\tif kind == Kind.GROUND:
\t\t_siege_finish_step(siege_origin, siege_state, delta)

func is_ground_target""")
    anchor = "\tmotion_goal = point\n"
    bug = splice(bug, anchor, """\tif kind == Kind.GROUND:
\t\t_siege_steps += 1
\t\tif _siege_walk_target != Vector3.INF:
\t\t\t_siege_flag("duplicate_walk", global_position)
\t\tif not point.is_finite():
\t\t\t_siege_flag("invalid_walk_target", global_position)
\t\t_siege_walk_target = point
""" + anchor)
    anchor = "\t\twall = _choose_wall()\n"
    bug = splice(bug, anchor, anchor + """\t\tif kind == Kind.GROUND and not is_instance_valid(wall):
\t\t\t_siege_flag("lost_front_target", global_position)
""")
    anchor = "\tglobal_position = point + Vector3.UP * 0.035"
    bug = splice(bug, anchor, "\t_siege_ramp = true\n" + anchor)
    # Both original and B use this call for landing and the complex route.
    pattern = r"^(\t+)move_and_slide\(\)$"
    bug, n = re.subn(pattern, r"\1_siege_slide = true\n\1move_and_slide()", bug, flags=re.MULTILINE)
    if n != 3:
        raise ValueError(f"review move_and_slide sites: {n}")
    anchor = "\t_attack_target = target_node\n"
    bug = splice(bug, anchor, anchor + "\t_siege_windup_id = target_node.get_instance_id()\n")
    anchor = "\t\ttarget_node.damage(power, _balance.melee_penetration)\n"
    bug = splice(bug, anchor, """\t\tvar siege_hp: float = target_node.get("hp")
\t\tvar siege_tick := Engine.get_physics_frames()
\t\tvar siege_period := maxf(_balance.bug_attack_period, WINDUP_TIME + STRIKE_TIME)
\t\tif _siege_windup_id != target_node.get_instance_id() or (siege_tick - _siege_strike_tick) < floori(siege_period * 60.):
\t\t\t_siege_flag("duplicate_or_unarmed_strike", global_position)
\t\t_siege_windup_id = 0
\t\t_siege_strike_tick = siege_tick
""" + anchor + """\t\tget_tree().call("_siege_hit", self, target_node, siege_hp, power)
""")
    anchor = "\thp = maxf(0.0, hp - dealt)\n"
    bug = splice(bug, anchor, "\tvar siege_before := hp\n" + anchor + """\t_siege_damage_calls += 1
\tif hp != maxf(0., siege_before - AsterDamage.after_armor(amount, _zone_armor[zone], penetration)):
\t\t_siege_flag("bug_hp_mismatch", global_position)
""")
    bug += (HERE / "bug.gd.inc").read_text() + "\n"
    anchor = "\t\tother.move_and_collide(side * Roles.PUSH_SPEED * Roles.PUSH_PERIOD)\n"
    tank = splice(tank, anchor, "\t\tvar siege_before := other.global_position\n" + anchor
                  + "\t\tother._siege_external_step(siege_before, false)\n")
    anchor = "\t\t_passenger.global_position = global_position + Vector3.DOWN * 1.43 + global_basis.z * 0.05\n"
    carrier = splice(carrier, anchor, "\t\tvar siege_before := _passenger.global_position\n" + anchor
                     + "\t\t_passenger._siege_external_step(siege_before, true)\n")
    anchor = "\tcombat_points += last_kill_income\n"
    game = splice(game, anchor, anchor + '\tget_tree().call("_siege_award", last_kill_income)\n')
    for line, repaired in (
        ("hp = maxf(0.0, hp - AsterDamage.after_armor(amount, armor, penetration))", "false"),
        ("hp = minf(max_hp, hp + amount)", "true"),
    ):
        anchor = "\t" + line + "\n"
        wall = splice(wall, anchor, "\tvar siege_hp := hp\n" + anchor
                      + f'\tget_tree().call("_siege_wall_health", self, siege_hp, {repaired})\n')
    anchor = "\t\t_set_blocking(true)\n\t\t_refresh()\n\treturn false"
    wall = splice(wall, anchor, '\t\t_set_blocking(true)\n\t\tget_tree().call("_siege_restored", self)\n'
                  '\t\t_refresh()\n\treturn false')
    # Reuse the stock per-tick service observer for fixed-fps too.
    start = field.index("\tif is_instance_valid(_faulted)")
    end = field.index("\nfunc _native_state()", start)
    field = field[:start] + "\t_siege_service()\n\nfunc _siege_service() -> void:\n" + field[start:]
    for marker in ("_faulted = gun", "_stranded = drone"):
        anchor = "if _native:\n" + "\t" * (6 if "gun" in marker else 5) + marker
        field = splice(field, anchor, anchor.replace("if _native:", "if _native or _siege_ready:"))
    anchor = "\tvar prev := started\n"
    field = splice(field, anchor, "\t_siege_begin()\n" + anchor)
    anchor = "\t\t_drive()\n\t\t_transition()\n"
    field = splice(field, anchor, anchor + "\t\t_siege_service()\n\t\t_siege_tick()\n")
    anchor = '"width":width.y-width.x if width.is_finite() else 0., "base":_garrison(),'
    field = splice(field, anchor, anchor + ' "siege":_siege_balance(),')
    anchor = '\tvar data := {"reason":game.loss_reason,'
    field = splice(field, anchor, '\t_siege_finish()\n\tvar data := {"siege":_siege, "reason":game.loss_reason,')
    anchor = '\tvar id := bug.get_instance_id()\n\tif seen.has(id):'
    field = splice(field, anchor, '\tif bug.kind == Kind.GROUND:\n\t\tbug._siege_last = bug.global_position\n' + anchor)
    field += (HERE / "field.gd.inc").read_text() + "\n"
    return dict(zip(FILES, (bug, tank, carrier, game, wall, field), strict=True))


def token(value):
    if not re.fullmatch(r"[A-Za-z0-9_-]+", value):
        raise argparse.ArgumentTypeError(value)
    return value


def project(name):
    p = HERE / token(name)
    if p.resolve() != p or not (p / "project.godot").is_file() or (p / ".git").exists():
        raise ValueError(f"expected a separate copy under {HERE}")
    return p


def read_files(p):
    return {f: (p / f).read_text() for f in FILES}


def digests(values):
    return {k: hashlib.sha256(v.encode()).hexdigest() for k, v in values.items()}


def install(project_name, edition):
    p = project(project_name)
    baseline = HQ / edition / "source"
    source = read_files(p)
    if source != read_files(baseline) or (p / MANIFEST).exists():
        raise ValueError("use a fresh diagnostic copy matching the named source")
    for f in FILES:
        path = p / f
        if path.resolve() != path or path.stat().st_nlink != 1:
            raise ValueError(f"unsafe link: {path}")
    patched = observe(source)
    for f, text in patched.items():
        (p / f).write_text(text)
    with (p / MANIFEST).open("x") as output:
        json.dump({"source": edition, "before": digests(source), "after": digests(patched)}, output, indent=2)
    print("Installed", p)


def run(project_name, mode, label, case, key):
    p = project(project_name)
    manifest = json.loads((p / MANIFEST).read_text())
    if manifest["after"] != digests(read_files(p)):
        raise ValueError("instrumented files changed")
    if mode != "ref" and manifest["source"] != "B":
        raise ValueError("shadow and fast need a B copy")
    # The native capture validates the inner /.tools/tmp/hq10/ component.
    base = p / ".tools/tmp/hq10/siege" / f"{label}-{case}-{key}"
    if base.resolve() != base or not base.is_relative_to(p):
        raise ValueError("unsafe log directory")
    base.parent.mkdir(parents=True, exist_ok=True)
    if list(base.parent.glob(base.name + ".*")):
        raise FileExistsError(base)
    env = os.environ.copy()
    env["TMPDIR"] = str(base.parent)
    godot = env.get("GODOT", str(ROOT / ".tools/Godot.app/Contents/MacOS/Godot"))
    storm = case == "heavy"
    command = [
        godot, "--headless", "--path", str(p), "--fixed-fps", "60", "--audio-driver", "Dummy",
        "--log-file", str(base) + ".log", "--script", "res://tests/horde_field.gd", "--",
        "--automated", "--mode", "storm" if storm else "mixed", "--defense", "heavy" if storm else "full",
        "--limit", "1500", "--seconds", "206", "--sample", "2", "--key", str(key),
        "--out", str(base) + ".json",
    ]
    if storm:
        command += ["--breach"]
    if mode != "ref":
        command += ["--hq10-" + mode, "--hq10-out", str(base)]
    print("Behavior", base, flush=True)
    with base.with_suffix(".command.json").open("x") as output:
        json.dump(command, output, ensure_ascii=False, indent=2)
    with base.with_suffix(".stdout").open("x") as log:
        proc = subprocess.run(command, env=env, cwd=p, stdout=log, stderr=subprocess.STDOUT)
    log = base.with_suffix(".stdout").read_text(errors="replace")
    if "SCRIPT ERROR:" in log or not base.with_suffix(".json").is_file():
        raise RuntimeError(f"Godot failed, see {base}.stdout")
    data = json.loads(base.with_suffix(".json").read_text())
    siege = data["siege"]
    summary = {
        "path": str(base.with_suffix(".json")), "issued": data["issued"], "lost": data["lost"],
        "errors": data["errors"], "steps": data["steps"], "final": siege["final"],
        "issues": siege["issues"], "examples": siege["examples"],
    }
    print(json.dumps(summary, ensure_ascii=False), flush=True)
    if proc.returncode or data["errors"] or data["issued"] != ([1500, 0] if storm else [1000, 500]):
        raise RuntimeError(f"Review {base}.json")
    if mode == "shadow" and not base.with_suffix(".steps").stat().st_size:
        raise RuntimeError(f"No shadow capture at {base}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("check", help="in-memory anchor check only, no game or file writes")
    entry = commands.add_parser("install")
    entry.add_argument("copy", type=token)
    entry.add_argument("source", choices=("A", "B"))
    entry = commands.add_parser("run")
    entry.add_argument("copy", type=token)
    entry.add_argument("mode", choices=("ref", "shadow", "fast"))
    entry.add_argument("label", type=token)
    entry.add_argument("cases", nargs="+", choices=("mixed", "heavy"))
    entry.add_argument("--keys", type=int, nargs="+", choices=(71, 83), default=(71, 83))
    args = parser.parse_args()
    if args.action == "check":
        for variant in ("A", "B"):
            files = observe(read_files(HQ / variant / "source"))
            print(variant, "observer splice OK", len(files))
    elif args.action == "install":
        install(args.copy, args.source)
    else:
        lock_path = HQ / "tmp/measurement.lock"
        if lock_path.resolve() != lock_path:
            raise ValueError(f"unsafe lock path: {lock_path}")
        lock_path.parent.mkdir(exist_ok=True)
        with lock_path.open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            for key in args.keys:
                for case in args.cases:
                    run(args.copy, args.mode, args.label, case, key)


if __name__ == "__main__":
    main()
