#!/usr/bin/env python3
"""Exercise chronological and load-matched selection with disposable synthetic probe records."""
import csv, io, json, runpy, sys, tempfile, unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

SUMMARY = Path(__file__).with_name("profile_summary.py")
DISPLAY = "(3440, 1440)"

def probe(scene, firing=30, shots=(100,100,100,100,100), seed=723, fps=18, **changes):
    flags = "--automated --graphics 2 --render-scale 100 --warmup 0.1 --seconds 16".split()
    zoom = scene.split("-")[-1]
    if zoom in ("4x","16x"):
        flags.extend(["--binocular","--magnification",zoom[:-1]])
    if scene.startswith("control-"):
        flags.append("--placement")
    units = changes.pop("units",[40,24,6,6,8,8,7,20,1,0,0,0])
    sample = dict(at=0,clock=45,active=sum(units),near=112,units=units,storm=0,eye="origin",look="front",
        fov={"4x":23.289,"16x":5.899}.get(zoom,79),turrets=28,battery=2,drones=8,engineers=5,
        fill=1,physics_ms=12,process_ms=54,setup_ms=1,view_cpu=2,view_gpu=0,objects=12000,
        nodes=8000,orphans=0,static_mib=470,renderer_mib=1320,texture_mib=850,buffer_mib=180,
        center="front",stock=[],kills=0)
    sample.update(changes)
    mounts = {}
    for family,(count,total) in enumerate(zip((13,4,7,4,2),shots),1):
        for index in range(count):
            mounts[f"T{family}-{index}"] = total//count + int(index<total%count)
    if firing==29:
        mounts["T1-1"] += mounts["T1-0"]
        mounts["T1-0"] = 0
    record = dict(samples=[sample],args=flags,seed=seed,seconds=16,display=DISPLAY,
        gpu_buffers=dict(viewport=DISPLAY,internal=DISPLAY,upscale=0,aa=6),
        vsync=0,max_fps=0,lost=False,warmup=.1,frames=fps*16,ticks=960,fps=fps,low=12,
        ms=1000/fps,median=53,p95=63,p99=75,max=100,draws=1000,primitives=10000,
        rendered=1200,map_ms=1700,build_ms=3,per_mount=mounts,shots=shots,start=[],spawn_ms=[])
    record.update({"over_16.67":100,"over_33.33":99,"over_50.0":77})
    return dict(runs=[record],command=["--main-pack","game.pck"],status=0,errors=[],rss_mib=[[0,1024]])

def summarize(scene, attempts):
    with tempfile.TemporaryDirectory(prefix="aster-selection-") as directory:
        source = Path(directory)
        out = source/"tables"
        for index,(left,right) in enumerate(attempts,1):
            for side,values in [("A",left),("B",right)]:
                (source/f"{scene}-{side}{index}.json").write_text(json.dumps(probe(scene,**values)))
        with patch.object(sys,"argv",[str(SUMMARY),str(source),str(out)]), redirect_stdout(io.StringIO()):
            module = runpy.run_path(str(SUMMARY),run_name="__main__")
        tables = {}
        for path in out.glob("*.csv"):
            with path.open(newline="") as stream:
                tables[path.stem] = list(csv.DictReader(stream))
        return module,tables

class Selection(unittest.TestCase):
    def test_all_mounts(self):
        for prefix in ("","control-"):
            for suffix in ("","-4x","-16x"):
                scene = prefix+"fixed"+suffix
                with self.subTest(scene=scene):
                    short = dict(firing=29,fps=60)
                    module,tables = summarize(scene,[({},{}),({},short),(short,{}),(short,short)])
                    self.assertEqual(len(tables["runs"]),8)
                    for run in tables["runs"]:
                        self.assertEqual(run["valid"]=="True",run["mounts_firing"]=="30")
                    self.assertEqual([r["comparable"] for r in tables["pairs"]],["True","False","False","False"])
                    for pair in tables["pairs"][1:]:
                        self.assertIn("not_all_firing",pair["exclude"].split())
                    self.assertEqual([(r["a"],r["b"]) for r in tables["matched"]],[("A1","B1"),("A2","B3")])
                    for name,count in [("comparison",1),("sensitivity",2)]:
                        stats = tables[name][0]
                        self.assertEqual(int(stats["pairs"]),count)
                        self.assertEqual(float(stats["fps_a"]),18)
                        self.assertEqual(float(stats["fps_b"]),18)
                    # Exercise the matcher's own gate even if setup validated an incomplete volley.
                    rows = {k:dict(row,valid=True) for k,row in module["runs"][scene].items()}
                    distance = module["distance"]
                    with patch.dict(distance.__globals__,rows=rows,scene=scene):
                        self.assertIsNotNone(distance("A1","B1"))
                        for index in (2,3,4):
                            self.assertIsNone(distance(f"A{index}",f"B{index}"))

    def test_load(self):
        cases = [
            ("active",dict(units=[39,23,5,5,8,8,7,20,1,0,0,0])),
            ("kind0 kind7",dict(units=[35,24,6,6,8,8,7,25,1,0,0,0])),
            ("kind1 kind11",dict(units=[40,19,6,6,8,8,7,20,1,0,0,5])),
            ("near",dict(near=104)), ("storm",dict(storm=.6)),
            ("drones",dict(drones=6)), ("engineers",dict(engineers=3)),
            ("fleet",dict(turrets=20)), ("fleet",dict(battery=1)),
            ("camera",dict(fov=79)), ("camera",dict(look="side")), ("camera",dict(eye="bridge")),
            ("setup",dict(seed=724)), ("shots",dict(shots=[114]*5)),
        ]
        for family in range(5):
            # Keep the shot total fixed. Only the chosen family exceeds its tolerance.
            shots = [107]*5
            shots[family] = 72
            cases.append((f"T{family+1}",dict(shots=shots)))
        for reason,values in cases:
            with self.subTest(values=values):
                _,tables = summarize("fixed-16x",[({},values)])
                pair = tables["pairs"][0]
                self.assertEqual(pair["comparable"],"False")
                self.assertEqual(set(pair["exclude"].split()),set(reason.split()))
                for name in ("comparison","matched","sensitivity"):
                    self.assertNotIn(name,tables)

    def test_rematch_by_load(self):
        # Matching by FPS alone would pair runs with different weather.
        _,tables = summarize("fixed-4x",[({"fps":10},{"fps":10,"storm":.7}),({"fps":30,"storm":.7},{"fps":30})])
        self.assertEqual([r["exclude"] for r in tables["pairs"]],["storm","storm"])
        self.assertNotIn("comparison",tables)
        self.assertEqual([(r["a"],r["b"]) for r in tables["matched"]],[("A1","B2"),("A2","B1")])
        self.assertEqual(tables["sensitivity"][0]["pairs"],"2")

    def test_other_scenes(self):
        for scene in ("peak","light","control-light"):
            with self.subTest(scene=scene):
                _,tables = summarize(scene,[({"firing":22},{"firing":22})])
                self.assertEqual(tables["pairs"][0]["comparable"],"True")
                self.assertEqual(tables["matched"][0]["a"],"A1")
                self.assertEqual(tables["matched"][0]["b"],"B1")

if __name__=="__main__":
    unittest.main()
