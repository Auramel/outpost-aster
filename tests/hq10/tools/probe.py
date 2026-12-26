"""Measure one immutable release per variant. Use the copy made by prepare.py."""
import argparse
import fcntl
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

HOME = Path(__file__).resolve().parents[1]
ROOT = HOME.parents[2]
if HOME.parent != ROOT / ".tools/tmp" or not (HOME / "variant").is_file():
    raise SystemExit("Run tests/hq10/prepare.py first and use its copy of tools/probe.py")
sys.path.insert(0, str(ROOT / "tests"))
import release_probe as probe
from hq9_report import report


def instrument(project):
    # Snapshot counters outside the clock edges. No shadow or per-actor timers.
    for name in ("horde_field.gd", "siege_timing.gd"):
        path = project / name
        text = path.read_text()
        if name == "horde_field.gd":
            start, end = '\t_clock_edge("start")', '\t_clock_edge("end")'
        else:
            start = "\tvar start := assault.elapsed\n\tvar intervals := PackedFloat64Array()"
            end = "\tvar seconds := (last-begin)*.000001"
        if text.count(start) != 1 or text.count(end) != 1:
            raise RuntimeError(f"review clock edges in {name}")
        for event, token in [("START", start), ("END", end)]:
            extra = f'\tprint("HQ10 {event} ", JSON.stringify(assault.hq10_stats(true)))'
            replacement = extra + "\n" + token if event == "START" else token + "\n" + extra
            text = text.replace(token, replacement)
        path.write_text(text)


def identity(app):
    files = sorted(p for p in app.rglob("*") if p.is_file() and
                   (p.suffix in (".pck", ".dylib") or p.parent.name == "MacOS"))
    if len(files) < 3:
        raise ValueError(f"missing release components in {app}")
    hashes = {}
    for path in files:
        with path.open("rb") as stream:
            hashes[path.name] = hashlib.file_digest(stream, "sha256").hexdigest()
    return hashes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", choices=("A", "B"))
    parser.add_argument("label")
    parser.add_argument("cases", choices=probe.CASES, nargs="+")
    parser.add_argument("--build", action="store_true")
    parser.add_argument("--seconds", type=int, choices=(16, 40), default=16)
    parser.add_argument("--seed", type=int, default=71)
    args = parser.parse_args()
    if not re.fullmatch(r"[a-zA-Z0-9_-]+", args.label) or len(set(args.cases)) != len(args.cases):
        parser.error("use a unique label and one entry per scene")
    if args.seconds != 16 and set(args.cases) - {"heavy", "mixed"}:
        parser.error("only full hordes support extended windows")
    if (HOME / "variant").read_text().strip() == "sync":
        parser.error("the sync fixture is not a release benchmark")
    root = HOME / args.version
    folder = root / "bench"
    probe.OUT = root / "results"
    probe.OUT.mkdir(exist_ok=True)
    enabled = args.version == "B"
    app = folder / "Measure.app"
    manifest = folder / "identity.json"
    if args.build:
        if folder.exists():
            raise FileExistsError(folder)
        probe.ROOT = root / "source"
        probe.build(folder, instrument if enabled else None)
        manifest.write_text(json.dumps(identity(app), indent=2))
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    hashes = identity(app)
    if hashes != json.loads(manifest.read_text()):
        raise RuntimeError("release changed between runs")
    for case in args.cases:
        base = probe.OUT / f"{args.label}-{case}"
        if list(base.parent.glob(base.name + ".*")) or list(base.parent.glob(base.name + "-field.*")):
            raise FileExistsError(base)
        meta = dict(case=case, identity=hashes, pack=args.version, mode="fast" if enabled else "ref",
                    seed=args.seed if case in ("heavy", "mixed") else 723, seconds=args.seconds)
        base.with_suffix(".source.json").write_text(json.dumps(meta, indent=2))
        options = ["--hq10-fast", "--hq10-out", str(base)] if enabled else []
        print("Start", base, flush=True)
        if probe.run(folder, case, args.label, args.seconds, field_seed=args.seed, extra_args=options):
            raise RuntimeError(base)
        print(report(base.with_suffix(".log")), flush=True)


if __name__ == "__main__":
    with (HOME / "tmp/measurement.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        main()
