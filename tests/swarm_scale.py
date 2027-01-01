"""Stage 7. Use a fresh project-local output directory for each build.

python3.13 -B tests/swarm_scale.py --label low --cases ground air --repeat 3
python3.13 -B tests/swarm_scale.py --label low --cases mixed heavy --sizes 1500 3000 --keys 71 83
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

import release_probe as probe
from swarm_match import inputs, verify
from swarm_battle import APP, run

ROOT = probe.ROOT
BASE = ROOT / ".tools/tmp/swarm7"
SIZES = [500, 1000, 1500, 2000, 2500, 3000]


def instrument(project):
    # The release harness runs the real loading scene for isolated trials.
    driver = project / "drive.gd"
    driver.write_text(driver.read_text().replace("var driver:", """if "--swarm-battle" in OS.get_cmdline_user_args() or "--swarm-march" in OS.get_cmdline_user_args():
		add_child(load("res://scenes/loading.tscn").instantiate())
		return
	var driver:"""))


def validate(row, low, log):
    if not low:
        raise ValueError(f"Expected Low in stage 7: {log}")
    validate_combat(row, low, log)


def validate_combat(row, low, log):
    display = dict(aa=0 if low else 6, internal="(1892, 792)" if low else "(3440, 1440)",
                   upscale=int(low), viewport="(3440, 1440)")
    n = row["count"]
    if not (row["release"] and row["full_native"] and not row["cap"] and not row["vsync"]
            and row["driver"] == "metal" and row["renderer"] == "forward_plus"
            and row["display"] == display
            and row["native_us"]["steps"] == row["steps"] == 960 and abs(row["seconds"] - 16) <= .2
            and row["maintained"] and len(row["roster"]) == 12 and sum(row["roster"]) == n
            and [s["step"] for s in row["samples"]] == [0, 240, 480, 720, 960]):
        raise ValueError(f"Display, clock or roster: {log}")
    for s in row["samples"]:
        if (s["pool"] != n or s["composition"] != row["roster"] or s["killed"] != s["reserves"]
                or s["killed"] != s["awards"] + s.get("unawarded", 0)
                or s["detailed"] or s["actors"] or s["areas"] or s["bodies"] or s.get("loss")
                or s.get("flight", {}).get("player_dives", 0) > 3):
            raise ValueError(f"Lifecycle: {log} at {s['step']}")
    if not row["samples"][-1]["gun_hits"] or not row["samples"][-1]["gun_kills"]:
        raise ValueError(f"No combat: {log}")


def field(pack, case, label, n, key, trace):
    probe.run(pack, case, label, 16, field_seed=key, extra_args=["--native-swarm", "--battle-low", "--trial-size", str(n)], trace=trace)
    base = probe.OUT / (label + "-" + case)
    data = json.loads(Path(str(base) + "-field.json").read_text())
    verify(base, case == "mixed", key, 16, low=True, trace=trace)
    if len(data["releases"]) != n or data["meta"]["wave_size"] != n:
        raise ValueError(f"Incorrect wave size: {base}")


def scene(exe, path, case, n, key):
    path.mkdir()
    flags = ["--swarm-march", "--march-low"] if case in ("pure", "march") else [
        "--swarm-battle", "--battle-low", "--air-mixed", "--battle-shot", "--key", str(key)]
    if case in ("above", "far", "near"):
        flags.append("--trial-" + case)
    elif case == "close":
        flags.append("--battle-close")
    opt = ["--headless", "--fixed-fps", "60"] if case == "pure" else []
    if "--battle-shot" in flags:
        opt = ["--fixed-fps", "60"]
    with (path / "scene.log").open("w") as log:
        subprocess.run([exe, *opt, "--log-file", path / "scene.engine", "--", "--automated",
                        *flags, "--trial-size", str(n)], env=dict(os.environ, ASTER_MARCH_DIR=str(path)),
                       stdout=log, stderr=subprocess.STDOUT, check=True, timeout=160)
    text = (path / "scene.log").read_text()
    if any(tag in text for tag in ("ERROR:", "WARNING:", "leaked", "still in use at exit")):
        raise RuntimeError(path)
    if "--battle-shot" in flags:
        if not (path / "battle.png").is_file():
            raise RuntimeError(path)
        return
    row = json.loads(text.split("MARCH RESULT ")[1].splitlines()[0])
    if not (row["release"] and row["steps"] == 960 and row["low"] and row["mode"] == "new"
            and row["samples"] and all(s["count"] == n for s in row["samples"])
            and (opt or row["driver"] == "metal" and not row["vsync"]
                 and row["display"] == dict(aa=0, internal="(1892, 792)", upscale=1, viewport="(3440, 1440)"))
            and (opt or not row["focus_losses"] and abs(row["seconds"] - 16) <= .2)):
        raise ValueError(path)
    (path / "result.json").write_text(json.dumps(row))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--label", required=True)
    parser.add_argument("--cases", nargs="+", choices="ground air mixed heavy pure march eye above far near close".split(), required=True)
    parser.add_argument("--repeat", type=int, default=1)
    parser.add_argument("--start", type=int, default=0, help="First repetition for a resumed series")
    parser.add_argument("--keys", nargs="+", type=int, default=[71])
    parser.add_argument("--sizes", nargs="+", type=int, default=SIZES)
    parser.add_argument("--trace", action="store_true")
    parser.add_argument("--pack", action="store_true", help="Use the local instrumented export for all cases")
    o = parser.parse_args()
    if o.repeat < 1 or o.start < 0:
        parser.error("Choose at least one repetition")
    if o.trace and set(o.cases) - {"ground", "air", "mixed", "heavy"}:
        parser.error("Metal trace is available for combat only")
    if not o.label.replace("-", "").isalnum() or any(n < 10 or n > 3000 or n % 10 for n in o.sizes):
        parser.error("Choose a local label and sizes in steps of ten")
    probe.OUT = BASE / o.label
    probe.OUT.mkdir(parents=True, exist_ok=True)
    pack = probe.OUT / "pack"
    if o.pack or set(o.cases) & {"mixed", "heavy"}:
        signature = inputs() + hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
        stamp = pack / "inputs.txt"
        if not pack.exists():
            probe.build(pack, instrument)
            stamp.write_text(signature)
        elif not stamp.exists() or stamp.read_text() != signature:
            parser.error("Build inputs changed. Choose a fresh --label.")
    exe = next((pack / "Measure.app/Contents/MacOS").iterdir()) if o.pack else APP
    errors = []
    for i in range(o.start, o.start + o.repeat):
        for key in o.keys:
            for n in o.sizes[::(-1 if i % 2 else 1)]:
                for case in o.cases:
                    label = f"{case}{n}k{key}r{i}" + ("T" if o.trace else "")
                    path = probe.OUT / label
                    print(label, flush=True)
                    try:
                        if path.exists() or (probe.OUT / f"{label}-{case}.log").exists():
                            raise FileExistsError(f"Choose a fresh --label or --start for {label}")
                        if case in ("mixed", "heavy"):
                            field(pack, case, label, n, key, o.trace)
                        elif case in ("air", "ground"):
                            extra = ["--air-steady" if case == "air" else "--ground-horde", "--trial-size", str(n), "--key", str(key)]
                            row = run(path, "load", o.trace, exe, low=True, extra=extra, validate=validate)
                            if not row or row["count"] != n or row["key"] != key or bool(row["roster"][1]) != (case == "air"):
                                raise ValueError("Invalid trial " + label)
                        else:
                            scene(exe, path, case, n, key)
                    except (ValueError, RuntimeError, OSError, subprocess.SubprocessError, IndexError, KeyError) as error:
                        errors.append(label)
                        print("FAILED", error, flush=True)
    if errors:
        raise SystemExit(str(errors))


if __name__ == "__main__":
    main()
