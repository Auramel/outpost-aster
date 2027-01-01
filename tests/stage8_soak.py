"""Restart the measured live front in one Release process for at least an hour."""
import argparse
import json
import os
import subprocess
import time

from stage8 import D, guard, probe, wait_for_idle, instrument, scale


def soak(project):
    instrument(project, soak=True)
    f = project / "drive.gd"
    f.write_text(f.read_text().replace("func _ready() -> void:", """func _ready() -> void:
	if "--soak" in OS.get_cmdline_user_args():
		start_battle()
		return""") + """
var turn := 0

func start_battle() -> void:
	var fight := preload("res://scripts/swarm_battle.gd").new()
	if turn % 2:
		fight.args.append("--air-steady")
	else:
		fight.args.append("--ground-horde")
	fight.trial_key = [71, 83, 101][turn / 2 % 3]
	add_child(fight)

func finish_battle(old: Node) -> void:
	var begin_us: int = old.began
	var end_us: int = old.previous_frame
	var pool_ref: WeakRef = weakref(old.pool)
	old.queue_free()
	for i in 12:
		await get_tree().process_frame
	if pool_ref.get_ref() != null:
		push_error("Live native pool after restart")
		get_tree().quit(1)
		return
	turn += 1
	print("RESTART ", JSON.stringify({"turn":turn,"at_ms":Time.get_ticks_msec(),
		"epoch":Time.get_unix_time_from_system(), "begin_us":begin_us, "end_us":end_us,
		"objects":Performance.get_monitor(Performance.OBJECT_COUNT),
		"focus_signals":get_window().focus_exited.get_connections().size(),
		"static_bytes":OS.get_static_memory_usage(),
		"nodes":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"resources":Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
		"orphans":Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		"vram":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)}))
	if turn >= OS.get_environment("ASTER_SOAK_ROUNDS").to_int() and Time.get_ticks_msec() >= OS.get_environment("ASTER_SOAK_MS").to_int():
		get_tree().quit()
	else:
		start_battle()
""")
    f = project / "scripts/swarm_battle.gd"
    f.write_text(f.read_text().replace("\n\ttree.quit()\n", """
	if "--soak" in args:
		get_parent().finish_battle(self)
	else:
		tree.quit()
"""))


def run(label, seconds, rounds=0):
    if min(seconds, rounds) < 0 or not (seconds or rounds):
        raise ValueError("Provide positive seconds or rounds")
    work = D / label
    pack = work / "pack"
    if not pack.exists():
        probe.build(pack, soak, disposable=True)
    exe, = (pack / "Measure.app/Contents/MacOS").iterdir()
    if "ASTER_SOAK_ROUNDS" not in (pack/"probe/drive.gd").read_text():
        raise ValueError("Re-export the soak pack with timestamped restart markers")
    wait_for_idle()
    timeout = max(seconds, 30*rounds) + 180
    start = time.monotonic()
    epoch = time.time()
    with (work / "soak.log").open("x") as log, (work / "rss.csv").open("x") as rss:
        proc = subprocess.Popen([exe, "--log-file", work / "soak.engine", "--disable-vsync", "--",
                                "--automated", "--swarm-battle", "--battle-measure", "--battle-1500",
                                "--battle-low", "--trial-size", "3000", "--soak"],
                                env=dict(os.environ, ASTER_MARCH_DIR=str(work), ASTER_SOAK_MS=str(seconds*1000),
                                         ASTER_SOAK_ROUNDS=str(rounds)),
                                stdout=log, stderr=subprocess.STDOUT)
        print("elapsed,rss_kib", file=rss)
        while proc.poll() is None:
            elapsed = time.monotonic() - start
            value = subprocess.run(["ps", "-o", "rss=", "-p", str(proc.pid)], capture_output=True, text=True).stdout.strip()
            if value:
                print(f"{elapsed:.3f},{value}", file=rss, flush=True)
            if elapsed > timeout:
                proc.terminate()
                try:
                    proc.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
                raise TimeoutError(work)
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                pass
    text = (work / "soak.log").read_text()
    tags = ("RAW_US ", "BATTLE RESULT ", "RESTART ")
    events = [(tag,json.loads(line[len(tag):])) for line in text.splitlines() for tag in tags if line.startswith(tag)]
    if not events or [k for k,_ in events] != list(tags)*(len(events)//3):
        raise ValueError(f"{work} incomplete or out of order")
    raw, rows, resets = [[v for _,v in events[j::3]] for j in range(3)]
    elapsed = time.monotonic() - start
    print("Elapsed", elapsed, "rounds", len(rows), "resets", len(resets))
    if (proc.returncode or any(s in text for s in ("ERROR:", "WARNING:", "leaked", "still in use at exit"))
            or len(rows) < rounds or resets[-1]["at_ms"] < seconds*1000):
        raise RuntimeError(work)
    from stage8_report import check_front
    for i,row in enumerate(rows):
        check_front(row, 3000, bool(i%2))
        scale.validate_combat(row, True, work)
        start_us, end_us = resets[i]["begin_us"], resets[i]["end_us"]
        previous_ms = resets[i-1]["at_ms"] if i else 0
        if (not previous_ms*1000 <= start_us < end_us < (resets[i]["at_ms"]+1)*1000
                or len(raw[i]) != row["frames"] or not raw[i] or min(raw[i]) <= 0
                or sum(raw[i]) != end_us-start_us or abs((end_us-start_us)*1e-6-row["seconds"]) > .001):
            raise ValueError(f"{work} bad measurement {i+1}")
        if (row["key"] != (71,83,101)[i//2%3] or bool(row["roster"][1]) != bool(i%2)
                or resets[i]["turn"] != i+1 or row["lost_focus"] or row["count"] != 3000 or not row["maintained"] or row["steps"] != 960
                or abs(row["seconds"] - 16) > .2 or any(s["pool"] != 3000 for s in row["samples"])):
            raise ValueError(work)
    # A complete prefix of a crashed run must not masquerade as a valid soak.
    with (work / "complete.json").open("x") as stream:
        json.dump(dict(epoch=epoch, rounds=len(rows), requested=seconds, min_rounds=rounds, elapsed=elapsed,
                       log_bytes=(work/"soak.log").stat().st_size,
                       rss_bytes=(work/"rss.csv").stat().st_size), stream)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("label")
    parser.add_argument("--seconds", type=int, default=3600)
    parser.add_argument("--rounds", type=int, default=0,
                        help="Minimum completed restarts in addition to --seconds. Use --seconds 0 for rounds only.")
    parser.add_argument("--reference", help="Source directory from stage8_reference.py")
    args = parser.parse_args()
    from pathlib import Path
    guard(parser, 200_000_000, args.label)
    if args.reference:
        probe.ROOT = Path(args.reference).resolve()
        if not probe.ROOT.is_relative_to(D) or not (probe.ROOT/"project.godot").is_file():
            parser.error("Expected a staged reference within .tools/tmp/stage8")
    run(args.label, args.seconds, args.rounds)
