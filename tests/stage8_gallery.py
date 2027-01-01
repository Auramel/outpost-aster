"""Repeatable Release camera path for visual review. Never used for timings."""
import argparse
import json
import os
import subprocess
from pathlib import Path
from stage8 import D, guard, probe, wait_for_idle


def camera(project):
    from swarm_scale import instrument
    instrument(project)
    f = project / "scripts/swarm_battle.gd"
    src = f.read_text()
    a, b = src.index("func _preview()"), src.index("func _populate()")
    f.write_text(src[:a]+'''func _preview() -> void:
	for action in InputMap.get_actions():
		if not action.begins_with("ui_"):
			InputMap.action_erase_events(action)
	var dir := OS.get_environment("ASTER_MARCH_DIR")
	var camera := Camera3D.new()
	add_child(camera)
	var path := [Vector3(5, 28, -50), Vector3(0, 115, 91), Vector3(-2, 20, 45)]
	for i in 420:
		await get_tree().physics_frame
		if i == 30:
			camera.position = path[0]
			camera.look_at(Vector3(0,0,95))
			camera.make_current()
		if i == 60:
			camera.position = path[1]
			camera.look_at(Vector3(0,0,95), Vector3.FORWARD)
		if i >= 90 and i < 180:
			var u := clampf((i - 90.) / 89., 0., 1.)
			camera.position = path[2].lerp(Vector3(2, 2.8, 63), u)
			camera.look_at(Vector3(0,1.1,83.))
		if i == 180:
			game.player.eye.make_current()
		if i in [20,45,75,92,145,179,210,312,419] or (i >= 94 and i < 179 and i % 2 == 0):
			await RenderingServer.frame_post_draw
			var key := "%03d" % i
			var eye := get_viewport().get_camera_3d()
			print("CAMERA ", JSON.stringify([key,step,str(eye.global_transform),pending,game.kills,game.daylight.render_sample.last]))
			var err := get_window().get_texture().get_image().save_png(dir.path_join(key+".png"))
			if err != OK:
				_fail("gallery")
				return
	_shutdown.call_deferred()

'''+src[b:])


def run(label, base, quality, case):
    path = D / label / (quality+"_"+case)
    path.mkdir()
    flags = ["--swarm-battle", "--battle-shot", "--trial-size", "3000", "--key", "71"]
    flags += ["--ground-horde" if case == "storm" else "--air-mixed"]
    if quality == "low":
        flags.append("--battle-low")
    exe, = (base / "Measure.app/Contents/MacOS").iterdir()
    wait_for_idle()
    with (path / "capture.log").open("w") as log:
        subprocess.run([exe, "--fixed-fps", "60", "--log-file", path / "capture.engine", "--",
                        "--automated", *flags], env=dict(os.environ, ASTER_MARCH_DIR=str(path)),
                       stdout=log, stderr=subprocess.STDOUT, check=True, timeout=220)
    log = (path / "capture.log").read_text()
    if any(w in log for w in ("ERROR:", "WARNING:", "FAILED", "leaked")) or not (path / "419.png").exists():
        raise ValueError(path)
    ids = {f"{i:03d}" for i in [20,45,75,92,145,179,210,312,419,*range(94,179,2)]}
    cameras = [json.loads(x[7:]) for x in log.splitlines() if x.startswith("CAMERA ")]
    low = quality == "low"
    display = dict(aa=0 if low else 6, internal="(1892, 792)" if low else "(3440, 1440)",
                   upscale=int(low), viewport="(3440, 1440)")
    if ({x.stem for x in path.glob("*.png")} != ids or len(cameras) != len(ids)
            or {x[0] for x in cameras} != ids or "BATTLE READY true pool=3000 detailed=0" not in log
            or any(x[5] != display for x in cameras)):
        raise ValueError(path)
    (path / "cameras.json").write_text(json.dumps(cameras))
    print(path, len(cameras), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("label")
    parser.add_argument("cases", nargs="+")
    opts = parser.parse_args()
    base = D / opts.label / "pack"
    guard(parser, 1_500_000_000 if base.exists() else 3_800_000_000, opts.label)
    if not base.exists():
        probe.build(base, camera, disposable=True)
    for spec in opts.cases:
        run(opts.label, base, *spec.split("/"))
