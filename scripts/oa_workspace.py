#!/usr/bin/env python3
"""POSIX supervisor for disposable Outpost Aster work. Persistent outputs live outside the lease."""
import argparse
import contextlib
import fcntl
import json
import math
import os
from pathlib import Path
import re
import shutil
import signal
import stat
import subprocess
import sys
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
GB = 1_000_000_000
BUSY = 75


def task_name(value):
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]{0,79}", value):
        raise ValueError("Invalid task name")
    return value


def size(path, review=None):
    """Count allocated bytes, including independent APFS clones, never follow links."""
    total = 0
    stack = [path]
    while stack:
        folder = stack.pop()
        try:
            with os.scandir(folder) as entries:
                for entry in entries:
                    try:
                        if review is not None and (entry.name.startswith((".oa-metal-", ".oa-probe-")) or
                                                   entry.name.endswith((".trace", ".ktrace")) or entry.name == "metal-review.json"):
                            review.append(entry.path)
                        if entry.is_dir(follow_symlinks=False):
                            stack.append(entry.path)
                        else:
                            total += entry.stat(follow_symlinks=False).st_blocks * 512
                    except FileNotFoundError:
                        continue
        except FileNotFoundError:
            continue
    return total


def active(group):
    if not group:
        return False
    try:
        os.killpg(group, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        pass
    return True


def checked(path):
    if path.resolve() != path:
        raise OSError("Symlink in workspace path: " + str(path))
    return path


def lock(path, flags):
    fd = os.open(path, flags | os.O_NOFOLLOW, 0o600)
    try:
        meta = os.fstat(fd)
        if not stat.S_ISREG(meta.st_mode) or meta.st_nlink != 1 or meta.st_uid != os.getuid():
            raise OSError("Unsafe lock file")
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return fd
    except BaseException:
        os.close(fd)
        raise


class Workspace:
    def __init__(self, root=ROOT, config=None):
        self.root = root.resolve()
        self.tmp = checked(self.root / ".tools/tmp")
        self.registry = checked(self.root / ".tools/oa-state")
        if config is None:
            config = json.loads((self.root / "scripts/oa_workspace.json").read_text())
        self.warn, self.limit, self.reserve, self.interval = (
            config[k] for k in ("task_warning_gb", "project_target_gb", "reserve_gb", "interval_seconds"))
        if any(not isinstance(n, (int, float)) or not math.isfinite(n) or n <= 0
               for n in (self.warn, self.limit, self.reserve, self.interval)) or self.interval > 300:
            raise ValueError("Positive disk limits and a check interval of at most 300 seconds required")

    @contextlib.contextmanager
    def serialized(self):
        checked(self.registry).mkdir(parents=True, exist_ok=True)
        fd = os.open(self.registry / "registry.lock", os.O_RDWR | os.O_NOFOLLOW | os.O_CREAT, 0o600)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX)
            yield
        finally:
            os.close(fd)

    @contextlib.contextmanager
    def task_lock(self, task):
        checked(self.registry).mkdir(parents=True, exist_ok=True)
        guard = lock(self.registry / ("task-" + task_name(task) + ".lock"), os.O_CREAT | os.O_RDWR)
        try:
            yield guard
        finally:
            os.close(guard)

    def usage(self, review=None):
        checked(self.tmp)
        tasks = {}
        if self.tmp.is_dir():
            for child in self.tmp.iterdir():
                try:
                    if child.is_symlink():
                        continue
                    tasks[child.name] = size(child, review) if child.is_dir() else child.stat().st_blocks * 512
                except FileNotFoundError:
                    pass
        return dict(free=shutil.disk_usage(self.root).free, total=sum(tasks.values()), tasks=tasks,
                    large_tasks=[name for name, amount in tasks.items() if amount > self.warn * GB])

    def _remove(self, ident, info):
        # The registry is never a source of arbitrary paths. Reconstruct the
        # only legal path and check both the directory identity and owner token.
        if not re.fullmatch("[0-9a-f]{32}", ident):
            raise ValueError("Invalid lease")
        folder = checked(self.tmp / task_name(info["task"]) / ("run-" + ident))
        if active(info["pgid"]):
            raise OSError("Child process group still active")
        if folder.exists():
            st = folder.lstat()
            owner = checked(folder / ".oa-owner")
            if ((st.st_dev, st.st_ino, st.st_uid) != (info["device"], info["inode"], os.getuid())
                    or not owner.is_file() or owner.read_text() != ident):
                raise OSError("Changed or unmarked scratch directory")
            if not shutil.rmtree.avoids_symlink_attacks:
                raise OSError("Safe rmtree unavailable")
            shutil.rmtree(folder)
        (self.registry / (ident + ".json")).unlink()
        with contextlib.suppress(OSError):
            folder.parent.rmdir()

    def leases(self, clean=False):
        result = {"active": [], "orphan": [], "removed": [], "protected": [], "promised": 0}
        checked(self.registry)
        if not self.registry.exists():
            return result
        for path in self.registry.glob("*.json"):
            ident = path.stem
            if not re.fullmatch("[0-9a-f]{32}", ident):
                continue
            fd = None
            try:
                try:
                    fd = lock(path, os.O_RDONLY)
                except BlockingIOError:
                    pass
                data = json.loads(checked(path).read_text())
                if (data["id"] != ident or data["version"] != 1 or type(data["pgid"]) != int
                        or data["pgid"] < 0 or type(data["expected"]) != int or data["expected"] < 0
                        or not math.isfinite(data.get("extra", 0)) or data.get("extra", 0) < 0):
                    raise ValueError("Invalid record")
                task = task_name(data["task"])
                if fd is None or active(data["pgid"]):
                    result["active"].append(ident)
                    same_operation = ident == os.getenv("OA_RUN_ID") and data["pgid"] == os.getpgrp()
                    if same_operation:
                        result["extra"] = data.get("extra", 0)
                    else:
                        folder = checked(self.tmp / task / ("run-" + ident))
                        result["promised"] += max(0, data["expected"] - size(folder))
                elif clean:
                    self._remove(ident, data)
                    result["removed"].append(ident)
                else:
                    result["orphan"].append(ident)
            except (OSError, KeyError, TypeError, ValueError) as exc:
                result["protected"].append([ident, str(exc)])
            finally:
                if fd is not None:
                    os.close(fd)
        return result

    def _check(self, task, expected, extra=0, running=False):
        if not isinstance(expected, int) or expected < 0:
            raise ValueError("Invalid reservation")
        # Only abandoned, registered, unlocked leases are reclaimable.
        state = self.leases(clean=True)
        if state["removed"] or state["protected"]:
            print("OA cleanup", state, file=sys.stderr, flush=True)
        usage = self.usage()
        amount = usage["tasks"].get(task_name(task), 0)
        if amount + expected > self.warn * GB:
            print(f"OA warning: {task} {(amount + expected)/GB:.2f} GB including reservation", file=sys.stderr)
        pending = expected + (0 if running else state["promised"])
        # A check inside a supervised command shares only that process group's
        # temporary exception. It is never inherited by unrelated invocations.
        extra = max(extra, state.get("extra", 0))
        if (usage["free"] - pending < self.reserve * GB
                or usage["total"] + pending > (self.limit + extra) * GB):
            raise OSError(f"OA paused: {usage['free']/GB:.2f} GB free, {usage['total']/GB:.2f} GB temporary, "
                          f"{pending/GB:.2f} GB reserved. Inspect oa_workspace.py status.")
        return usage

    def check(self, task, expected=0):
        with self.serialized():
            return self._check(task, expected)

    @staticmethod
    def save(fd, data):
        os.lseek(fd, 0, os.SEEK_SET)
        buf = json.dumps(data).encode()
        if os.write(fd, buf) != len(buf):
            raise OSError("Incomplete lease record")
        os.ftruncate(fd, len(buf))
        os.fsync(fd)

    def run(self, task, command, expected=0, extra=0, reason=None, guard=None):
        if not command or not math.isfinite(extra) or extra < 0 or (extra and not (reason or "").strip()):
            raise ValueError("A command and justification for any temporary exception are required")
        ident = uuid.uuid4().hex
        folder = checked(self.tmp / task_name(task) / ("run-" + ident))
        destination = checked(self.root / ".tools/results" / task / ident)
        env = dict(os.environ, OA_RUN_ID=ident, OA_TASK_DIR=str(folder), OA_RESULTS_DIR=str(destination),
                   TMPDIR=str(folder), TMP=str(folder), TEMP=str(folder), PYTHONDONTWRITEBYTECODE="1")
        fd, proc, info = None, None, None
        stopped, old = [], {}
        before = None
        created = None
        try:
            for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
                old[sig] = signal.signal(sig, lambda signum, frame: stopped.append(signum))
            with self.serialized():
                before = self._check(task, expected, extra)["free"]
                folder.mkdir(parents=True, mode=0o700)
                st = folder.stat()
                created = st.st_dev, st.st_ino
                (folder / ".oa-owner").write_text(ident)
                fd = lock(self.registry / (ident + ".json"), os.O_CREAT | os.O_EXCL | os.O_RDWR)
                info = dict(version=1, id=ident, task=task, device=st.st_dev, inode=st.st_ino,
                            pgid=0, expected=expected, extra=extra, reason=reason, started=time.time())
                self.save(fd, info)
                if stopped:
                    return 128 + stopped[0]
                inherited = (fd,) if guard is None else (fd, guard)
                proc = subprocess.Popen(command, env=env, start_new_session=True, pass_fds=inherited)
                info["pgid"] = proc.pid
                self.save(fd, info)
            check_at = time.monotonic() + self.interval
            while proc.poll() is None:
                if stopped:
                    return 128 + stopped[0]
                if time.monotonic() >= check_at:
                    with self.serialized():
                        self._check(task, 0, extra, running=True)
                    check_at = time.monotonic() + self.interval
                try:
                    proc.wait(timeout=min(0.5, self.interval))
                except subprocess.TimeoutExpired:
                    pass
            if stopped:
                return 128 + stopped[0]
            return proc.returncode if proc.returncode >= 0 else 128 - proc.returncode
        finally:
            try:
                if proc is not None:
                    finish_group(proc, stopped[0] if stopped else signal.SIGTERM)
                if info is None and created is not None:
                    # No process was started. Never remove an unexpected entry.
                    with self.serialized():
                        st = checked(folder).lstat()
                        if (st.st_dev, st.st_ino) == created:
                            with contextlib.suppress(FileNotFoundError):
                                (folder / ".oa-owner").unlink()
                            folder.rmdir()
                            with contextlib.suppress(OSError):
                                folder.parent.rmdir()
                if info is not None:
                    with self.serialized():
                        self._remove(ident, info)
                    print(f"OA {task} done, free {before/GB:.3f} -> "
                          f"{shutil.disk_usage(self.root).free/GB:.3f} GB", file=sys.stderr)
            finally:
                if fd is not None:
                    os.close(fd)
                for sig, previous in old.items():
                    signal.signal(sig, previous)


def finish_group(proc, sig):
    for action, timeout in ((sig, 8), (signal.SIGKILL, 3)):
        proc.poll()
        if not active(proc.pid):
            return
        with contextlib.suppress(ProcessLookupError):
            os.killpg(proc.pid, action)
        end = time.monotonic() + timeout
        while active(proc.pid) and time.monotonic() < end:
            proc.poll()
            time.sleep(.05)
    proc.poll()


def preflight(task, expected_bytes=0):
    Workspace().check(task, expected_bytes)


def supervise(task, expected_bytes=0, *, exclusive=False):
    """Restart a top-level test entry point once, preserving its arguments and exit status."""
    if os.getenv("OA_RUN_ID") and os.getenv("OA_TASK_DIR"):
        preflight(task, expected_bytes)
        return
    ws = Workspace()
    try:
        with ws.task_lock(task) if exclusive else contextlib.nullcontext() as guard:
            sys.exit(ws.run(task, [sys.executable, "-B", *sys.argv], expected_bytes, guard=guard))
    except BlockingIOError:
        print(f"OA busy: {task}", file=sys.stderr)
        sys.exit(BUSY)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    for name in ("status", "clean", "check", "run"):
        cmd = sub.add_parser(name)
        if name in ("check", "run"):
            cmd.add_argument("--task", required=True, type=task_name)
            cmd.add_argument("--expect-gb", type=float, default=0.)
        if name == "run":
            cmd.add_argument("--extra-gb", type=float, default=0.)
            cmd.add_argument("--reason")
            cmd.add_argument("--exclusive", action="store_true", help="Reject concurrent runs with the same task name")
            cmd.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    ws = Workspace()
    if args.action == "run":
        argv = args.command
        if argv[:1] == ["--"]:
            argv = argv[1:]
        with ws.task_lock(args.task) if args.exclusive else contextlib.nullcontext() as guard:
            return ws.run(args.task, argv, math.ceil(args.expect_gb * GB), args.extra_gb, args.reason, guard)
    if args.action == "check":
        report = ws.check(args.task, math.ceil(args.expect_gb * GB))
    elif args.action == "clean":
        with ws.serialized():
            report = dict(leases=ws.leases(clean=True), **ws.usage())
    else:
        review = []
        report = dict(leases=ws.leases(), **ws.usage(review))
        report["needs_review"] = [str(Path(p).relative_to(ws.tmp)) for p in review]
        for task in report["tasks"]:
            parent = ws.tmp / task
            if parent.is_symlink() or not parent.is_dir():
                continue
            for path in parent.iterdir():
                run = re.fullmatch("run-([0-9a-f]{32})", path.name)
                if run and not (ws.registry / (run[1] + ".json")).is_file():
                    report["needs_review"].append(str(path.relative_to(ws.tmp)))
    print(json.dumps(report, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, OverflowError) as exc:
        print(exc, file=sys.stderr)
        sys.exit(BUSY)
