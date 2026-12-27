"""One case per invocation. Runs must be serialized with the release probes."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time

from install import BASE, HERE, PROJECT, ROOT

ENGINE = Path(os.environ.get("GODOT", PROJECT / ".tools/Godot.app/Contents/MacOS/Godot")).resolve()
DATA = ROOT / ".tools/tmp/hq11"
CASES = ("heavy", "mixed")
CLIPS = ("approach", "wall", "incident")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def sha(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def verified(case, folder):
    header = json.loads((folder / f"{case}.json").read_text())
    require(not header["errors"] and not header["lost"], "field errors/defeat")
    require(header["issued"] == ([1500, 0] if case == "heavy" else [1000, 500]), "issuance")
    require(header["meta"]["key"] == 71 and header["meta"]["renderer"] == "headless", "setup")
    table = header["events"]["hq11"]
    require(set(table) == set(CLIPS), "incomplete clips")
    for clip, row in table.items():
        path = folder / f"{case}.{clip}.bin"
        require(path.name == row["file"] and sha(path) == row["sha256"], "changed trace")
        require(row["count"] == 48 and abs(row["stop"] - row["start"] - .8) < .001, "timebase")
        require(row["stats"]["look"] > 0 and row["stats"]["body"] > 0, "no motion")
    return table


def run(stage, case, tag, source, check=False):
    require(ROOT.resolve() == ROOT and ROOT != PROJECT and (ROOT / "project.godot").is_file(), "not a private copy")
    require(tag.isascii() and tag.isalnum() and source.isascii() and source.isalnum(), "use simple tags")
    tmp = BASE / "tmp"
    tmp.mkdir(exist_ok=True)
    tagdir = DATA / tag
    tagdir.mkdir(parents=True, exist_ok=True)
    result = tagdir / (case + (".json" if stage == "record" else ".world.json"))
    log = tagdir / (case + "." + stage + ".log")
    require(not result.exists() and not log.exists(), f"saved run exists {log}, use a new --tag")
    script = "horde_field" if stage == "record" else "hq11_replay"
    script_path = ROOT / f"tests/{script}.gd"
    require(script_path.read_text().startswith("# HQ11 world copy"), "run install.py first")
    cmd = [str(ENGINE), "--headless", "--path", str(ROOT), "--fixed-fps", "60",
           "--log-file", str(log.with_suffix(".engine")), "--script", "res://tests/" + script + ".gd",
           "--", "--automated", "--out", str(result)]
    if stage == "record":
        heavy = case == "heavy"
        cmd.extend(["--mode", "storm" if heavy else "mixed", "--defense", "heavy" if heavy else "full",
                    "--seconds", "189", "--sample", "2", "--key", "71",
                    "--sha", subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=PROJECT, text=True).strip()])
        if heavy:
            cmd.append("--breach")
    else:
        if not check:
            verified(case, DATA / source)
        cmd.extend(["--trace", str(DATA / source / case)])
    if check:
        cmd.append("--hq11-check")
        if stage == "record":
            cmd[cmd.index("--seconds") + 1] = "2"
    print(stage, case, "->", log, flush=True)
    begin = time.monotonic()
    with log.open("x") as handle:
        handle.write(json.dumps({"command": cmd, "engine": sha(ENGINE), "script": sha(script_path)}) + "\n")
        handle.flush()
        process = subprocess.run(cmd, cwd=ROOT, env=dict(os.environ, TMPDIR=str(tmp)), stdout=handle,
                                 stderr=subprocess.STDOUT, timeout=3600)
    lines = log.read_text(errors="replace").splitlines()
    problems = [line for line in lines if "SCRIPT ERROR:" in line or "FAIL HQ11" in line]
    if process.returncode or problems or not result.exists():
        print("\n".join(problems[:12] + lines[-15:]), file=sys.stderr)
        raise SystemExit(f"invalid run, exit {process.returncode}, see {log}")
    if check:
        print("\n".join(line for line in lines if line.startswith("HQ11 ")))
    elif stage == "record":
        print(json.dumps(verified(case, tagdir), ensure_ascii=False))
    else:
        require(json.loads(result.read_text())["failures"] == 0, "invalid replay")
    print("completed", result, round(time.monotonic() - begin, 2), "s", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("record", "replay", "report", "check"))
    parser.add_argument("case", nargs="?", choices=CASES)
    parser.add_argument("--tag", default="first", help="unique output directory for this stage")
    parser.add_argument("--source", default="first", help="recording tag for replay")
    options = parser.parse_args()
    if options.stage == "report":
        from report import report
        report(options.tag, options.source, [options.case] if options.case else CASES)
    elif not options.case:
        parser.error("select one case")
    elif options.stage == "check":
        require(options.case == "mixed", "sanity check uses mixed")
        tag = "check" + options.tag
        run("record", options.case, tag, tag, check=True)
        run("replay", options.case, tag, tag, check=True)
    else:
        run(options.stage, options.case, options.tag, options.source)


if __name__ == "__main__":
    main()
