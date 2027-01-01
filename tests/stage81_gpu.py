"""Serial Release diagnostics for stage 8.1. Requires the matching release dylib.

From the project root (or omit the outer command for automatic supervision):

python3 -B scripts/oa_workspace.py run --task high81 --expect-gb 4 -- \
 python3.13 -B tests/stage81_gpu.py budget --cases air/1500/71 ground/1500/71 air/3000/71 --freeze
python3.13 -B tests/stage81_gpu.py budget --reuse --cases air/1500/71 \
 --trace full swarm swarm_color swarm_shadows ao shadows
python3.13 -B tests/stage81_gpu.py budget --reuse --cases low/air/1500/71 --freeze low100

Each series keeps exactly one diagnostic pack under .tools/tmp/high81/SERIES
for explicit --reuse. Raw windows and cumulative reports are atomically saved
under .tools/results/high81/SERIES. After review use SERIES --release-pack.
Separate live windows, profiled windows and stopped poses. Positive savings
mean less time with that effect removed. Costs overlap and cannot be summed.
Metal lane medians use only observed frames. Blank cells indicate missing
data. Channel deltas require full coverage in both windows.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

import garrison_measure as gm
import stage8
import stage8_report as report
from stage81_gpu_metal import comparable, summarize, with_channels

ROOT = gm.ROOT
BASE = ROOT / ".tools/tmp/high81"
RESULTS = ROOT / ".tools/results/high81"
sys.path.insert(0, str(ROOT / "scripts"))
from oa_workspace import Workspace, checked, preflight, supervise, task_name, size

# Remove one representation or effect at a time. "maps" and "unlit" preserve
# culling and material assignment per page, including the transparent wings.
LIVE = ("full swarm swarm_color swarm_shadows wings maps unlit sun sun_shadows "
        "lamps local_shadows shadows cascade shafts ao glow film fog dust fx crew").split()
STILL = LIVE + "aa ao_aa no_depth texture particles map fortress crew_weapons weapon low100".split()
DEFAULT = [x for x in STILL if x not in ("low100", "full")]
IDLE = {"empty", "open", "inside"}
FIELD = {"mixed", "heavy"}
LABEL = "B19"
SOURCE = Path(__file__).with_suffix(".gd.inc")


def instrument(project):
    # Includes stage8.instrument, the five G15 samples and ammunition ledgers.
    gm.instrument(project)
    (project / "stage81_gpu.gd").write_bytes(SOURCE.read_bytes())
    meter = project / "stage8_meter.gd"
    gm.inject(meter, [
        ("var _crew_game: Node", 'var gpu81 := preload("res://stage81_gpu.gd").new()\nvar _crew_game: Node'),
        ("_crew_fixture = _crew_read()", "_crew_fixture = _crew_read()\n\tgpu81.setup(scene, _crew_sim)"),
        ("\n\t_crew_edge()\n", "\n\t_crew_edge()\n\tgpu81.edge()\n"),
        ("func _exit_tree() -> void:", "func _exit_tree() -> void:\n\tgpu81.report()"),
    ])
    # The scene updates its celestial and fixture visibilities with the clock.
    # Restrict the diagnostic masks to the isolated world, beyond game logic.
    gm.inject(project / "scripts/daylight.gd", [
        ("var _sun := DirectionalLight3D.new()", "var gpu81_sun := true\nvar gpu81_lamps := true\nvar _sun := DirectionalLight3D.new()"),
        ("_sun.visible = _sun.light_energy >", "_sun.visible = gpu81_sun and _sun.light_energy >"),
        ("light.visible = true", "light.visible = gpu81_lamps"),
    ])
    stop = "\n\t_shutdown.call_deferred()\n\nfunc _shutdown()"
    finish = "\n\tawait get_tree().root.get_child(0).meter.gpu81.finish()"
    gm.inject(project / "scripts/swarm_battle.gd", [(stop, finish + stop)])
    close = "\n\tgame._close_match.call_deferred()"
    gm.inject(project / "stage8_idle.gd", [(close, finish + close)])

    # Isolate the texture fetches on opaque pages. No change to either cull
    # mode, depth policy, winding, vertex positions or transparency classes.
    source = (project / "scripts/swarm_finish.gdshaderinc").read_text()
    for name in ("paint", "detail", "finish", "occlusion"):
        tap = f"texture({name}, UV)"
        if source.count(tap) != 1:
            raise ValueError(f"Check diagnostic material: {tap}")
        source = source.replace(tap, "vec4(0.5, 0.5, 1.0, 1.0)" if name == "detail" else "vec4(0.5)")
    for name in ("joint", "shell"):
        text = (project / f"scripts/swarm_{name}.gdshader").read_text()
        include = '#include "res://scripts/swarm_finish.gdshaderinc"'
        if text.count(include) != 1:
            raise ValueError(f"Unexpected shader include in {name}")
        (project / f"gpu81_{name}.gdshader").write_text(text.replace(include, source))


def inputs():
    files = ("stage81_gpu.py", SOURCE.name, "stage81_gpu_metal.py")
    return dict(tool=gm.digest(Path(gm.probe.ENGINE)), harness=gm.harness(),
                sources=gm.fingerprint(ROOT), driver={f: gm.digest(ROOT/"tests"/f) for f in files},
                head=subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip())


def atomic(path, data):
    tmp = path.with_suffix(path.suffix + ".partial")
    if path.suffix == ".csv":
        report.write_csv(tmp, data)
    else:
        tmp.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n")
    tmp.replace(path)


def pack_digest(pack):
    app = checked(pack / "Measure.app")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    subprocess.run(["codesign", "--verify", "--strict",
                    app / "Contents/Frameworks/libaster.template_release.dylib"], check=True)
    return gm.package(app)


def prepare(folder, out, reuse):
    pack = checked(folder / LABEL / "pack")
    meta = out / "pack.json"
    if reuse:
        saved = json.loads(checked(meta).read_text())
        if saved["inputs"] != inputs() or saved["pack"] != pack_digest(pack):
            raise ValueError("Engine, sources, drivers or signed pack changed. Use a fresh series.")
        return saved
    if folder.exists() or out.exists():
        raise FileExistsError("Use a new label or --reuse for a verified pack")
    stage8.wait_for_idle()
    before = inputs()
    scratch = checked(Path(os.environ["OA_TASK_DIR"]) / "pack")
    gm.probe.build(scratch, instrument, disposable=True)
    if inputs() != before:
        raise ValueError("Inputs changed during diagnostic export")
    saved = {"inputs": before, "pack": pack_digest(scratch)}
    out.mkdir(parents=True)
    (out / LABEL).mkdir()
    for name in ("import.log", "export.log"):
        (scratch / name).rename(out / name)
    pack.parent.mkdir(parents=True)
    scratch.rename(pack)
    atomic(meta, saved)
    return saved


def release_pack(folder, out):
    # Release only this named export, even if the working sources have moved
    # on. Never remove raw measurements or unfamiliar top-level entries.
    pack = checked(folder / LABEL / "pack")
    saved = json.loads(checked(out / "pack.json").read_text())
    if (pack_digest(pack) != saved["pack"] or not shutil.rmtree.avoids_symlink_attacks
            or set(p.name for p in pack.iterdir()) - {"Measure.app", "progress.txt"}):
        raise ValueError("Unknown or modified diagnostic pack")
    amount = size(pack)
    shutil.rmtree(pack)
    for path in (pack.parent, folder):
        if not any(path.iterdir()):
            path.rmdir()
    print("Released diagnostic pack bytes:", amount, "results:", out)


def specification(text):
    parts = text.split("/")
    if len(parts) == 3:
        parts.insert(0, "high")
    quality, case, n, key = parts
    n, key = int(n), int(key)
    if (quality not in ("high", "low") or case not in IDLE | FIELD | {"ground", "air"}
            or key not in (71, 83, 101) or n not in ((0,) if case in IDLE else (500, 1500, 3000))):
        raise ValueError("Expected [high|low/]scene/n/key")
    return quality, case, n, key


def snapshot_order(variants):
    # Adjacent full controls expose drift and failed restoration. No raw
    # interval, including a long frame, is removed from a timed sample.
    sequence = ["full"]
    for i, name in enumerate(variants, 1):
        sequence.append(name)
        if i % 4 == 0:
            sequence.append("full")
    if sequence[-1] != "full":
        sequence.append("full")
    return sequence


def plan(args):
    for spec in args.cases:
        q, case, _, _ = spec
        if args.freeze is not None:
            if case in FIELD:
                raise ValueError("Frozen poses require air, ground or an idle scene")
            variants = args.freeze or (["low100"] if q == "low" else DEFAULT)
            if (("low100" in variants and q != "low") or "full" in variants or
                    (q == "low" and variants != ["low100"]) or len(set(variants)) != len(variants)):
                raise ValueError("Use High for ablations or Low for low100. Full controls are inserted automatically.")
            yield spec, "still", "full", snapshot_order(variants)
        for group, variants in (("live", args.live), ("metal", args.trace)):
            if not variants:
                continue
            if q == "low" and set(variants) != {"full"}:
                raise ValueError("Only unmodified Low is recorded live")
            if len(set(variants)) != len(variants):
                raise ValueError("Duplicate diagnostic variants")
            for variant in ["full", *(v for v in variants if v != "full")]:
                yield spec, group, variant, []


def validate_state(state, quality, variant):
    low = quality == "low"
    native = not low or variant == "low100"
    aa = 0 if low or variant in ("aa", "ao_aa", "no_depth") else 6
    expect = dict(viewport="(3440, 1440)", internal="(3440, 1440)" if native else "(1892, 792)",
                  upscale=int(not native), aa=aa)
    if (state["variant"] != variant or not state["focus"] or state["hz"] != 60
            or state["scale"] != 1 or state["cap"] or state["vsync"] or state["buffers"] != expect
            or state["ssao"] != (not low and variant not in ("ao", "ao_aa", "no_depth"))
            or state["depth"] != (not low and variant != "no_depth")
            or state["ssr"] or state["ssil"] or state["volumetric"]
            or state["glow"] != (not low and variant != "glow")
            or state["fog"] != (variant != "fog")
            or state["sun_shadow"] != (not low and variant not in ("sun_shadows", "shadows"))
            or (variant == "sun" and state["sun"]) or (variant == "lamps" and state["lamps"])
            or (variant in ("local_shadows", "shadows") and state["local_shadow"])
            or (variant == "cascade" and state["cascades"] != 0)
            or (variant == "full" and state["changes"])):
        raise ValueError(f"Incorrect rendering state: {state}")


def stopped(record, quality):
    end = record["edges"][-1]
    result = []
    for state in record["shots"]:
        variant = state["variant"]
        validate_state(state, quality, variant)
        fixed = ("step", "pending", "clock", "eye", "fov", "far", "storm", "swarm")
        if (len(state["raw"]) != record["intervals"] or any(state[k] != end[k] for k in fixed)
                or (variant == "full" and any(state[k] != end[k] for k in
                    ("sun", "cascades", "shadow_range", "lamps", "local_shadow", "film", "lod", "texture_bias")))):
            raise ValueError("Changed pose, settings, camera or sample count")
        stats = report.distribution(state["raw"])
        result.append(dict(variant=variant, changes=state["changes"], wall_ms=stats["p50"],
                           mean_ms=1000/stats["fps"], p95=stats["p95"], maximum=stats["maximum"],
                           draws=state["draws"], prim=state["prim"], shadow=state["shadow"],
                           shadow_draws=state["shadow_draws"]))
    for i, row in enumerate(result):
        if row["variant"] == "full":
            continue
        left = next(j for j in range(i - 1, -1, -1) if result[j]["variant"] == "full")
        right = next(j for j in range(i + 1, len(result)) if result[j]["variant"] == "full")
        a, b = result[left]["wall_ms"], result[right]["wall_ms"]
        row.update(control_before=a, control_after=b, drift=b-a, saved_ms=(a+b)/2-row["wall_ms"])
    return result


def read_window(out, tag, task):
    (quality, case, n, key), group, variant, sequence = task
    label = f"{quality}_{case}_{n}_{key}"
    if not re.fullmatch(r"window-[0-9]+", tag):
        raise ValueError("Unexpected window name")
    folder = checked(out / LABEL / tag)
    field = case in FIELD
    result = checked(folder / (f"{label}-{case}-field.json" if field else label+"/result.json"))
    trace = group == "metal"
    stage8.D = out
    row = gm.sample(result, LABEL, trace)
    if (row["quality"], row["case"], row["n"], row["key"]) != task[0]:
        raise ValueError(result)
    if trace:
        metal = folder / (f"{label}-{case}-metal" if field else label)
        gm.verify_trace(metal, row)
        row.update(summarize(json.loads((metal / "metal.json").read_text())))
    log = (folder / (f"{label}-{case}.log" if field else
                     label + ("/scene.log" if case in IDLE else "/battle.log"))).read_text()
    record = report.line(log, "GPU81")
    if (record["losses"] or len(record["edges"]) != 2 or record["intervals"] != 25 or record["warm"] != 12
            or [item["variant"] for item in record["shots"]] != sequence):
        raise ValueError("Incomplete diagnostic window or frozen focus loss")
    for i, state in enumerate(record["edges"]):
        validate_state(state, quality, variant)
        if state["step"] != row[f"step{i}"] or state["pending"] != row[f"live{i}"]:
            raise ValueError("G15 and GPU boundaries differ")
    end = record["edges"][-1]
    if case in ("ground", "air") and record["edges"][0]["eye"] != end["eye"]:
        raise ValueError("Unexpected change of the fixed combat camera")
    fields = ("changes", "eye", "fov", "far", "lamps", "local_shadow", "ssao", "ssil", "ssr",
              "volumetric", "storm", "sun", "cascades", "sun_shadow", "shadow_range",
              "glow", "film", "depth", "lod", "texture_bias", "vram", "texture_mem", "buffer_mem")
    row.update({name:end[name] for name in fields})
    row.update(series=group, variant=variant, wall_ms=1000/row["fps"])
    if case in ("ground", "air"):
        # Native view submits PAGE transforms + color (16 float32) for every
        # active page, even a partially filled one. Five boundary snapshots
        # estimate payload only, never hardware bandwidth or total traffic.
        samples = json.loads(result.read_text())["samples"]
        pages = sum(x["view"]["active_pages"] for x in samples) / len(samples)
        row.update(active_pages=pages, page_bytes=pages*record["page"]*64)
    ident = dict(quality=quality, case=case, n=n, key=key, tag=tag)
    shots = [dict(**ident, draw_set=i, **s) for i, s in enumerate(stopped(record, quality))]
    return {k:v for k,v in row.items() if not k.startswith("_")}, shots


def window_hashes(folder):
    return {str(p.relative_to(folder)):gm.digest(checked(p)) for p in sorted(folder.rglob("*")) if p.is_file()}


def validate_series(accepted):
    """Check all pairings and derive summaries without publishing the candidate."""
    rows, shots = [], []
    for row, frozen in accepted.values():
        rows.append(row.copy())
        shots.extend(frozen)
    if len({r["machine"] for r in rows}) > 1:
        raise ValueError("Host changed during the series")
    groups, setups = {}, {}
    for row in rows:
        mode = row["series"]
        if mode not in ("live", "metal", "still"):
            raise ValueError("Unexpected measurement mode")
        case = tuple(row[k] for k in ("quality", "case", "n", "key"))
        if row["case"] not in FIELD:
            setup = tuple(row[k] for k in ("eye", "fov", "far", "opening", "guns_initial"))
            if setups.setdefault(case, setup) != setup:
                raise ValueError("Unmatched camera or fixture")
        if mode == "still":
            continue
        ref = groups.setdefault((case, mode), {})
        name = row["variant"]
        if name in ref:
            raise ValueError("Duplicate window")
        ref[name] = row
    for ref in groups.values():
        if "full" not in ref:
            raise ValueError("Missing full control in this measurement mode")
        control = ref["full"]
        for name, row in ref.items():
            if name == "full":
                continue
            for field in ("wall_ms", "gpu", "gpu_vertex", "gpu_fragment", "gpu_compute", "draws", "prim", "shadow"):
                if field in control or field in row:
                    row["saved_"+field] = control[field] - row[field] if comparable(control, row, field) else None
    return {group: [r for r in rows if r["series"] == group]
            for group in ("live", "metal", "still")} | {"poses": shots}


def publish(out, tables):
    # The committed manifest is authoritative. A partial CSV publication
    # after interruption is rebuilt on --reuse from the validated raw logs.
    for name, rows in tables.items():
        if rows:
            atomic(out / f"{name}.csv", rows)


def transient(folder):
    # Retry only objectively rejected focus and clock windows. Keep every
    # failed log and never retry over an engine, script or lifetime error.
    retry = False
    for log in folder.rglob("*.log"):
        text = log.read_text(errors="replace")
        if any(s in text for s in ("ERROR:", "WARNING:", "SCRIPT ERROR", "leaked", "still in use at exit")):
            return False
        for line in text.splitlines():
            if line.startswith("CPU_RANGE "):
                retry |= not json.loads(line[10:])[1]
            elif line.startswith(("BATTLE RESULT ", "MARCH RESULT ")):
                data = json.loads(line.split("RESULT ", 1)[1])
                retry |= bool(data.get("lost_focus") or data.get("focus_losses"))
                retry |= data["steps"] == 960 and abs(data["seconds"] - 16) > .2
            elif line.startswith("GPU81 "):
                retry |= bool(json.loads(line[6:])["losses"])
    return retry


def measure(folder, out, saved, tasks):
    manifest = checked(out / "windows.json")
    done = json.loads(manifest.read_text()) if manifest.exists() else {}
    accepted = {}
    # Revalidate the old immutable raw logs, including their camera, buffers,
    # CPU range, G15 ledger and Metal samples, before accepting any new run.
    for ident, entry in done.items():
        spec, group, variant, sequence = json.loads(ident)
        task = (tuple(spec), group, variant, sequence)
        record = read_window(out, entry["tag"], task)
        if entry["hashes"] != window_hashes(out / LABEL / entry["tag"]):
            raise ValueError("Raw files changed: " + ident)
        accepted[ident] = record
    if accepted:
        publish(out, validate_series(accepted))
    for task in tasks:
        ident = json.dumps(task, separators=(",", ":"))
        if ident in done:
            print("REUSED", ident, flush=True)
            continue
        spec, group, variant, sequence = task
        trace = group == "metal"
        for attempt in range(3):
            preflight("high81", 6_000_000_000 if trace else 60_000_000)
            if inputs() != saved["inputs"]:
                raise ValueError("Inputs changed during the series")
            tag = f"window-{time.time_ns()}"
            scratch, dest = (checked(d / LABEL / tag) for d in (folder, out))
            if scratch.exists() or dest.exists():
                raise FileExistsError(tag)
            os.environ.update(ASTER_CREW=LABEL, ASTER_GPU81=variant, ASTER_GPU81_FREEZE=",".join(sequence))
            stage8.D = folder
            print("BEGIN", group, spec, variant, tag, flush=True)
            try:
                try:
                    with with_channels():
                        stage8.trial(LABEL, tag, *spec, trace=trace)
                finally:
                    if scratch.exists():
                        scratch.rename(dest)
                record = read_window(out, tag, task)
            except (RuntimeError, ValueError) as error:
                print("REJECTED", tag, str(error)[:350], flush=True)
                if attempt == 2 or not transient(dest):
                    raise
                time.sleep(8)
                continue
            # A bad pair must never become part of the resumable manifest.
            # Keep its raw window for inspection and leave the last good
            # manifest and all derived tables intact.
            candidate = accepted | {ident: record}
            tables = validate_series(candidate)
            if inputs() != saved["inputs"] or pack_digest(folder / LABEL / "pack") != saved["pack"]:
                raise ValueError("Inputs or signed app changed while sampling")
            receipt = dict(tag=tag, hashes=window_hashes(dest))
            done = done | {ident: receipt}
            atomic(manifest, done)
            accepted = candidate
            publish(out, tables)
            row, poses = record
            print("ACCEPTED", spec, variant, "GPU" if trace else "wall",
                  round(row["gpu" if trace else "wall_ms"], 3), "ms", "poses", len(poses), flush=True)
            break
    if saved["pack"] != pack_digest(folder / LABEL / "pack") or inputs() != saved["inputs"]:
        raise ValueError("Series changed during measurement")
    print("Validated", len(done), "windows in", out, "bytes", size(out), flush=True)


def reservation(args):
    # A reusable signed app is already counted in workspace usage. Metal
    # requires 6 GB for each serial capture, plus room for this window's logs.
    if args.release_pack:
        return 0
    if args.trace:
        return 6_100_000_000 if args.reuse else 8_000_000_000
    return 60_000_000 if args.reuse else 3_800_000_000


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("series", type=task_name)
    parser.add_argument("--cases", nargs="+", type=specification, default=[("high", "air", 1500, 71)])
    parser.add_argument("--freeze", nargs="*", choices=STILL, help="timed stopped poses after a valid full window")
    parser.add_argument("--trace", nargs="+", choices=LIVE, help="Metal System Trace, separate process per variant")
    parser.add_argument("--live", nargs="+", choices=LIVE, help="unprofiled moving scene, separate process per variant")
    parser.add_argument("--reuse", action="store_true", help="verify export, driver and raw records before resuming")
    parser.add_argument("--release-pack", action="store_true", help="remove only this verified export after review")
    args = parser.parse_args()
    if args.series.startswith("run-") or args.series in ("A", "B"):
        parser.error("Choose a local name for the diagnostic series")
    if args.freeze is None and not args.trace and not args.live and not args.release_pack:
        args.freeze = []
    tasks = list(plan(args))
    if args.release_pack and (tasks or args.reuse):
        parser.error("Use --release-pack by itself")
    supervise("high81", reservation(args))
    folder, out = checked(BASE / args.series), checked(RESULTS / args.series)
    # Share the stage 8 lock with G15 and stage8_matrix, including idle gaps.
    with Workspace().task_lock("stage8"):
        if args.release_pack:
            return release_pack(folder, out)
        print("Results:", out, flush=True)
        saved = prepare(folder, out, args.reuse)
        measure(folder, out, saved, tasks)


if __name__ == "__main__":
    main()
