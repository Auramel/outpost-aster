"""Run the HQ-14 battle windows on the production swarm with identical drivers."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import time
import release_probe as probe
from swarm_battle import wait_for_idle


def inputs():
    # A follow-up profile may reuse the same pack, but never measurements
    # from a previous native build, harness, imported model or script.
    root = probe.ROOT
    digest = hashlib.sha256()
    for name in ("default_bus_layout.tres", "project.godot", "export_presets.cfg",
                 "tests/horde_field.gd", "tests/perimeter_fixture.gd", "tests/probe_progress.gd",
                 "tests/release_probe.py", "tests/swarm_match.py", "native/bin/libaster.template_release.dylib",
                 "scripts", "scenes", "assets"):
        item = root / name
        for path in sorted(item.rglob("*")) if item.is_dir() else [item]:
            if path.is_file():
                stat = path.stat()
                digest.update(f"{path.relative_to(root)}:{stat.st_size}:{stat.st_mtime_ns}\n".encode())
    return digest.hexdigest()


def roster(base, data, mixed):
    records = data["releases"]
    kinds = Counter(r["kind"] for r in records)
    n = data["meta"].get("wave_size", 1500)
    air = (n + 1) // 3 if mixed else 0
    # Positive half ties round up. Reconstruct the ticket counts independently.
    a, b, c = ((air * x + 50) // 100 for x in (52, 82, 94))
    walkers = n - air - (c - b)
    expected = Counter({k:(walkers * x + 500) // 1000 for k, x in
                        dict(SHOOTER=175, RAM=80, TANK=21, CATAPULT=23, STORMCALLER=12).items()})
    expected["GROUND"] = n - air - sum(expected.values())
    expected.update(FLYER=a, KAMIKAZE=b-a, TRANSPORTER=c-b, THUNDERWING=air-c)
    if kinds != expected or len(records) != n or len({r["id"] for r in records}) != n:
        raise RuntimeError("Incorrect roster " + str(base))
    final = data["samples"][-1]
    if not (sum(final["issued"]) == n and final["flight"]["launches"] == air
            and final["active_total"] + final["losses_total"] == n + int(not mixed)
            and final["unawarded"] + final["kills"] == final["losses_total"]
            and sum(data["losses"]) == sum("death" in r for r in records)):
        raise RuntimeError("Account mismatch " + str(base))


def verify(base, mixed, key, seconds, low=False, trace=False):
    data = json.loads(base.with_name(base.name + "-field.json").read_text())
    run = json.loads(base.with_suffix(".json").read_text())
    log = base.with_suffix(".log").read_text()
    window = data["native"]["window"]
    roster(base, data, mixed)
    if not (data["meta"]["key"] == key and not data["errors"] and not run["status"]
            and data["native"]["driver"] == "metal" and data["native"]["renderer"] == "forward_plus"
            and window["focused"] and window["display"]["valid"] and window["display"]["aa"] == (0 if low else 6)
            and window["display"]["internal"] == ([1892, 792] if low else [3440, 1440])
            and abs(run["external_seconds"] - window["seconds"]) < .1
            and window["ticks"] == window["swarm_us"]["steps"] == seconds * 60
            and abs(window["sim_s"] - seconds) < .001 and bool(run.get("metal")) == trace
            and len(window["advance_us"]) == 5 and sum(window["advance_us"]) > 0
            and window["complete"] and window["shots"] and window["spacing"]["queries"]
            and window["spacing"]["visits"] and not any(tag in log for tag in
                ["ERROR:", "WARNING:", "ObjectDB instances leaked", "still in use at exit"])):
        raise RuntimeError(base)
    print(base.name, data["peak"], data["losses"], window["fps"], window["low_1pct"],
          window["seconds"], run.get("external_seconds"), "realtime", window["realtime"],
          "max lag", window["max_lag_s"], "Metal ms", run.get("metal", {}).get("gpu_ms"), flush=True)
    if not trace and (not window["realtime"] or abs(run["external_seconds"] - seconds) > .2):
        raise RuntimeError("Outside game clock tolerance: " + str(base))


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("--out", type=Path)
    cli.add_argument("--trace", action="store_true", help="Separate Metal System Trace run")
    cli.add_argument("--low", action="store_true")
    cli.add_argument("--cases", nargs="+", choices=("mixed", "heavy"), default=["mixed", "heavy"])
    cli.add_argument("--keys", nargs="+", type=int, default=[71, 83])
    cli.add_argument("--seconds", type=int, default=16)
    cli.add_argument("--label", default="field")
    options = cli.parse_args()
    root = probe.ROOT / ".tools/tmp/swarm6"
    probe.OUT = (options.out or root / time.strftime("%Y%m%d-%H%M%S")).resolve()
    if not probe.OUT.is_relative_to(probe.ROOT / ".tools/tmp") or not options.label.isalnum():
        cli.error("Use a subdirectory of .tools/tmp and an alphanumeric label")
    probe.OUT.mkdir(parents=True, exist_ok=True)
    pack = probe.OUT / "measure"
    stamp = pack / "inputs.txt"
    version = inputs()
    if not (pack / "Measure.app").is_dir():
        probe.build(pack)
        if inputs() != version:
            raise RuntimeError("Project changed during export. Use a fresh --out directory.")
        stamp.write_text(version)
    elif not stamp.exists() or stamp.read_text() != version:
        raise RuntimeError("Inputs changed. Use a fresh --out directory.")
    for i, key in enumerate(options.keys):
        for case in options.cases[::(-1 if i % 2 else 1)]:
            label = f"{options.label}{key}" + ("L" if options.low else "") + ("T" if options.trace else "")
            base = probe.OUT / (label + "-" + case)
            if not base.with_suffix(".log").exists():
                wait_for_idle()
                args = ["--native-swarm"] + (["--battle-low"] if options.low else [])
                probe.run(pack, case, label, options.seconds, field_seed=key, extra_args=args, trace=options.trace)
            verify(base, case == "mixed", key, options.seconds, options.low, options.trace)
