"""Light macOS observer for the Release soak. No stack capture and no argv on disk."""
import csv
import ctypes as C
import os
from pathlib import Path
import subprocess
import time

# SDK sys/resource.h, sys/proc_info.h and sys/sysctl.h. Versions are explicit.
class Usage(C.Structure):
    _fields_ = [("uuid", C.c_ubyte*16)] + [(n,C.c_uint64) for n in
        "user system package interrupts pageins wired rss footprint start stop child_user child_system "
        "child_package child_interrupts child_pageins child_elapsed read written".split()]


class Task(C.Structure):
    _fields_ = [("times",C.c_uint64*6)] + [(n,C.c_int32) for n in
        "policy faults pageins cow sent received mach unix switches threads running priority".split()]


class Swap(C.Structure):
    _fields_ = [("total",C.c_uint64), ("avail",C.c_uint64), ("used",C.c_uint64),
                ("page_size",C.c_uint32), ("encrypted",C.c_int32)]


class Sensors:
    def __init__(self):
        self.lib = C.CDLL("/usr/lib/libproc.dylib")
        self.os = C.CDLL("/usr/lib/libSystem.B.dylib")
        self.lib.proc_pidinfo.argtypes = [C.c_int,C.c_int,C.c_uint64,C.c_void_p,C.c_int]
        self.lib.proc_pid_rusage.argtypes = [C.c_int,C.c_int,C.c_void_p]
        self.os.sysctlbyname.argtypes = [C.c_char_p,C.c_void_p,C.c_void_p,C.c_void_p,C.c_size_t]
        self.usage = Usage()
        self.task = Task()
        self.swap = Swap()
        self.pressure = C.c_int()
        # NSProcessInfo.thermalState is a severity level, not temperature.
        self.foundation = C.CDLL("/System/Library/Frameworks/Foundation.framework/Foundation")
        objc = C.CDLL("/usr/lib/libobjc.A.dylib")
        objc.sel_registerName.restype = objc.objc_getClass.restype = C.c_void_p
        send = C.CFUNCTYPE(C.c_void_p, C.c_void_p, C.c_void_p)(("objc_msgSend",objc))
        self.info = send(objc.objc_getClass(b"NSProcessInfo"), objc.sel_registerName(b"processInfo"))
        self.thermal = objc.sel_registerName(b"thermalState")
        self.read_thermal = C.CFUNCTYPE(C.c_long,C.c_void_p,C.c_void_p)(("objc_msgSend",objc))

    def sysctl(self, name, obj):
        length = C.c_size_t(C.sizeof(obj))
        return self.os.sysctlbyname(name,C.byref(obj),C.byref(length),None,0)==0 and length.value==C.sizeof(obj)

    def sample(self, pid):
        u,t = self.usage,self.task
        if self.lib.proc_pid_rusage(pid,2,C.byref(u)) != 0:
            return {}
        info = self.lib.proc_pidinfo(pid,4,0,C.byref(t),C.sizeof(t)) == C.sizeof(t)
        return dict(rss=u.rss, footprint=u.footprint, wired=u.wired, user_ticks=u.user,
                    system_ticks=u.system, pageins=u.pageins, bytes_read=u.read, bytes_written=u.written,
                    faults=t.faults if info else None, switches=t.switches if info else None,
                    threads=t.threads if info else None, running=t.running if info else None,
                    pressure=self.pressure.value if self.sysctl(b"kern.memorystatus_vm_pressure_level",self.pressure) else None,
                    swap=self.swap.used if self.sysctl(b"vm.swapusage",self.swap) else None,
                    thermal=self.read_thermal(self.info,self.thermal))


def background(pid):
    # This aggregate is deliberately coarse. Never log application or document names.
    result = dict(another_game=0, game_pct=0., window_pct=0., metal_pct=0., audio_pct=0.,
                  kernel_pct=0., other_peak_pct=0., observer_pct=0.)
    listing = subprocess.check_output(["ps","-A","-o","pid=,%cpu=,comm="], text=True, errors="replace", timeout=5)
    for line in listing.splitlines():
        fields = line.strip().split(None,2)
        if len(fields) != 3:
            continue
        who, load, name = int(fields[0]), float(fields[1]), Path(fields[2]).name
        if who == pid:
            result["game_pct"] += load
        elif who == os.getpid():
            result["observer_pct"] += load
        elif name in ("Godot", "Форпост Астер", "xctrace", "Measure"):
            result["another_game"] += 1
        elif name == "WindowServer":
            result["window_pct"] += load
        elif "MTLCompiler" in name or "Metal" in name:
            result["metal_pct"] += load
        elif name == "kernel_task":
            result["kernel_pct"] += load
        elif "audio" in name.lower():
            result["audio_pct"] += load
        else:
            result["other_peak_pct"] = max(result["other_peak_pct"],load)
    return result


def watch(proc, output, timeout):
    sensors = Sensors()
    start = previous = time.monotonic()
    next_scan = start
    writer = None
    with output.open("x", newline="") as stream:
        while proc.poll() is None:
            now = time.monotonic()
            if now - start > timeout:
                raise TimeoutError("Soak timeout")
            row = dict(epoch=round(time.time(),6), monotonic=round(now,6),
                       gap_ms=round((now-previous)*1e3,3))
            previous = now
            sample = sensors.sample(proc.pid)
            if sample:
                row.update(sample)
                if now >= next_scan:
                    row.update(background(proc.pid))
                    next_scan = now + 5.
                row["sample_us"] = round((time.monotonic()-now)*1e6)
                if writer is None:
                    writer = csv.DictWriter(stream,fieldnames=row.keys(),lineterminator="\n")
                    writer.writeheader()
                writer.writerow(row)
                stream.flush()
            elif now - start > 2 and proc.poll() is None and not writer:
                raise RuntimeError("Cannot sample process memory")
            try:
                proc.wait(timeout=max(.001,now + .25 - time.monotonic()))
            except subprocess.TimeoutExpired:
                continue


if __name__ == "__main__":
    sensors = Sensors()
    row = sensors.sample(os.getpid())
    print(row,background(os.getpid()))
    if not row or row["rss"] <= 0 or row["thermal"] not in range(4):
        raise SystemExit(1)
