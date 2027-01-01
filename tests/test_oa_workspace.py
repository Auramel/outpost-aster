"""Exercise the POSIX supervisor only against private, short-lived test projects."""
import contextlib
import io
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock
import uuid

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / "scripts"))
import oa_workspace as oa

# Import the production CLI without ever instantiating the production workspace.
CLI = """
import functools, sys
from pathlib import Path
sys.path.insert(0, sys.argv.pop(1))
import oa_workspace as oa
oa.Workspace = functools.partial(oa.Workspace, root=Path(sys.argv.pop(1)))
try:
    sys.exit(oa.main())
except (OSError, ValueError, OverflowError) as exc:
    print(exc, file=sys.stderr)
    sys.exit(oa.BUSY)
"""
WRITE = """
import os, sys, time
from pathlib import Path
scratch = Path(os.environ["OA_TASK_DIR"])
assert all(os.environ[k] == str(scratch) for k in ("TMPDIR", "TMP", "TEMP"))
assert (scratch / ".oa-owner").read_text() == os.environ["OA_RUN_ID"]
out = Path(os.environ["OA_RESULTS_DIR"])
out.mkdir(parents=True, exist_ok=True)
(scratch / "partial").write_bytes(os.urandom(int(sys.argv[1])))
(out / "proof").write_text(str(os.getpid()))
time.sleep(float(sys.argv[2]))
sys.exit(int(sys.argv[3]))
"""


def writer(size=64, delay=0, code=0):
    return [sys.executable, "-B", "-c", WRITE, str(size), str(delay), str(code)]


@unittest.skipUnless(os.name == "posix", "POSIX process groups and flock required")
class WorkspaceTests(unittest.TestCase):
    def setUp(self):
        base = PROJECT / ".tools/tmp"
        parent = Path(os.environ.get("OA_TEST_PARENT", base)).resolve()
        if not parent.is_relative_to(base) or base.resolve() != base:
            self.fail("Tests require an isolated location within project scratch")
        parent.mkdir(parents=True, exist_ok=True)
        sandbox = tempfile.TemporaryDirectory(prefix="workspace-test-", dir=parent)
        self.addCleanup(sandbox.cleanup)
        self.root = Path(sandbox.name)
        self.config = dict(task_warning_gb=.001, project_target_gb=.002,
                           reserve_gb=.001, interval_seconds=.05)
        (self.root / "scripts").mkdir()
        (self.root / "scripts/oa_workspace.json").write_text(json.dumps(self.config))
        self.ws = oa.Workspace(self.root)
        self.results = self.root / ".tools/results"

    def assert_released(self):
        self.assertEqual(list(self.ws.tmp.glob("*/run-*")), [])
        self.assertEqual(list(self.ws.registry.glob("*.json")), [])

    def cli(self, *args):
        return [sys.executable, "-B", "-c", CLI, str(PROJECT / "scripts"), str(self.root), *args]

    def test_success_and_error_preserve_results(self):
        before = signal.getsignal(signal.SIGTERM)
        for code in (0, 17):
            with self.subTest(code=code):
                self.assertEqual(self.ws.run("build", writer(code=code)), code)
                self.assert_released()
                self.assertEqual(signal.getsignal(signal.SIGTERM), before)
        self.assertEqual(len(list(self.results.glob("build/*/proof"))), 2)
        with self.assertRaises(FileNotFoundError):
            self.ws.run("missing", [str(self.root / "missing")])
        self.assert_released()

    def test_direct_measurement_respects_existing_exclusive_lock(self):
        with self.ws.task_lock("stage8"), mock.patch.object(oa, "Workspace", return_value=self.ws), \
                mock.patch.dict(os.environ, OA_RUN_ID=""), mock.patch.object(self.ws, "run") as run:
            with self.assertRaises(SystemExit) as stopped:
                oa.supervise("stage8", 10, exclusive=True)
            self.assertEqual(stopped.exception.code, oa.BUSY)
            run.assert_not_called()
        self.assert_released()

    def test_bash_entry_point_keeps_arguments_and_cleans_scratch(self):
        for name in ("oa_workspace.py", "oa_task.sh"):
            (self.root / "scripts" / name).write_bytes((PROJECT / "scripts" / name).read_bytes())
        entry = self.root / "render trial.sh"
        entry.write_text("""set -eu
source "$(dirname "$0")/scripts/oa_task.sh"
oa_supervise_task render 0.0001 "$@"
test "$TMPDIR" = "$OA_TASK_DIR"
printf '%s' "$1" > "$TMPDIR/temporary"
mkdir -p "$OA_RESULTS_DIR"
mv "$TMPDIR/temporary" "$OA_RESULTS_DIR/result"
exit 19
""")
        env = {k: v for k, v in os.environ.items() if not k.startswith("OA_")}
        env["PYTHON"] = sys.executable
        result = subprocess.run(["bash", entry.name, "one two"], cwd=self.root, env=env, timeout=10)
        self.assertEqual(result.returncode, 19)
        saved, = self.results.glob("render/*/result")
        self.assertEqual(saved.read_text(), "one two")
        self.assert_released()

    def test_interrupted_registration_leaves_no_scratch(self):
        with mock.patch.object(Path, "write_text", side_effect=OSError("Cannot write owner")):
            with self.assertRaises(OSError):
                self.ws.run("setup", writer())
        self.assert_released()

    def test_budget_and_one_operation_exception(self):
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            self.ws.check("gallery", 1_100_000)
        self.assertIn("warning", stderr.getvalue().lower())
        with self.assertRaises(OSError):
            self.ws.check("gallery", 2_500_000)
        with self.assertRaises(ValueError):
            self.ws.run("gallery", writer(), 2_500_000, extra=.001)
        self.assertEqual(self.ws.run("gallery", writer(), 2_500_000, extra=.001,
                                     reason="one synthetic comparison"), 0)
        with self.assertRaises(OSError):
            self.ws.check("gallery", 2_500_000)
        free = oa.shutil.disk_usage(self.root)._replace(free=1000)
        with mock.patch.object(oa.shutil, "disk_usage", return_value=free):
            with self.assertRaises(OSError):
                self.ws.run("art", writer(), extra=.005, reason="cannot borrow reserve")
        self.assertFalse((self.results / "art").exists())
        self.assert_released()

    def test_long_run_stops_on_new_excess(self):
        config = dict(self.config, project_target_gb=.00005)
        ws = oa.Workspace(self.root, config)
        with self.assertRaisesRegex(OSError, "paused"):
            ws.run("profile", writer(size=128 * 1024, delay=6))
        proof, = self.results.glob("profile/*/proof")
        self.assertFalse(oa.active(int(proof.read_text())))
        self.assert_released()

    def test_parallel_reservations_exclusion_and_signal(self):
        # The task name must not collide with the global registry lock.
        proc = subprocess.Popen(self.cli("run", "--exclusive", "--task", "registry",
                                         "--expect-gb", ".0015", "--", *writer(delay=12)),
                                cwd=self.root, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            until = time.monotonic() + 5
            while not list(self.results.glob("registry/*/proof")):
                if proc.poll() is not None or time.monotonic() >= until:
                    self.fail("First worker did not start")
                time.sleep(.025)
            proof, = self.results.glob("registry/*/proof")
            ident = proof.parent.name
            with self.ws.serialized():
                state = self.ws.leases(clean=True)
            self.assertIn(ident, state["active"])
            with self.assertRaises(OSError):
                self.ws.check("second", 1_000_000)
            duplicate = subprocess.run(self.cli("run", "--exclusive", "--task", "registry",
                                                "--", *writer()), cwd=self.root, timeout=4,
                                       capture_output=True)
            self.assertEqual(duplicate.returncode, oa.BUSY)
            self.assertEqual(self.ws.run("second", writer(), 40_000), 0)
            self.assertTrue((self.ws.tmp / "registry" / ("run-" + ident) / "partial").is_file())
            proc.send_signal(signal.SIGTERM)
            self.assertEqual(proc.wait(timeout=12), 128 + signal.SIGTERM)
            self.assertFalse(oa.active(int(proof.read_text())))
            self.assert_released()
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=14)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=2)

    def test_child_keeps_lease_and_exclusive_lock_after_supervisor_crash(self):
        # The child has a self-limiting lifetime even if an assertion fails.
        call = self.cli("run", "--exclusive", "--task", "export", "--", *writer(delay=2))
        proc = subprocess.Popen(call, cwd=self.root, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            until = time.monotonic() + 6
            while not list(self.results.glob("export/*/proof")):
                if proc.poll() is not None or time.monotonic() > until:
                    self.fail("Child not ready")
                time.sleep(.02)
            proc.kill()
            proc.wait(timeout=2)
            self.assertEqual(len(self.ws.leases(clean=True)["active"]), 1)
            other = subprocess.run(self.cli("run", "--exclusive", "--task", "export", "--", *writer()),
                                   cwd=self.root, capture_output=True, timeout=3)
            self.assertEqual(other.returncode, oa.BUSY)
        finally:
            if proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=4)
            end = time.monotonic() + 6
            while self.ws.leases()["active"] and time.monotonic() < end:
                time.sleep(.1)
            self.ws.check("next")
        self.assert_released()

    def test_report_flags_unknown_artifacts_without_touching_them(self):
        dangling = self.ws.tmp / "scene" / ("run-" + uuid.uuid4().hex)
        note = dangling / "metal-review.json"
        dangling.mkdir(parents=True)
        note.write_text("pending")
        result = subprocess.run(self.cli("status"), cwd=self.root, capture_output=True, timeout=4, check=True)
        review = json.loads(result.stdout)["needs_review"]
        self.assertEqual(set(review), {str(p.relative_to(self.ws.tmp)) for p in (note, dangling)})
        self.ws.check("new")
        self.assertEqual(note.read_text(), "pending")

    def test_historical_probe_rejects_existing_logs_apps_and_redirects(self):
        import release_probe
        parent = self.root / "old"
        parent.mkdir()
        link = self.root / "redirect"
        link.symlink_to(parent, target_is_directory=True)
        with mock.patch.object(oa, "preflight"), mock.patch.object(release_probe, "_build") as build:
            with self.assertRaises(ValueError):
                release_probe.build(link / "new")
            for name in ("probe", "Measure.app", "import.log", "export.log"):
                folder = parent / name
                folder.mkdir()
                (folder / name).write_text("protected")
                with self.assertRaises(FileExistsError):
                    release_probe.build(folder)
                self.assertEqual((folder / name).read_text(), "protected")
            build.assert_not_called()

    def test_isolated_export_keeps_only_the_consumer_files(self):
        import release_probe
        dst = self.root / "build" / "pack"

        def fake(pack, project, instrument):
            project.mkdir()
            (project / "drive.gd").write_text("ASTER_SOAK_ROUNDS")
            (project / "cache.bin").write_bytes(b"cache")
            (pack / "Measure.app").mkdir()
            if instrument:
                raise RuntimeError("export failed")

        with mock.patch.object(oa, "preflight") as guard, mock.patch.object(release_probe, "_build", fake):
            with self.assertRaisesRegex(RuntimeError, "export failed"):
                release_probe.build(dst, True, disposable=True)
            self.assertEqual(list(dst.parent.iterdir()), [])
            release_probe.build(dst, disposable=True)
            with self.assertRaises(FileExistsError):
                release_probe.build(dst, disposable=True)
            self.assertTrue(guard.called)
        self.assertEqual(list(dst.parent.iterdir()), [dst])
        self.assertEqual(list((dst / "probe").iterdir()), [dst / "probe/drive.gd"])
        self.assertTrue((dst / "Measure.app").is_dir())

    def test_nested_check_inherits_only_this_group_exception(self):
        child = self.cli("check", "--task", "child", "--expect-gb", ".0025")
        self.assertEqual(self.ws.run("one", child, extra=.001, reason="fixture test"), 0)
        with self.assertRaises(OSError):
            self.ws.check("other", 2_500_000)
        self.assert_released()

    def lease(self, name):
        ident = uuid.uuid4().hex
        folder = self.ws.tmp / name / ("run-" + ident)
        folder.mkdir(parents=True)
        meta = folder.stat()
        (folder / ".oa-owner").write_text(ident)
        self.ws.registry.mkdir(exist_ok=True)
        info = dict(version=1, id=ident, task=name, pgid=0, expected=0,
                    device=meta.st_dev, inode=meta.st_ino)
        (self.ws.registry / (ident + ".json")).write_text(json.dumps(info))
        return folder

    def test_start_reclaims_only_owned_orphans(self):
        foreign = self.ws.tmp / "foreign" / ("run-" + uuid.uuid4().hex)
        foreign.mkdir(parents=True)
        (foreign / "data").write_text("keep")
        abandoned = self.lease("abandoned")
        (abandoned / "link").symlink_to(foreign, target_is_directory=True)
        changed = self.lease("changed")
        (changed / ".oa-owner").write_text("another owner")
        self.ws.check("next")
        self.assertFalse(abandoned.exists())
        self.assertEqual((foreign / "data").read_text(), "keep")
        self.assertEqual((changed / ".oa-owner").read_text(), "another owner")
        with self.ws.serialized():
            state = self.ws.leases(clean=True)
        self.assertEqual(len(state["protected"]), 1)
        self.assertFalse(state["removed"])

    def test_replaced_directory_and_symlinked_owner_are_protected(self):
        replaced = self.lease("replaced")
        moved = self.root / "moved"
        replaced.rename(moved)
        replaced.mkdir()
        (replaced / ".oa-owner").write_text((moved / ".oa-owner").read_text())
        linked = self.lease("linked")
        marker = linked / ".oa-owner"
        marker.rename(self.root / "owner")
        marker.symlink_to(self.root / "owner")
        with self.ws.serialized():
            state = self.ws.leases(clean=True)
        self.assertEqual(len(state["protected"]), 2)
        self.assertFalse(state["removed"])
        self.assertTrue(marker.is_symlink())
        self.assertTrue(replaced.is_dir())
        self.assertTrue(moved.is_dir())

    def test_invalid_paths_and_links(self):
        self.ws.tmp.mkdir(parents=True)
        foreign = self.root / "other"
        foreign.mkdir()
        (self.ws.tmp / "task").symlink_to(foreign, target_is_directory=True)
        with self.assertRaises(OSError):
            self.ws.run("task", writer())
        for name in ("..", "../outside", "with/slash", ""):
            with self.subTest(name=name), self.assertRaises(ValueError):
                self.ws.run(name, writer())
        self.assertEqual(list(foreign.iterdir()), [])
        for seconds in (0, -1, 301):
            with self.subTest(seconds=seconds), self.assertRaises(ValueError):
                oa.Workspace(self.root, dict(self.config, interval_seconds=seconds))


if __name__ == "__main__":
    unittest.main()
