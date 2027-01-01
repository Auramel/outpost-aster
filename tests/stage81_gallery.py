"""High, fixed visual fixtures. Never include screenshot windows in benchmarks."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

import stage8
import garrison_measure as gm

FILES = Path(__file__).parent
ROOT = gm.ROOT
D = ROOT / ".tools/tmp/stage81"
OUT = ROOT / ".tools/results/stage81"
CASES = {"mixed": "Ясно · 3 000", "storm": "Буря · 3 000", "kinds":"Все 12 видов",
         "flight":"Гарнизон и «Коршун»"}
DISPLAY = dict(aa=6, internal="(3440, 1440)", upscale=0, viewport="(3440, 1440)")
VIEWS = {"020":"Оружие", "045":"Каньон", "075":"В воздухе", "092":"Орда",
         "179":"Вблизи", "199":"Разрыв", "210":"Дым", "234":"Оборона",
         "258":"Орудия", "312":"Массовый бой", "419":"Линия огня",
         "post":"Снайпер", "guard":"Пулемётчик", "inbound":"Заход", "ramp":"Посадка",
         "boarding":"Трап", "return":"Пополнение"}
FLIGHT = r'''
	game.player.input_enabled = false
	game.hud.hide()
	var g: Node = game.garrison
	print("STAFF81 ",g.active)
	for i in [3,9,13]:
		g.hit(g.roster[i].id,1000.,INF)
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.make_current()
	camera.fov = 59.
	var views := {60:"post",122:"guard",723:"inbound",789:"ramp",836:"boarding",912:"return"}
	for i in 915:
		await get_tree().physics_frame
		if i in [0,80]:
			var at: Vector3 = g.points[2 if i == 0 else 4] + Vector3.UP*1.27
			camera.position = at + Vector3(-2.2,.45,1.15)
			camera.look_at(at)
		if i == 140:
			camera.position = Vector3(1.,13.,5.)
			camera.look_at(Vector3(8.35,12.48,-4.55))
		if i == 750:
			camera.position = Vector3(4.01,8.8,2.38)
			camera.look_at(Vector3(8.35,8.48,-4.55))
		if not views.has(i):
			continue
		await RenderingServer.frame_post_draw
		var label: String = views[i]
		print("CAMERA81 ",JSON.stringify([label,i,str(camera.global_transform),camera.fov,
			game.daylight.render_sample.last,0,game.kills,g.active,g.transport.phase,g.arrivals]))
		if window.get_texture().get_image().save_png(dir.path_join(label+".png")) != OK:
			push_error("Cannot save "+label)
	print("FLIGHT81 ",g.arrivals)
	game._close_match.call_deferred()
'''


def camera(project):
    stage8.instrument(project)
    gm.pin_b19(project)
    f = project/"scripts/swarm_battle.gd"
    s = f.read_text()
    a, b = s.index("func _preview()"), s.index("func _populate()")
    s = s[:a]+(FILES/"stage81_gallery.gd.inc").read_text()+"\n"+s[b:]
    f.write_text(s)
    gm.inject(project/"scripts/swarm_air.gd", [
        ("roster = PackedInt32Array(FLYING)", """roster = PackedInt32Array(K.values()) if "--album-kinds" in args else PackedInt32Array(FLYING)"""),
        ("\nfunc deploy(pool:", """
	if "--album-kinds" in OS.get_cmdline_user_args():
		for i in K.size():
			var k: int = roster[i]
			var x := float(k - 6)*6.8
			var z := 90. + 10.*float(k % 2)
			points[i] = Vector3(x, points[i].y if k in FLYING else AsterTerrain.surface_height(x,z)+.025,z)
		points[cargo[K.TRANSPORTER]] = points[K.TRANSPORTER] - Vector3.UP*1.43

func deploy(pool:""")])
    idle = project/"stage8_idle.gd"
    s = idle.read_text()
    s = s[:s.index("\tvar focus :=")].replace("\tadd_child(game)", """	game.balance = game.balance.duplicate()
	game.balance.garrison_replacement_delay = 4.
	add_child(game)""")
    idle.write_text(s+FLIGHT)


def capture(path, case):
    final = path/case
    if final.exists():
        raise FileExistsError(final)
    dest = path/(case+"-"+str(time.time_ns()))
    dest.mkdir()
    flags = ["--swarm-battle", "--battle-shot", "--trial-size", "3000",
             *{"storm":["--ground-horde"], "mixed":["--air-mixed"],
               "kinds":["--air-squad","--album-kinds"], "flight":[]}[case]]
    if case == "flight":
        flags = ["--idle","open","--native-swarm"]
    exe, = (path/"pack/Measure.app/Contents/MacOS").iterdir()
    stage8.wait_for_idle()
    with (dest/"capture.log").open("x") as log:
        subprocess.run([exe,"--log-file",dest/"capture.engine","--fixed-fps","60","--",
                        "--automated","--garrison","--key","71",*flags],
                       env=dict(os.environ,ASTER_MARCH_DIR=str(dest)),timeout=300,
                       stdout=log,stderr=subprocess.STDOUT,check=True)
    data = (dest/"capture.log").read_text()
    frames = [json.loads(x[9:]) for x in data.splitlines() if x.startswith("CAMERA81 ")]
    if (any(k in data for k in ("WARNING:", "ERROR:", "still in use", "leaked", "FAILED")) or
            "STAFF81 19" not in data or "Metal" not in data or "release=true native=true" not in data or
            any(row[4] != DISPLAY for row in frames) or
            {f.stem for f in dest.glob("*.png")} != {r[0] for r in frames} or
            len(frames) != {"flight":6, "kinds":12}.get(case,18) or
            (case == "flight" and "FLIGHT81 3" not in data) or
            (case in ("storm","mixed") and "BATTLE READY true pool=3000 detailed=0" not in data)):
        raise ValueError(dest)
    (dest/"cameras.json").write_text(json.dumps(frames,indent=1))
    dest.rename(final)
    print(final,len(frames),flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("name")
    parser.add_argument("cases", nargs="*", default=list(CASES))
    parser.add_argument("--release-pack", action="store_true")
    args = parser.parse_args()
    path = D/args.name
    if not args.name.isidentifier() or path.resolve() != path or set(args.cases)-CASES.keys():
        parser.error("Use a local album name and valid cases")
    sys.path.insert(0,str(ROOT/"scripts"))
    from oa_workspace import Workspace, supervise
    supervise("stage81", 3_900_000_000 if not args.release_pack else 0)
    os.environ["TMPDIR"] = os.environ["OA_TASK_DIR"]
    with Workspace().task_lock("stage8"):
        pack = path/"pack"
        app = pack/"Measure.app"
        meta = path/"export.json"
        if not pack.exists() and not args.release_pack:
            path.mkdir()
            stage8.wait_for_idle()
            stage8.probe.build(pack,camera,disposable=True)
            meta.write_text(json.dumps([gm.package(app),gm.fingerprint(ROOT)]))
        identity, inputs = json.loads(meta.read_text())
        if not app.is_dir() or app.resolve()!=app or gm.package(app)!=identity:
            raise ValueError(pack)
        if args.release_pack:
            if not all((path/case/"cameras.json").exists() for case in CASES):
                raise ValueError("Missing frames")
            shutil.rmtree(app)
            return
        if gm.fingerprint(ROOT)!=inputs:
            raise ValueError("Source changed")
        for case in args.cases:
            if not (path/case/"cameras.json").is_file():
                capture(path,case)


if __name__ == "__main__":
    main()
