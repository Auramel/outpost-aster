"""Use the HQ-11 world tape unchanged with the HQ-14 baseline, never the active game."""
import fcntl
import os
import subprocess as sp
import sys
from bench import OUT, ROOT

sys.path.insert(0,str(ROOT/"tests/hq11/world"))
import install

install.PROJECT = OUT/"base"
install.BASE = OUT/"world"
install.ROOT = install.BASE/"source"
os.environ["GODOT"] = str(ROOT/".tools/Godot.app/Contents/MacOS/Godot")
from run import run, DATA
from report import report

if __name__ == "__main__":
    lock = (OUT/"lock").open("a")
    fcntl.flock(lock, fcntl.LOCK_EX)
    if not (install.ROOT/"project.godot").exists():
        install.BASE.mkdir(exist_ok=True)
        install.ROOT.mkdir(exist_ok=True)
        sp.run(["cp","-cR",str(install.PROJECT)+"/",install.ROOT],check=True)
        sp.run(["cp","-cR",OUT/"A/probe/.godot",install.ROOT],check=True)
        install.install()
    for arg in sys.argv[1:]:
        stage, case, tag = arg.split(":")
        if stage == "report":
            report(tag,tag,[case])
        elif stage == "scale":
            file = install.ROOT/"tests/hq14_scale.gd"
            file.write_bytes((ROOT/"tests/hq14/scale.gd.inc").read_bytes())
            inputs = sorted((DATA/tag).glob(case+".*.bin"))
            assert len(inputs) == 3
            sp.run([os.environ["GODOT"],"--headless","--path",install.ROOT,
                    "--log-file",OUT/"scale.engine","--audio-driver","Dummy",
                    "--script","res://tests/hq14_scale.gd","--",*inputs],check=True)
        else:
            run(stage,case,tag,tag)
