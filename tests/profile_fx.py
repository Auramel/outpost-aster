"""Paired FX runs. One foreground macOS Release at a time."""
import argparse
import csv
import gzip
import hashlib
import json
import math
import statistics
from pathlib import Path
from swarm_perf import release_run, expected_units, require, NATIVE, SIZE
from profile_r5 import cases


ARSENAL = Path(__file__).with_name("profile_fx04.gd").resolve()
GUNS = ("rifle", "sniper", "launcher", "lmg", "shotgun")


def run(folder, variant, case, diagnostic=False, compact=False, once=False):
    mode = "effects" if case == "effects" else "fixed"
    args = ["--automated", *cases[mode], "--placement", "--stress-count", "125", "--swarm", "--seed", "723"]
    if case == "siege":
        # Natural spawns and starting garrison. Keep the front platform viewpoint.
        args = ["--automated", *cases["march"], "--fx-siege", "--seed", "723"]
        args[args.index("--seconds") + 1] = "120"
    if case == "operator":
        args += ["--fx-fire"]
    if case == "arsenal":
        args += ["--fx-arsenal", str(ARSENAL)]
    if compact:
        args += ["--compact"]
    for attempt in range(1, 2 if once else 4):
        out = folder / f"{variant}-{case}-{attempt}"
        require(not out.with_suffix(".json").exists(), "use unique labels")
        release_run(folder.parent / (variant[0]+".pck"), out, "render_probe.gd", args)
        data = json.loads(out.with_suffix(".json").read_text())
        require(not data["errors"] and data["status"] == 0, str(data["errors"][:3]))
        if case == "effects":
            lines = out.with_suffix(".log").read_text().splitlines()
            if "ASTER FOCUS true" not in lines:
                print(out.name, "excluded (focus)", flush=True)
                continue
            rows = [json.loads(s.removeprefix("ASTER ISOLATE ")) for s in lines if s.startswith("ASTER ISOLATE ")]
            require(len(rows) == 1, "missing isolation")
            out.with_suffix(".layers").write_text(json.dumps(rows[0]))
            print(out.name, "layers", len(rows[0]), flush=True)
            return
        require(len(data["runs"]) == 1, "interrupted or missing measurement")
        r, = data["runs"]
        if not diagnostic and not r["focused"]:
            print(out.name, "excluded (focus)", flush=True)
            if not once:
                continue
            diagnostic = True
        f = r["fixture"]
        size, modes = ("(1152, 648)", (0,)) if compact else (SIZE, (3, 4))
        require(r["display"] == size and r["window_mode"] in modes and
                r["screen"] == SIZE and r["gpu_buffers"] == NATIVE and
                r["max_fps"] == r["vsync"] == 0 and not r["lost"]
                and f["driver"] == "metal" and f["renderer"] == "forward_plus" and f["arch"] == "arm64"
                and "M4" in f["gpu"] and f["quality"] == 2 and
                f["audio"].lower() in ("coreaudio","core audio") and f["hz"] == 60 and
                f["time_scale"] == 1 and r["seconds"] >= 16 and r["seed"] == 723, "conditions")
        if case == "siege":
            require(f["mounts"] == [6, 0, 1, 0] and f["t5"] == 0 and r["seconds"] >= 120
                    and sum(r["shots"]) > 0, "unexpected starting garrison or no contact")
        else:
            require(f["ground"] == 125 and f["air"] == 40 and f["units"] == expected_units(125) + [0, 0, 0, 0] and
                    len(r["per_mount"]) == 30 and min(r["per_mount"].values()) > 0 and
                    f["drones"] == 10 and f["engineers"] == 6, "unexpected fixture or missing gun")
        if case == "arsenal":
            ev = r["operator_events"]
            require([ev[k] for k in GUNS] == [14, 1, 1, 78, 5] and
                    [ev[k] for k in ("frag", "pulse", "repair", "slash", "stab")] == [1, 1, 8, 1, 1] and
                    ev["mounts_during_lmg"] > 0 and min(s["fov"] for s in r["samples"]) < 56,
                    f"incomplete operator sequence {ev}")
            r["operator_rounds"] = sum(ev[k] for k in GUNS)
            data["arsenal_sha256"] = hashlib.sha256(ARSENAL.read_bytes()).hexdigest()
            out.with_suffix(".json").write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n")
        elif case == "operator":
            require(r["operator_rounds"] > 70 and min(s["fov"] for s in r["samples"]) < 79, "no ADS or burst")
        else:
            require(all(s["kick"] == 0 and s["fov"] == 79 for s in r["samples"]), "unexpected input")
        # Diagnostic windows are kept separate and cannot enter a foreground report.
        out.with_suffix(".diagnostic" if diagnostic else ".ok").touch()
        print(out.name, round(r["fps"],2), round(r["ms"],3), "ms",r.get("operator_rounds",0),flush=True)
        return
    raise ValueError("no focused window")


def report(folder, dest, diagnostic=False):
    dest.mkdir(parents=True, exist_ok=True)
    records, guns, layers, samples = [], [], [], []
    with gzip.open(dest / "frames.csv.gz", "wt") as stream:
        stream.write("id,frame,ms,physics_ticks\n")
        for path in sorted(folder.glob("*.diagnostic" if diagnostic else "*.ok")):
            data = json.loads(path.with_suffix(".json").read_text())
            r, = data["runs"]
            require(diagnostic or r["focused"], "unfocused window in foreground report")
            dt = r["frame_ms"]
            for i,(ms,ticks) in enumerate(zip(dt,r["tick_counts"])):
                stream.write(f"{path.stem},{i},{ms},{ticks}\n")
            ranked = sorted(dt)
            low = 1000/statistics.mean(ranked[-math.ceil(len(dt)/100):])
            guns.append(dict(id=path.stem, **r["per_mount"]))
            samples.extend(dict(id=path.stem, **s) for s in r["samples"])
            rec = dict(id=path.stem, focused=r["focused"], seconds=r["seconds"], warmup=r["warmup"],
                       **{f"t{i+1}": n for i, n in enumerate(r["shots"])},
                       probe=data["probe_sha256"],operator=r.get("operator_rounds",0),
                       shots=sum(r["per_mount"].values()), fps=r["fps"],ms=statistics.mean(dt),low=low,
                       p95=ranked[math.ceil(.95*len(dt))-1],p99=ranked[math.ceil(.99*len(dt))-1],
                       over50=sum(m>50 for m in dt),over100=sum(m>100 for m in dt),
                       rss=max(v for _,v in data["rss_mib"]),draws=r["draws"],geometry=r["primitives"])
            for key in ["view_cpu","view_gpu","physics_ms","renderer_mib","near","active"]:
                rec[key]=statistics.mean(s[key] for s in r["samples"])
            rec.update(window=r["display"], median=statistics.median(dt), maximum=ranked[-1],
                       arsenal=data.get("arsenal_sha256", ""), **r.get("operator_events", {}))
            records.append(rec)
    for path in sorted(folder.glob("*.layers")):
        for name,count,ms,draws,primitives,objects in json.loads(path.read_text()):
            layers.append(dict(id=path.stem,disabled=name,ms=ms,draws=draws,primitives=primitives,objects=objects))
    for label,rows in [("runs",records),("mounts",guns),("layers",layers),("samples",samples)]:
        if not rows:
            continue
        with (dest/(label+".csv")).open("w") as stream:
            writer=csv.DictWriter(stream,fieldnames=list(dict.fromkeys(k for row in rows for k in row)),lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)
    for r in records:
        print(r["id"],*[round(r[k],3) for k in ("ms","fps","p95","p99","low","rss","view_cpu","view_gpu","draws","operator","shots")])


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("folder", type=Path)
    cli.add_argument("sequence", nargs="*", help="A1-fixed A1-siege B1-operator B1-arsenal B1-effects ...")
    cli.add_argument("--out",type=Path)
    cli.add_argument("--diagnostic", action="store_true", help="Separate series allowing inactive windows")
    cli.add_argument("--compact", action="store_true", help="1152x648 window, native 3440x1440 buffers")
    cli.add_argument("--once", action="store_true", help="Keep focus losses as diagnostics instead of retrying")
    opts=cli.parse_args()
    folder=opts.folder.resolve()
    folder.mkdir(parents=True,exist_ok=True)
    for item in opts.sequence:
        run(folder,*item.split("-"), diagnostic=opts.diagnostic, compact=opts.compact, once=opts.once)
    if opts.out:
        report(folder,opts.out,opts.diagnostic)
