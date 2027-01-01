"""Game-free checks for the stage 8.1 fixture. All generated logs are disposable."""
from copy import deepcopy
import csv
import json
import os
from pathlib import Path
import tempfile
import unittest

import stage81_soak as soak
from stage81_soak_report import DISPLAY, analyze, check_relief, classify, compare_thirds, schedule
from stage81_hitch import tails


def fake_run(folder):
    # A two-scene process, one focused hitch plus one >50 ms teardown
    # interval. No stage 8 archive or installed engine required.
    tags = []
    cols = "serial turn phase window frame at_us dt_us idle_us physics_us process_us after_process_us render_us".split()
    tags.append(("HITCH_SCHEMA",cols))
    tags.append(("SOAK_START",dict(mode="smoke",pid=10,at_us=1_000_000,epoch=101.,release=True,
                                    driver="metal",renderer="forward_plus",focus=True,count=2)))
    for turn in (1,2):
        air = turn==2
        kind = "air" if air else "ground"
        # At 3,000 the mixed front reserves 120 of 2,000 ground slots for passengers.
        roster = ([1439,520,39,43,300,120,150,329,0,0,0,60] if air else
                  [2103,0,63,69,0,0,240,525,0,0,0,0])
        begin = turn*20_000_000-17_000_000
        raw = [16667]*960
        if air:
            raw[0] = 80000
        dt = sum(raw)
        tags.append(("RAW_US",raw))
        sample = dict(composition=roster,pool=3000,storm=int(not air),detailed=0,actors=0,bodies=0,
                      areas=0,reserves=2,killed=2,awards=2,gun_hits=20,gun_kills=2)
        tags.append(("BATTLE RESULT",dict(count=3000,roster=roster,frames=len(raw),key=71,lost_focus=0,
                    seconds=dt/1e6,max_ms=max(raw)/1000,release=True,full_native=True,cap=0,vsync=0,driver="metal",
                    renderer="forward_plus",display=DISPLAY,steps=960,native_us={"steps":960},maintained=True,
                    samples=[dict(sample,step=i*240) for i in range(5)])))
        a = dict(at_us=begin,epoch=100.+begin/1e6,step=60,hz=60,rate=1,cap=0,vsync=0,size="(3440, 1440)",
                 mode=4,scale=.55,display=DISPLAY,focus=True,focus_losses=0,unfocused=0,running=True,visual=True,
                 stock_ok=True,lost=False,staff=19,views=19,bodies=19,staff_clock=1.,losses=0,recruits=0,
                 crew_shots=0,shots=20,killed=4,alive=3000,storm=int(not air))
        b = dict(a,at_us=begin+dt,epoch=a["epoch"]+dt/1e6,step=1020,staff_clock=17.,crew_shots=10,shots=200,killed=30)
        tags.append(("SOAK_WINDOW",dict(turn=turn,case=kind,index=1,start=a,end=b,steps=[1]*960,
                    rendered=True,real_time=True,min_staff=19,peak_alive=3000,physics_us=700,process_us=150,
                    view_us=50,survey_us=40,probe_us=1000,probe_max_us=25)))
        if air:
            tags.append(("HITCH_FRAME",[2,2,kind,1,1,begin+80000,80000,800,4000,2000,300,70000]))
        else:
            tags.append(("HITCH_FRAME",[1,1,"close",2,0,begin+dt+65000,65000,100,100,3000,100,50000]))
        stamp = begin+dt+400000
        tags.append(("SOAK_RESTART",dict(turn=turn,case=kind,key=71,created_us=begin-100000,at_us=stamp,
                                        epoch=100.+stamp/1e6,focus=True,orphans=0,nodes=3,subscriptions=1,vram=123,relief={})))
    tags.append(("SOAK_END",dict(turns=2,pid=10,at_us=40_000_000,focus=True,focus_losses=0,unfocused=0)))
    with (folder/"host.csv").open("w") as stream:
        writer = csv.writer(stream)
        writer.writerow("epoch monotonic rss gap_ms sample_us another_game thermal wired pressure swap footprint pageins bytes_read faults switches user_ticks system_ticks".split())
        for i in range(164):
            writer.writerow([100.+i*.25,i*.25,10240,250,70,0,0,123,1,230,670,3,200,40,40,70,15])
    return tags,dict(mode="smoke",status=0,unchanged=True,epoch=100.,elapsed=41.,pid=10,errors=[])


class SoakTest(unittest.TestCase):
    def setUp(self):
        manager = tempfile.TemporaryDirectory(dir=os.environ["OA_TASK_DIR"])
        self.addCleanup(manager.cleanup)
        self.folder = Path(manager.name)

    def report(self, tags, receipt):
        with (self.folder/"soak.log").open("w") as stream:
            for tag,data in tags:
                print(tag,json.dumps(data),file=stream)
        return analyze(self.folder,receipt)

    def test_complete_plan(self):
        schedule_all = schedule("full")
        self.assertEqual(len(schedule_all),435)
        self.assertEqual(sum(192 if kind=="relief" else 16 for _,kind,key in schedule_all),7488)
        self.assertEqual([(k,s) for t,k,s in schedule_all if t==1],[(k,s) for t,k,s in schedule_all if t==3])
        self.assertEqual(len(schedule("rehearsal")),3)
        self.assertIsNone(tails([16000]*9999)["low001"])
        self.assertEqual(tails([16000]*10000)["low001"],62.5)
        sources = soak.transform(soak.ROOT)
        self.assertIn("get_parent().meter.latest_time",sources["scripts/swarm_battle.gd"])
        self.assertNotIn("regular_enabled = false",sources["drive.gd"])

    def test_observed_hitch_retained(self):
        report = self.report(*fake_run(self.folder))
        self.assertEqual(report["rejections"],[])
        self.assertEqual((report["over50"],report["over50_outside_windows"],report["max_us"]),(1,1,80000))

    def test_reject_cross_scene_blur(self):
        tags,receipt = fake_run(self.folder)
        tags.insert(-1,("HITCH_FOCUS",[20_000_000,2,"setup",False,True]))
        self.assertTrue(self.report(tags,receipt)["rejections"])

    def test_reject_mismatch(self):
        tags,receipt = fake_run(self.folder)
        for tag,data in tags:
            if tag=="SOAK_WINDOW":
                data["start"]["focus"] = False
                data["steps"][10] = 0
            if tag=="HITCH_FRAME" and data[4]:
                data[6] -= 1
        reasons = " ".join(self.report(tags,receipt)["rejections"])
        for clue in ("clock","focus","context"):
            self.assertIn(clue,reasons)

    def test_reject_cropped_or_crashed(self):
        tags,receipt = fake_run(self.folder)
        with self.assertRaises(ValueError):
            self.report(tags[:-1],receipt)
        self.assertTrue(self.report(tags,dict(receipt,status=1))["rejections"])

    def test_interval_location_and_paired_change(self):
        frame = dict(frame=22,focus=1,physics_us=9000,dt_us=80000,render_us=54000,max_gap_ms=251)
        self.assertEqual(classify(frame),"render")
        self.assertEqual(classify(dict(frame,probe_prev_us=43000)),"recorder_or_survey")
        self.assertEqual(classify(dict(frame,max_gap_ms=600)),"host_observer_late")
        first = dict(case="air",key=83,third=1,fps=50)
        self.assertEqual(compare_thirds([first,dict(first,third=3,fps=49)])[0]["percent"],-2)

    def test_live_relief_accounting(self):
        good = dict(planned=[2000,1000],issued=[2000,1000],wave=3000,finished=True,regular_total=700,
                    before=50,during=630,after=20,delay=120,vacancy=34.,arrival=164.,arrivals=1,losses=1,
                    phases=[[0,n] for n in (1,2,3,0)],on_arrival=[2100,114,71,19,2],
                    history=[[60+960*i,3700,2800,900,2000,1000,700] for i in range(1,13)])
        self.assertTrue(check_relief(good))
        self.assertFalse(check_relief(dict(good,during=0,before=680)))
        self.assertFalse(check_relief(dict(good,delay=4)))
        old = deepcopy(good)
        old["history"][-1][3] += 1
        self.assertFalse(check_relief(old))


if __name__=="__main__":
    unittest.main()
