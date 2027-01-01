"""Check the whole match log, including Godot cleanup after the last game frame."""
import argparse
from pathlib import Path
import subprocess
import tempfile
import os
import sys


ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--hq14", action="store_true")
    parser.add_argument("--release", action="store_true")
    parser.add_argument("--resolution", default="1920x1080")
    args = parser.parse_args()
    if (ROOT / "scripts/oa_workspace.py").exists():
        sys.path.insert(0, str(ROOT / "scripts"))
        from oa_workspace import supervise
        supervise("verify-exit", 20_000_000)
    if args.release:
        app = ROOT / "dist/Outpost Aster.app/Contents/MacOS/Форпост Астер"
        command = [app, "--windowed", "--resolution", args.resolution]
    else:
        command = [ROOT / ".tools/Godot.app/Contents/MacOS/Godot", "--headless", "--path", ROOT]
    work = Path(os.environ.get("OA_TASK_DIR", ROOT / ".tools/tmp"))
    work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=work) as folder:
        command += ["--", "--automated", "--hq14" if args.hq14 else "--native-swarm", "--verify-match", "--spacing-proof",
                    "--settings-file", Path(folder) / "settings.cfg"]
        result = subprocess.run(command, cwd=ROOT, timeout=180, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    print(result.stdout, end="")
    required = ["ASTER VERIFY menu res://scenes/main_menu.tscn release=" + str(args.release).lower(),
                "ASTER VERIFY shot=true", "ASTER VERIFY restart=true", "ASTER VERIFY close after shot"]
    problems = ["ERROR:", "WARNING:", "Leaked instance:", "still in use at exit"]
    if result.returncode or any(marker not in result.stdout for marker in required):
        raise SystemExit("Match verification did not complete")
    if any(marker in result.stdout for marker in problems):
        raise SystemExit("Godot reported a problem during the match or shutdown")


if __name__ == "__main__":
    main()
