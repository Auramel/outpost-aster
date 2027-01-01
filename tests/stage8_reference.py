"""Rebuild the pre-optimization macOS reference with the same trial placement.

Run from the root of the stage 8 checkout, after native/build_macos.sh and
the project import. Never replace a library or script in the working tree.
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess

from stage8 import D, guard, instrument, probe
from stage8_gallery import camera

COMMIT = "ad2d801a997868e82b51f956d58dd860d3adc584"
ROOT = probe.ROOT


def checkout(target, align_routes=False):
    target.mkdir(parents=True, exist_ok=False)
    paths = ["assets", "scenes", "native", "scripts", "default_bus_layout.tres",
             "project.godot", "export_presets.cfg"]
    archive = subprocess.Popen(["git", "archive", COMMIT, *paths], cwd=ROOT, stdout=subprocess.PIPE)
    with archive.stdout:
        subprocess.run(["tar", "-x", "-C", target], stdin=archive.stdout, check=True)
    if archive.wait():
        raise RuntimeError("git archive failed")
    for folder in ("tests", ".godot"):
        subprocess.run(["cp", "-cR", ROOT/folder, target], check=True)
    # The isolated trials start at the approach, after the cave exits.
    # Preserve the new placement for BOTH versions. The actual field
    # matches still use their own shipped routes, including old departures.
    for stem in ("battle", "air", "march", "frontage"):
        path = Path("scripts") / ("swarm_" + stem + ".gd")
        shutil.copyfile(ROOT/path, target/path)
    flight = Path("native/src/swarm_flight.h")
    path = target/flight
    if path.read_bytes() != subprocess.check_output(["git", "show", f"{COMMIT}:{flight}"], cwd=ROOT):
        raise ValueError(flight)
    # Include only the initialization of approach offsets used by the
    # placement fixture. No change to per-tick simulation in the reference.
    snippet = (ROOT/flight).read_text().split("\t\t// Flights joining", 1)[1]
    snippet = "\t\t// Flights joining" + snippet.split("\t\tw.airborne = true;", 1)[0]
    source = path.read_text()
    assert source.count("\t\tw.airborne = true;") == 1
    path.write_text(source.replace("\t\tw.airborne = true;", snippet+"\t\tw.airborne = true;"))
    # A wider starting front can expose an existing nil access during
    # repairs of a preinstalled T-5 (ground 3000/71). Use the same guard
    # on both sides, without copying any combat or performance changes.
    engineer = target/"scripts/engineer.gd"
    line = "if assignment is AsterTurretSite and assignment._assembly.is_visible_in_tree():"
    text = engineer.read_text()
    if text.count(line) != 1:
        raise ValueError(engineer)
    engineer.write_text(text.replace(line, "if assignment is AsterTurretSite and assignment.building and "
                                     "is_instance_valid(assignment._assembly) and assignment._assembly.is_visible_in_tree():"))
    if align_routes:
        for path in ("scripts/horde_air.gd", "native/src/swarm_valley.h"):
            shutil.copyfile(ROOT/path, target/path)
    # Reuse the toolchain and local verified source archive, not build outputs.
    cache = target/".tools/tmp/hq8"
    cache.mkdir(parents=True)
    for name in ("venv", "cpp.tar.gz"):
        source = ROOT/".tools/tmp/hq8"/name
        if not source.exists():
            raise FileNotFoundError(source)
        (cache/name).symlink_to(source)
    subprocess.run(["bash", "native/build_macos.sh"], cwd=target, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("label", help="New reference output folder")
    parser.add_argument("--gallery", help="Optional separate label for the image build")
    parser.add_argument("--align-routes", action="store_true",
                        help="Build just a control for fixed-tick QA with the same approach routes")
    opt = parser.parse_args()
    if opt.align_routes and opt.gallery:
        parser.error("Use a separate unmodified reference for screenshots")
    guard(parser, 4_000_000_000, opt.label, opt.gallery or opt.label)
    source = D/opt.label/"reference"
    os.environ["TMPDIR"] = str(D)
    checkout(source, opt.align_routes)
    if opt.align_routes:
        print(source)
        raise SystemExit(0)
    probe.ROOT = source
    probe.build(D/opt.label/"pack", instrument, disposable=True)
    if opt.gallery:
        probe.build(D/opt.gallery/"pack", camera, disposable=True)
