"""Stage 8.1 macOS Low soak. Use mode smoke, rehearsal or full under oa_workspace."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

import garrison_measure as gm
import stage8
from stage81_hitch import ERRORS
from stage81_hitch_host import background, watch
from stage81_soak_report import analyze

ROOT = gm.ROOT
TESTS = ROOT / "tests"
TASK = "hitches81"
sys.path.insert(0,str(ROOT / "scripts"))
from oa_workspace import Workspace, preflight, supervise


def replace(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f"Expected exactly one {old!r} in the isolated script")
    return text.replace(old, new)


def transform(project):
    """Prepare in memory. All edits below are exclusive to the disposable test pack."""
    result = {"drive.gd": (TESTS / "stage81_soak.gd.in").read_text(),
              "stage81_hitch.gd": (TESTS / "stage81_hitch.gd.in").read_text(),
              "stage81_teardown.gd": replace((TESTS / "match_teardown.gd").read_text(),
                                            "\ttree.current_scene = null\n","")}
    path = "scripts/swarm_battle.gd"
    battle = (project / path).read_text()
    for before, after in (
            ('print("BATTLE READY "', 'get_parent().ready_front(self)\n\tprint("BATTLE READY "'),
            ('\t\tbegan = Time.get_ticks_usec()',
             '\t\tget_parent().meter.begin(self,get_parent().kind)\n\t\tbegan = get_parent().meter.latest_time'),
            ("\tvar now := Time.get_ticks_usec()\n\t# Last quarter",
             "\tvar now: int = get_parent().meter.latest_time\n\t# Last quarter"),
            ('\tframe_times.sort()', '\tget_parent().meter.finish()\n\tprint("RAW_US ",JSON.stringify(frame_times))\n\tframe_times.sort()'),
            ("\t\tvar shots := 0", "\t\tvar survey_start := Time.get_ticks_usec()\n\t\tvar shots := 0"),
            ('print("BATTLE SAMPLE ", JSON.stringify(sample))',
             'print("BATTLE SAMPLE ", JSON.stringify(sample))\n\t\tget_parent().meter.survey_us += Time.get_ticks_usec()-survey_start'),
            ("\ttree.quit()\n", "\tget_parent().finish_front(self)\n")):
        battle = replace(battle,before,after)
    result[path] = battle

    path = "scripts/game.gd"
    # --swarm-battle is process-wide. The separate live scene must instead
    # run the original --native-swarm branch, including regular admissions.
    game = replace((project / path).read_text(), '\tif (not automated or "--native-swarm" in options)',
                   '\tif has_meta(&"soak_live_match"):\n\t\tstandalone = false\n\tif (not automated or "--native-swarm" in options)')
    result[path] = replace(game,"\t\tgarrison.tick(delta)", """		var crew_mark := Time.get_ticks_usec()
		garrison.tick(delta)
		get_tree().root.get_child(0).meter.crew_us += Time.get_ticks_usec()-crew_mark""")

    path = "scripts/swarm_runtime.gd"
    bridge = replace((project/path).read_text(), "\nfunc _replenish() -> void:",
                     "\tget_tree().root.get_child(0).meter.swarm_us += Time.get_ticks_usec()-clock\n\nfunc _replenish() -> void:")
    result[path] = replace(bridge, "\nfunc _exit_tree() -> void:",
                           "\tget_tree().root.get_child(0).meter.view_us += Time.get_ticks_usec()-frame_clock\n\nfunc _exit_tree() -> void:")
    for name in ("machine_audio","bug_movement_audio","environment_audio"):
        path = f"scripts/{name}.gd"
        method = "_process" if name=="environment_audio" else "_physics_process"
        anchor = f"func {method}(delta: float) -> void:"
        result[path] = replace((project/path).read_text(), anchor,anchor+"""
	var audio_mark := Time.get_ticks_usec()
	_soak_audio(delta)
	get_tree().root.get_child(0).meter.audio_us += Time.get_ticks_usec()-audio_mark

func _soak_audio(delta: float) -> void:""")
    return result


def instrument(project):
    if project.resolve()==ROOT or not project.resolve().is_relative_to(Path(os.environ["OA_TASK_DIR"])):
        raise ValueError("The recorder must only run in its private Release fixture")
    for path,text in transform(project).items():
        (project/path).write_text(text)
    gm.pin_b19(project)


def identity():
    files = ("stage81_hitch.gd.in","stage81_soak.gd.in","match_teardown.gd","stage81_hitch.py",
             "stage81_hitch_host.py","stage81_soak.py","stage81_soak_report.py","garrison_measure.py")
    return dict(head=subprocess.check_output(["git","rev-parse","HEAD"],text=True,cwd=ROOT).strip(),
                sources=gm.fingerprint(ROOT), harness=gm.harness(), engine=gm.digest(Path(gm.probe.ENGINE)),
                recorder={name:gm.digest(TESTS/name) for name in files})


def write(folder, name, obj):
    with (folder/name).open("x") as stream:
        json.dump(obj,stream,indent=2,ensure_ascii=False)
        stream.write("\n")


def run(mode, task, folder):
    pack = task / "pack"
    stage8.wait_for_idle()
    if background(0)["another_game"]:
        raise RuntimeError("Other game or Instruments process active")
    inputs = identity()
    write(folder,"inputs.json",inputs)
    try:
        # Keep import logs available for diagnosis if the exporter rejects
        # the generated driver. The supervisor owns and cleans the fixture.
        gm.probe.build(pack, instrument)
    except Exception:
        for path in pack.glob("*.log"):
            shutil.copyfile(path,folder/path.name)
        raise
    app = pack/"Measure.app"
    binary, = (app/"Contents/MacOS").iterdir()
    package = gm.package(app)
    if identity() != inputs:
        raise RuntimeError("Inputs changed during export")
    write(folder,"package.json",package)
    preflight(TASK,150_000_000)
    stage8.wait_for_idle()
    if background(0)["another_game"]:
        raise RuntimeError("Other game or Instruments process active")
    command = [binary,"--log-file",task/"run.engine","--disable-vsync","--","--automated","--swarm-battle",
               "--battle-measure","--battle-1500","--trial-size","3000","--battle-low","--garrison","--native-swarm"]
    env = dict(os.environ,ASTER_MARCH_DIR=str(task),ASTER_SOAK_MODE=mode)
    t0 = time.monotonic()
    epoch = time.time()
    with (folder/"soak.log").open("x") as log:
        proc = subprocess.Popen(command,stdout=log,stderr=subprocess.STDOUT,env=env)
        awake = None
        try:
            awake = subprocess.Popen(["/usr/bin/caffeinate","-di","-w",str(proc.pid)])
            watch(proc,folder/"host.csv",dict(smoke=200,rehearsal=520,full=11500)[mode])
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
            if awake is not None:
                if awake.poll() is None:
                    awake.terminate()
                awake.wait(timeout=5)
    elapsed = time.monotonic()-t0
    engine = task/"run.engine"
    errors = []
    if not engine.exists():
        errors.append("Missing engine log")
    else:
        with engine.open(errors="replace") as stream:
            errors += [line.strip()[:240] for line in stream if any(s in line for s in ERRORS)]
        if errors:
            shutil.copyfile(engine,folder/"run.engine")
    receipt = dict(mode=mode,epoch=epoch,elapsed=elapsed,pid=proc.pid,status=proc.returncode,errors=errors,
                   log=gm.digest(folder/"soak.log"),host=gm.digest(folder/"host.csv"),
                   unchanged=identity()==inputs and gm.package(app)==package)
    write(folder,"exit.json",receipt)
    report = analyze(folder,receipt)
    write(folder,"summary.json",report)
    print(json.dumps(report,ensure_ascii=False),flush=True)
    if report["rejections"]:
        raise RuntimeError("Rejected soak, retained raw intervals and diagnostics")
    # Only the full validated run earns the two-hour receipt.
    if mode=="full":
        write(folder,"complete.json",dict(**receipt,summary=gm.digest(folder/"summary.json")))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode",choices=("smoke","rehearsal","full","check"))
    mode = parser.parse_args().mode
    if mode == "check":
        for path,source in transform(ROOT).items():
            print(path,len(source))
        return
    supervise(TASK,4_200_000_000)
    task = Path(os.environ["OA_TASK_DIR"])
    dest = Path(os.environ["OA_RESULTS_DIR"])
    if (task.resolve()!=task or dest.resolve()!=dest or task.parent!=ROOT/".tools/tmp"/TASK
            or dest.parent!=ROOT/".tools/results"/TASK):
        raise ValueError("Use oa_workspace.py run --task hitches81")
    with Workspace().task_lock("stage8"):
        dest.mkdir(parents=True,exist_ok=False)
        print("SOAK RESULTS",dest,flush=True)
        try:
            run(mode,task,dest)
        except Exception as error:
            write(dest,"rejected.json",dict(mode=mode,reason=str(error)[:500]))
            raise


if __name__ == "__main__":
    main()
