#!/usr/bin/env python3
"""Replay the checked-in R5 arguments, always one Godot process at a time."""
import argparse, csv, json, os, shlex, subprocess, sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
csv_path = root/"docs/performance_01/performance_01_final.csv"
with csv_path.open() as source:
    cases = {r["case"][:-3]: shlex.split(r["args"])[1:]
        for r in csv.DictReader(source) if r["case"].endswith("-B1")}

main = ["light","dark","fleet","peak","fixed"]
common = cases["light"]
extra = "--graphics 2 --target-viewport --render-scale 100 --metrics --no-capture --warmup 20 --seconds 60".split()
cases.update({
    "empty":extra+["--empty"],
    "march":extra[:extra.index("--warmup")]+["--warmup","0","--seconds","210","--natural","--clock","0","--march"],
    "approach":extra[:extra.index("--warmup")]+["--warmup","0","--seconds","25","--natural","--clock","0","--march"],
    "start":extra+["--natural","--start-view"],
    "base":common[:common.index("--engage-logistics")]+extra[extra.index("--no-capture"):]+["--all-turret-upgrades","--empty","--equipment"],
    "bridge":common+["--command-room"],
    "zoom":common+["--binocular"],
    "works":extra+["--empty","--works"],
})
additional = ["empty","start","base","bridge","zoom","works"]
cases["supply"] = [s if s!="60" else "180" for s in common]
cases["first"] = extra[:extra.index("--warmup")]+["--warmup","1","--empty","--first-use","--assembly"]
cases["still"] = common[:common.index("--warmup")]+["--warmup","5","--seconds","12","--all-turret-upgrades","--still"]
cases["still-bridge"] = cases["still"]+["--command-room"]
cases["still-zoom"] = cases["still"]+["--binocular"]
cases["fixed-4x"] = cases["fixed"]+["--binocular","--magnification","4"]
cases["fixed-16x"] = cases["fixed"]+["--binocular","--magnification","16"]
for label,names in {
        "isolate":"base,sun,cascades,single,local,base,lamps,frustum,floods,beams,bounce,base,ssao,glow,smaa,sky,fog,scatter,base,Ground,Cliffs,Scree,MotherHive,RedCanyonFortress,base,mounts,bugs,bug_shadows,wings,lod,hud,base",
        "inside":"base,beams,lamps,frustum,floods,base,RedCanyonFortress,bugs,ssao,base",
        "effects":"base,effects,flashes,blasts,fumes,tracers,dust,particles,base"
    }.items():
    cases[label]=common[:common.index("--warmup")]+["--all-turret-upgrades","--warmup",
        "1.5" if label=="effects" else "2","--isolate",names,"--slice","2.5"]
    if label=="inside":
        cases[label].append("--command-room")

def execute(out, pack, label, name, args, script="render_probe.gd"):
    output = out/(name+"-"+label)
    cmd = [sys.executable,str(root/"tests/run_probe.py"),str(output),"--script",script]
    if pack:
        cmd.extend(["--pack",str(pack)])
    subprocess.run([*cmd,"--",*args],check=True,cwd=root)
    data = json.loads(output.with_suffix(".json").read_text())
    if "--isolate" in args or "--first-use" in args or "--capture-set" in args:
        token = "ASTER "+("ISOLATE" if "--isolate" in args else "FIRST" if "--first-use" in args else "CAPTURE")
        if token not in output.with_suffix(".log").read_text():
            raise ValueError(f"{output}: no {token}")
        return
    if len(data["runs"])!=1:
        raise ValueError(f"{output}: expected one timing window")
    row=data["runs"][0]
    size = int(args[args.index("--render-scale")+1])
    buffers = row["gpu_buffers"]
    if (row["lost"] or row["vsync"] or row["max_fps"] or row["seed"]!=723
            or row["display"]!="(3440, 1440)" or buffers["viewport"]!=row["display"]
            or buffers["internal"]!=str((3440*size//100,1440*size//100))
            or row["seconds"]<float(args[args.index("--seconds")+1])):
        raise ValueError(f"{output}: invalid setup or duration")
    if size==100 and "--upscale" not in args and (buffers["aa"]!=6 or buffers["upscale"]!=0):
        raise ValueError(f"{output}: not native SMAA")

def diagnostic(out,pack):
    """Emit the disposable alternate passes outside the resource pack."""
    source=(root/"tests/render_probe.gd").read_text()
    anchor='\tif "--first-use" in args:'
    if source.count(anchor)!=1:
        raise ValueError("Check diagnostic start")
    source=source.replace(anchor,'\tif "--tech" in args:\n\t\tawait _tech(option("--tech","base"))\n\t\treturn\n'+anchor)
    script=out/"diagnostics.gd"
    script.write_text(source+"\n"+(root/"docs/performance_02/diagnostics.gd.inc").read_text())
    for name,factors in {
        "tech-front":"base,occ,dyn,omni,fixed,base,metal,hybrid,full,base,occ,hybrid,base",
        "tech-bridge":"base,occ,dyn,omni,base,occ,base",
        "masks-front":"base,zero,all,static,base,approx,bug,base,all,approx,base"
    }.items():
        flags=common[:common.index("--warmup")]+["--warmup","1","--all-turret-upgrades","--still","--tech",factors]
        if name=="tech-bridge":
            flags.append("--command-room")
        subprocess.run([sys.executable,str(root/"tests/run_probe.py"),str(out/name),"--script",str(script),
            "--pack",str(pack.resolve()),"--",*flags,"--capture-dir",str(out/name)],check=True,cwd=root)

def run():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out",type=Path)
    parser.add_argument("--a",type=Path)
    parser.add_argument("--b",type=Path)
    parser.add_argument("--sequence",default="A1,B1,A2,B2,A3,B3")
    parser.add_argument("--cases",default=",".join(main))
    parser.add_argument("--scale",action="store_true")
    parser.add_argument("--scale-frames",action="store_true")
    parser.add_argument("--burst-scale",action="store_true",help="Repeat 24-mount cold volleys at native and selected scalers")
    parser.add_argument("--gallery",action="store_true")
    parser.add_argument("--source",action="store_true")
    parser.add_argument("--diagnostic",action="store_true")
    parser.add_argument("--placement",action="store_true",help="Additional series only. Reset seed immediately before the formation")
    options = parser.parse_args()
    out = options.out.resolve()
    out.mkdir(exist_ok=True,parents=True)
    if options.diagnostic:
        if not options.a:
            parser.error("Provide --a with the original pack")
        diagnostic(out,options.a)
        return
    for label in options.sequence.split(","):
        pack = None if options.source else {"A":options.a,"B":options.b}[label[0]]
        if not options.source and (not pack or not pack.is_file()):
            parser.error("Provide the matching --a or --b PCK or use --source")
        if pack:
            pack=pack.resolve()
        if options.gallery:
            for hd in [False,True]:
                tag = "hd" if hd else "uw"
                folder=out/("gallery-"+label)/tag
                args=common+["--capture-set","--full-gallery","--capture-dir",str(folder)]
                if hd:
                    args=args+["--hd"]
                execute(out,pack,label,"gallery-"+tag,args)
        elif options.scale_frames:
            for size in [100,90,85,80,75,70]:
                args=common[:common.index("--warmup")]+["--all-turret-upgrades","--still","--scale-gallery",
                    "--only-scale",str(size),"--capture-dir",str(out/"scale-scenes")]
                subprocess.run([sys.executable,str(root/"tests/run_probe.py"),str(out/f"scale-gallery-{size}"),
                    "--pack",str(pack),"--timeout","210","--",*args],check=True,cwd=root)
        elif options.burst_scale:
            for size,mode in [(100,0),(85,4),(75,2)]:
                args=cases["fixed"].copy()
                if mode:
                    args[args.index("--render-scale")+1]=str(size)
                    args.extend(["--upscale",str(mode)])
                execute(out,pack,label,f"burst-{size}-{mode}",args)
        elif options.scale:
            for scale in [100,90,85,80,75,70]:
                for mode in ([0,3,5] if scale==100 else [4,5,2,3]):
                    args=common[:common.index("--warmup")]+["--all-turret-upgrades","--warmup","6","--seconds","10","--upscale",str(mode)]
                    args[args.index("--render-scale")+1]=str(scale)
                    execute(out,pack,label,f"scale-{scale}-{mode}",args+["--placement"])
        else:
            for name in options.cases.split(","):
                if options.placement:
                    execute(out,pack,label,"control-"+name,cases[name]+["--placement"])
                else:
                    execute(out,pack,label,name,cases[name])

if __name__=="__main__":
    run()
