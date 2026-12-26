"""Reproduce the isolated HQ-10 A/B tree on macOS. Never patch the playable project."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PARTS = ("project.godot", "default_bus_layout.tres", "export_presets.cfg", "scripts",
         "scenes", "tests", "assets", ".godot", "native")
SOURCES = json.loads((HERE / "sources.json").read_text())


def verify(folder, stage):
    for name in SOURCES["sync"]:
        path = folder / name
        actual = hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None
        if actual != SOURCES[stage].get(name):
            raise ValueError(f"{name} differs from the HQ-10 {stage} source")


def apply(folder, variant):
    for stage in dict.fromkeys(["pilot", variant]):
        subprocess.run(["patch", "-s", "-p1", "-F", "0", "-i", HERE / f"{stage}.patch"],
                       cwd=folder, check=True)
        verify(folder, stage)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("name", help="new directory name under .tools/tmp")
    parser.add_argument("--variant", choices=("trial", "pilot", "sync"), default="trial")
    args = parser.parse_args()
    if not re.fullmatch(r"[a-zA-Z0-9_-]+", args.name):
        parser.error("please use a short unique name")
    verify(ROOT, "base")
    home = ROOT / ".tools/tmp" / args.name
    if not home.resolve().is_relative_to(ROOT / ".tools/tmp"):
        parser.error("unexpected output directory")
    home.mkdir(parents=True)
    (home / "tmp").mkdir()
    for part in ("tools", "siege"):
        shutil.copytree(HERE / part, home / part)
    for version in ("A", "B"):
        dest = home / version / "source"
        dest.mkdir(parents=True)
        for part in PARTS:
            if part == ".godot" and not (ROOT / part).exists():
                continue
            subprocess.run(["cp", "-cR", ROOT / part, dest], check=True)
        verify(dest, "base")
        if version == "B":
            apply(dest, args.variant)
    (home / "variant").write_text(args.variant + "\n")
    print(home)


if __name__ == "__main__":
    main()
