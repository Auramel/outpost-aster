"""Synthetic recorder lifecycle tests, no real app, profiling or system cleanup."""
import contextlib
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

import oa_trace
import swarm_march


class Recorder:
    """Stand-in holding a simulated scratch file until wait/terminate."""
    def __init__(self, path, output):
        self.pid = os.getpid()
        self.status = None
        self.fd = path.open("xb")
        self.fd.write(b"synthetic")
        self.fd.flush()
        output.mkdir()

    def poll(self):
        return self.status

    def terminate(self):
        self.status = -15
        self.fd.close()

    def wait(self, timeout=None):
        self.fd.close()
        if self.status is None:
            self.status = 0
        return self.status


def export(cmd, **kwargs):
    # Seven frames, each with a 1 ms interval overlapping another by .5 ms.
    template = ('<row><a>{}</a><b>1000000</b><c/><d>{}</d><e/><f>0</f><g/>'
                '<h>Active</h><i/><j/><k><pid>101</pid></k></row>')
    data = ["<table>"]
    for frame in range(7):
        data += [template.format(shift, frame) for shift in (0, 500000)]
    data.append(template.format(0, 1).replace('<d>1</d>', '<sentinel/>'))
    kwargs["stdout"].write((''.join(data) + '</table>').encode())


class TestTrace(unittest.TestCase):
    def setUp(self):
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        base = Path(os.environ.get("OA_TRACE_TEST_DIR", oa_trace.ROOT / ".tools/tmp/trace-tests")).absolute()
        if not base.is_relative_to(oa_trace.ROOT / ".tools/tmp") or base.resolve() != base:
            raise ValueError(base)
        created = not base.exists()
        base.mkdir(parents=True, exist_ok=True)
        if created:
            def retire_empty():
                with contextlib.suppress(OSError):
                    base.rmdir()
            stack.callback(retire_empty)
        self.directory = Path(stack.enter_context(tempfile.TemporaryDirectory(dir=base)))
        self.report = self.directory / "result"
        self.scratch = self.directory / "instrumentsAbc123.ktrace"
        self.check = stack.enter_context(patch.object(oa_trace, "_preflight"))
        stack.enter_context(patch.object(oa_trace, "_temp_dir", return_value=self.directory))
        self.recorder = None

    def record(self, capture, fd=True):
        def launch(argv):
            self.assertEqual(argv[-2:], ["--attach", "101"])
            self.recorder = Recorder(self.scratch, argv[argv.index("--output") + 1])
            return self.recorder
        # The real observer uses lsof. This path also runs on build hosts
        # without macOS birth times and without lsof.
        real = oa_trace._identity
        def identity(st):
            if hasattr(st, "st_birthtime"):
                return real(st)
            return st.st_dev, st.st_ino, capture.started
        patcher = patch.object(oa_trace, "_identity", identity)
        patcher.start()
        self.addCleanup(patcher.stop)
        opens = patch.object(oa_trace, "_open_by", side_effect=lambda path, pid: pid is None or fd)
        self.open_file = opens.start()
        self.addCleanup(opens.stop)
        with patch.object(oa_trace.subprocess, "Popen", launch):
            capture.start(101, "10s")
        if not fd:
            deadline = time.monotonic() + 2
            while self.open_file.call_count < 1 and time.monotonic() < deadline:
                time.sleep(.02)
            capture.stop.set()
        capture.observer.join(5)
        self.assertFalse(capture.observer.is_alive())
        self.assertEqual(capture.linked is not None, fd)

    def test_preflight_before_recording(self):
        self.check.side_effect = OSError("reserve")
        with self.assertRaises(OSError):
            with oa_trace.Capture(self.report):
                self.fail("started with insufficient space")
        self.assertFalse(self.report.exists())
        with swarm_march.trace_window(self.report, False) as disabled:
            self.assertIsNone(disabled)
        self.check.assert_called_once()

    def test_success_and_overlap(self):
        existing = self.directory / "instrumentsOld012.ktrace"
        existing.write_bytes(b"untouched")
        with oa_trace.Capture(self.report) as capture:
            self.record(capture)
            with patch.object(swarm_march.subprocess, "run", export):
                result = capture.finish()
        self.assertEqual(result, dict(frames=5, gpu_ms=1.5, mean_ms=1.5, unassigned_ms=1.))
        self.assertEqual(json.loads((self.report / "metal.json").read_text())["samples"], [1.5]*5)
        self.assertEqual(existing.read_bytes(), b"untouched")
        self.assertFalse(capture.work.exists())
        self.assertFalse(self.scratch.exists())
        with self.assertRaises(FileExistsError):
            with oa_trace.Capture(self.report):
                self.fail("overwrote prior measurement")

    def test_export_error(self):
        with self.assertRaises(subprocess.TimeoutExpired):
            with oa_trace.Capture(self.report) as capture:
                self.record(capture)
                with patch.object(swarm_march.subprocess, "run", side_effect=subprocess.TimeoutExpired("export", 90)):
                    capture.finish()
        self.assertFalse(self.scratch.exists())
        self.assertFalse(capture.work.exists())
        self.assertFalse((self.report / "metal.json").exists())

    def test_interruption(self):
        with self.assertRaises(KeyboardInterrupt):
            with oa_trace.Capture(self.report) as capture:
                self.record(capture)
                raise KeyboardInterrupt
        self.assertFalse(self.scratch.exists())
        self.assertEqual(self.recorder.poll(), -15)
        self.assertFalse(capture.work.exists())

    def test_termination(self):
        old = signal.getsignal(signal.SIGTERM)
        if old != signal.SIG_DFL:
            self.skipTest("Embedded caller has a custom SIGTERM handler")
        with self.assertRaises(SystemExit):
            with oa_trace.Capture(self.report) as capture:
                handler = signal.getsignal(signal.SIGTERM)
                self.assertIs(handler, oa_trace._terminated)
                handler(signal.SIGTERM, None)
        self.assertEqual(signal.getsignal(signal.SIGTERM), old)
        self.assertFalse(capture.work.exists())

    def test_parallel_scratch(self):
        with oa_trace.Capture(self.report) as capture:
            self.record(capture)
            other = self.directory / "instrumentsOther1.ktrace"
            other.write_bytes(b"parallel")
        self.assertEqual(other.read_bytes(), b"parallel")
        self.assertTrue(self.scratch.exists())
        self.assertTrue((self.report / "metal-review.json").is_file())

    def test_replacement(self):
        with oa_trace.Capture(self.report) as capture:
            self.record(capture)
            self.scratch.rename(self.directory / "moved")
            self.scratch.write_bytes(b"foreign")
        self.assertEqual(self.scratch.read_bytes(), b"foreign")

    def test_late_recorder_descriptor(self):
        with oa_trace.Capture(self.report) as capture:
            with patch.object(oa_trace, "_open_by", side_effect=[False,False,False,True]) as opened:
                with patch.object(capture.stop, "wait", return_value=False):
                    self.scratch.write_bytes(b"recorded")
                    capture.started = time.time()
                    capture.tmp = self.directory
                    capture.before = set()
                    capture.process = mock_proc = unittest.mock.Mock()
                    mock_proc.poll.return_value = None
                    mock_proc.pid = 1234
                    with patch.object(oa_trace, "_identity", return_value=(1, 2, capture.started)):
                        capture._observe()
                self.assertEqual(opened.call_count, 4)
                self.assertEqual(capture.linked[0], self.scratch)
                capture.process = None

    def test_not_linked_to_pid(self):
        with oa_trace.Capture(self.report) as capture:
            self.record(capture, fd=False)
        self.assertTrue(self.scratch.is_file())
        evidence = json.loads((self.report / "metal-review.json").read_text())
        self.assertFalse(evidence["linked"])
        self.assertEqual(evidence["observed"]["inode"], self.scratch.stat().st_ino)

    def test_still_busy(self):
        with oa_trace.Capture(self.report) as capture:
            self.record(capture)
            self.open_file.side_effect = lambda path,pid: False
        self.assertTrue(self.scratch.is_file())

    @unittest.skipUnless(sys.platform == "darwin", "macOS lsof")
    def test_descriptor_query(self):
        with self.scratch.open("xb"):
            self.assertTrue(oa_trace._open_by(self.scratch, os.getpid()))
            self.assertFalse(oa_trace._open_by(self.scratch, None))
        self.assertTrue(oa_trace._open_by(self.scratch, None))


if __name__ == "__main__":
    unittest.main()
