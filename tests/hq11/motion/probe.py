"""One private release, no movement alternative exposed to the game."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[2]
HQ = PROJECT / ".tools/tmp/hq11"
BASE = HQ / "motion"
SOURCE = HQ / "A/source"
sys.path.insert(0, str(PROJECT / "tests"))

import release_probe
from audit import audit


def once(text, key, new):
    if text.count(key) != 1:
        raise ValueError(f"review A anchor {key!r}")
    return text.replace(key, new)


def instrument_text(red, field):
    marker = "\t\tif not body.test_move(from, DOWN, _contact, body.safe_margin):"
    updated = """		var found := _motion(body, from, at, up) if _running else body.test_move(from, DOWN, _contact, body.safe_margin)
		if not found:"""
    red = once(red, marker, updated)
    insert = "\tfunc support(body:"
    red = once(red, insert, (HERE / "motion.inc").read_text() + "\n" + insert)
    begin = '\t_clock_edge("start")'
    end = '\t_native_result.frames = rows'
    field = once(field, begin, """	var probe := game.get_meta(AsterRedCanyon.SAND_STEP) as AsterRedCanyon.SandStep
	probe.hq_start()
	get_tree().physics_frame.connect(probe.hq_tick)
""" + begin)
    field = once(field, end, end + """
	get_tree().physics_frame.disconnect(probe.hq_tick)
	probe.hq_end(result, "heavy" if mode == "storm" else "mixed", key)""")
    return red, field


def instrument(project):
    if project.resolve() != BASE / "bench/probe":
        raise RuntimeError("only the disposable release_probe copy is writable")
    files = [project / "scripts/red_canyon.gd", project / "horde_field.gd"]
    if any(p.resolve() != p or p.stat().st_nlink != 1 for p in files):
        raise RuntimeError("unsafe linked file")
    content = instrument_text(*(p.read_text() for p in files))
    for path, data in zip(files, content, strict=True):
        path.write_text(data)


def identity(app):
    files = [p for p in app.rglob("*") if p.is_file()
             and (p.suffix in (".pck", ".dylib") or p.parent.name == "MacOS")]
    if len(files) < 3:
        raise RuntimeError("incomplete diagnostic release")
    hashes = {}
    for p in files:
        with p.open("rb") as stream:
            hashes[p.name] = hashlib.file_digest(stream, "sha256").hexdigest()
    return hashes


def unsigned_digest(path):
    """Compare every byte except the two embedded ad-hoc signature ranges."""
    info = subprocess.check_output(["lipo", "-detailed_info", path], text=True)
    layout = re.findall(r"^architecture (\S+)\n.*?^    offset (\d+)\n    size (\d+)$", info, re.M | re.S)
    if {r[0] for r in layout} != {"arm64", "x86_64"} or len(layout) != 2:
        raise ValueError(f"unexpected Mach-O layout {path}")
    sha = hashlib.sha256()
    with path.open("rb") as stream:
        for arch, base, size in layout:
            commands = subprocess.check_output(["otool", "-arch", arch, "-l", path], text=True)
            (data, length), = re.findall(r"cmd LC_CODE_SIGNATURE\s+cmdsize 16\s+dataoff (\d+)\s+datasize (\d+)", commands)
            if int(data) + int(length) != int(size) or int(base) < stream.tell():
                raise ValueError(f"unexpected signature range {path}")
            end = int(base) + int(data)
            while stream.tell() < end:
                chunk = stream.read(min(1024 * 1024, end - stream.tell()))
                if not chunk:
                    raise ValueError(f"truncated Mach-O {path}")
                sha.update(chunk)
            stream.seek(int(length), 1)
        sha.update(stream.read())
    return sha.hexdigest()


def verify_code(app):
    ref = HQ / "A/bench/Measure.app"
    control = json.loads((ref.parent / "identity.json").read_text())
    if identity(ref) != control:
        raise RuntimeError("control changed")
    for folder in ("Frameworks", "MacOS"):
        for path in (ref / "Contents" / folder).iterdir():
            if path.name not in control:
                continue
            other = app / path.relative_to(ref)
            digest = unsigned_digest(path)
            if unsigned_digest(other) != digest:
                raise RuntimeError(f"code mismatch {other}")
            print(path.name, "same Mach-O outside LC_CODE_SIGNATURE", digest, flush=True)


def check_source():
    if SOURCE.resolve() != SOURCE or BASE.resolve() != BASE:
        raise RuntimeError("unsafe source or output")
    for name in ("project.godot", "scripts/red_canyon.gd", "scripts/bug.gd",
                 "tests/horde_field.gd", "native/src/ground_spacing.cpp"):
        if (SOURCE / name).read_bytes() != (PROJECT / name).read_bytes():
            raise RuntimeError("A mismatch " + name)
    # Only Python text transformation, no copy, build, import or Godot process.
    red, field = instrument_text((SOURCE / "scripts/red_canyon.gd").read_text(),
                                 (SOURCE / "tests/horde_field.gd").read_text())
    if red.count("PhysicsServer3D.body_test_motion(") != 1 or field.count("probe.hq_end(") != 1:
        raise RuntimeError("missing probe")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", action="store_true")
    parser.add_argument("--check-source", action="store_true")
    parser.add_argument("--report", action="store_true")
    parser.add_argument("--label", default="motion")
    parser.add_argument("cases", nargs="*", metavar="heavy|mixed")
    options = parser.parse_args()
    check_source()
    if options.check_source:
        print("HQ11 motion source and injection anchors OK")
        return
    if len(set(options.cases)) != len(options.cases) or set(options.cases) - {"heavy", "mixed"}:
        parser.error("select each of heavy/mixed at most once")
    if not re.fullmatch(r"[a-zA-Z0-9_-]+", options.label) or options.build and options.report:
        parser.error("use a simple label and choose either build or report")
    if not options.cases and not options.build:
        parser.error("select heavy and/or mixed")
    bench = BASE / "bench"
    results = BASE / "results"
    tmp = BASE / "tmp"
    app = bench / "Measure.app"
    manifest = bench / "identity.json"
    os.environ["TMPDIR"] = str(tmp)
    release_probe.ROOT = SOURCE
    release_probe.OUT = results
    results.mkdir(parents=True, exist_ok=True)
    tmp.mkdir(exist_ok=True)
    # Same shared lock as HQ-11 A. No second diagnostic build or measurement.
    with (HQ / "tmp/measurement.lock").open("r") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if options.build:
            if bench.exists():
                raise FileExistsError(bench)
            release_probe.build(bench, instrument)
            manifest.write_text(json.dumps(identity(app), indent=2))
        expected = json.loads(manifest.read_text())
        if not options.report:
            subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
            if identity(app) != expected:
                raise RuntimeError("diagnostic build changed")
            verify_code(app)
        for case in options.cases:
            base = results / f"{options.label}-{case}"
            if not options.report:
                if any(results.glob(base.name + ".*")) or any(results.glob(base.name + "-field.*")):
                    raise FileExistsError(base)
                info = {"case": case, "seed": 71, "seconds": 16, "mode": "motion",
                        "identity": expected, "pack": "HQ11-motion-shadow", "game_result": "A"}
                base.with_suffix(".source.json").write_text(json.dumps(info, indent=2))
                print("HQ11 motion", case, flush=True)
                if release_probe.run(bench, case, options.label, 16, field_seed=71):
                    raise RuntimeError("diagnostic process failed")
            row = audit(base.with_suffix(".log"), expected)
            target = base.with_suffix(".motion.json")
            target.write_text(json.dumps(row, indent=2) + "\n")
            print(target, json.dumps(row["decision"]), flush=True)


if __name__ == "__main__":
    main()
