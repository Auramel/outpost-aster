"""Lifecycle of a single macOS Metal capture. Imported only for profiled runs."""
import contextlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
NAME = re.compile(r"instruments[A-Za-z0-9]{6}\.ktrace")


def _preflight():
    sys.path.insert(0, str(ROOT / "scripts"))
    try:
        from oa_workspace import preflight
    finally:
        sys.path.pop(0)
    preflight(task="metal", expected_bytes=6_000_000_000)


def _temp_dir():
    # The Instruments service can ignore the TMPDIR supplied to xcrun.
    path = Path(subprocess.check_output(
        ["/usr/bin/getconf", "DARWIN_USER_TEMP_DIR"], text=True, timeout=5).strip())
    if not path.is_absolute() or not path.is_dir() or path.stat().st_uid != os.getuid():
        raise OSError("Unverified Instruments temporary directory")
    return path.resolve()


def _names(root):
    return {name for name in os.listdir(root) if NAME.fullmatch(name)}


def _identity(s):
    if not stat.S_ISREG(s.st_mode) or s.st_nlink != 1 or s.st_uid != os.getuid():
        raise OSError("Unverified trace owner, link count or file type")
    return s.st_dev, s.st_ino, s.st_birthtime


def _open_by(path, pid):
    # A name and plausible timestamps alone are not evidence of ownership.
    query = ["/usr/sbin/lsof", "-nP", "-Fp"]
    if pid is not None:
        query.extend(["-a", "-p", str(pid)])
    result = subprocess.run(query + [str(path)], capture_output=True, timeout=5)
    if result.stderr:
        return False
    if pid is None:
        return result.returncode == 1 and not result.stdout
    owners = {line for line in result.stdout.splitlines() if line.startswith(b"p")}
    return result.returncode == 0 and owners == {f"p{pid}".encode()}


def _stop(proc):
    if proc is not None and proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def _terminated(sig, _frame):
    raise SystemExit(128 + sig)


class Capture:
    def __init__(self, folder):
        self.folder = Path(folder).absolute()
        self.process = None
        self.observer = None
        self.stop = threading.Event()
        self.linked = None
        self.observed = None
        self.pid = None
        self.ended = None
        self.exit = contextlib.ExitStack()

    def __enter__(self):
        _preflight()
        if self.folder.resolve() != self.folder or not self.folder.is_relative_to(ROOT / ".tools/tmp"):
            raise ValueError(f"Trace destination must be inside the project temporary directory: {self.folder}")
        self.folder.mkdir(exist_ok=True)
        if os.path.lexists(self.folder / "metal.json") or os.path.lexists(self.folder / "metal-review.json"):
            raise FileExistsError(self.folder / "metal.json")
        self.tmp = _temp_dir()
        self.work = Path(tempfile.mkdtemp(prefix=".oa-metal-", dir=self.folder))
        self.owner = self.work.stat()
        self.exit.callback(self._release_local)
        try:
            if threading.current_thread() is threading.main_thread() and signal.getsignal(signal.SIGTERM) == signal.SIG_DFL:
                prior = signal.signal(signal.SIGTERM, _terminated)
                self.exit.callback(signal.signal, signal.SIGTERM, prior)
            (self.work / "owner.json").write_text(json.dumps({"pid": os.getpid(), "started": time.time()}))
        except BaseException:
            self.__exit__(*sys.exc_info())
            raise
        return self

    def start(self, pid, duration):
        # Called from the field clock watcher in release_probe; keep preflight
        # and signal handling on the main thread, before the game starts.
        if self.pid is not None or not isinstance(pid, int) or pid <= 0:
            raise ValueError("Invalid or repeated Metal capture")
        self.pid = pid
        self.before = _names(self.tmp)
        self.started = time.time()
        self.process = subprocess.Popen([
            "xcrun", "xctrace", "record", "--no-prompt", "--template", "Metal System Trace",
            "--output", self.work / "gpu.trace", "--time-limit", duration, "--attach", str(pid)])
        self.observer = threading.Thread(target=self._observe, name="oa-metal-owner", daemon=True)
        self.observer.start()

    def _observe(self):
        # Validate a live file descriptor, not just another trace in the same
        # user's system directory. Never read or claim another recording.
        try:
            attempts = 0
            while not self.stop.wait(.5) and self.process.poll() is None:
                new = _names(self.tmp) - self.before
                if len(new) > 1:
                    return
                if new:
                    path = self.tmp / next(iter(new))
                    identity = _identity(path.lstat())
                    if not self.started - .25 <= identity[2] <= self.started + 8:
                        return
                    # For later inspection only. Never authorize unlinking
                    # from a timestamp or a name in a diagnostic report.
                    self.observed = dict(name=path.name, device=identity[0],
                                         inode=identity[1], created=identity[2])
                    attempts += 1
                    if _open_by(path, self.process.pid) and self.process.poll() is None:
                        if identity == _identity(path.lstat()):
                            self.linked = (path, identity)
                        return
                    # DTServiceHub can write the entire trace before the
                    # xctrace parent opens it for processing. Continue sparse
                    # checks while the original recorder is alive.
                    if attempts >= 2 and self.stop.wait(2.5):
                        return
        except (OSError, subprocess.SubprocessError) as error:
            print("Metal scratch identity unavailable:", error, file=sys.stderr)

    def wait(self, timeout):
        if self.process is None or self.process.wait(timeout=timeout):
            raise RuntimeError(f"No valid Metal capture for {self.folder}")
        self.ended = time.time()

    def finish(self, timeout=180):
        from swarm_march import metal_time
        if self.ended is None:
            self.wait(timeout)
        result = metal_time(self.work, self.pid)
        # Exclusive publication after complete export. Never overwrite another run.
        os.link(self.work / "metal.json", self.folder / "metal.json")
        return result

    def _release_external(self):
        new = _names(self.tmp) - self.before
        if not new:
            return
        if self.linked is None or new != {self.linked[0].name}:
            raise OSError("No unique live descriptor matched this xctrace process")
        path, identity = self.linked
        s = path.lstat()
        if (_identity(s) != identity or not self.started - .25 <= s.st_mtime <= (self.ended or time.time()) + .25
                or not _open_by(path, None)):
            raise OSError("Trace changed or still in use")
        fd = os.open(self.tmp, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            current = os.stat(path.name, dir_fd=fd, follow_symlinks=False)
            if _identity(current) != identity or current.st_ctime_ns != s.st_ctime_ns:
                raise OSError("Trace replaced during cleanup")
            os.unlink(path.name, dir_fd=fd)
            print("Metal scratch bytes released", s.st_size, flush=True)
        finally:
            os.close(fd)

    def __exit__(self, exc_type, exc, tb):
        with self.exit:
            self.stop.set()
            _stop(self.process)
            if self.observer is not None and self.observer.ident is not None:
                self.observer.join()
            if self.process is not None:
                try:
                    self._release_external()
                except (OSError, subprocess.SubprocessError) as error:
                    # Fail closed for system data. Leave diagnostic evidence
                    # alongside the result for a subsequent manual review.
                    print("Metal scratch retained:", error, file=sys.stderr)
                    with (self.folder / "metal-review.json").open("x") as log:
                        json.dump(dict(pid=self.pid, recorder=self.process.pid, started=self.started,
                                       ended=self.ended, observed=self.observed,
                                       linked=self.linked is not None, reason=str(error)), log)

    def _release_local(self):
        if self.work.resolve() != self.work or not os.path.samestat(self.owner, self.work.lstat()):
            raise OSError("Metal staging directory was replaced")
        shutil.rmtree(self.work)
