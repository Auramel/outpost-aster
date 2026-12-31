#!/usr/bin/env python3
"""Extract swarm_render controls. Never pool these diagnostic windows with battle FPS."""
import argparse, csv, json, re
from collections import defaultdict
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("source",type=Path)
parser.add_argument("out",type=Path)
parser.add_argument("--images",action="store_true",help="Compare the six PNGs in each <case>-images directory after profiling")
args = parser.parse_args()
tables = defaultdict(list)

def rows(lines, prefix):
    return [json.loads(line[len(prefix):]) for line in lines if line.startswith(prefix+"{")]

def compare_images(directory,meta):
    from frame_compare import metrics
    from PIL import Image, ImageChops
    for lens in ("far","16"):
        with Image.open(directory/("shared-"+lens+".png")) as image:
            control = image.convert("RGB")
        for mode in ("sector","pose"):
            with Image.open(directory/(mode+"-"+lens+".png")) as image:
                if image.size!=control.size or str(image.size)!=meta["viewport"]:
                    raise ValueError(f"{directory}: unexpected frame dimensions")
                diff = ImageChops.difference(control,image.convert("RGB"))
            tables["swarm_visual"].append(dict(**meta,lens=lens,mode=mode,**metrics(diff)))

def collect(path):
    lines = path.read_text(errors="replace").splitlines()
    sidecar = path.with_suffix(".json")
    data = json.loads(sidecar.read_text()) if sidecar.exists() else {}
    command = data.get("command",[])
    pack = Path(command[command.index("--main-pack")+1]).name if "--main-pack" in command else "source" if command else ""
    status = data.get("status")
    errors = [line for line in lines if line.startswith(("ERROR:","SCRIPT ERROR","FAIL "))]
    config = next((line.split(" CONFIG ",1)[1] for line in lines if line.startswith("ASTER SWARM CONFIG ")),"")
    buffers = dict(re.findall(r'"(viewport|internal|upscale|aa)":\s*(\([^)]+\)|\d+)',config))
    runs = rows(lines,"ASTER SWARM ")
    views = rows(lines,"ASTER SWARM VIEW ")
    build = rows(lines,"ASTER SWARM BUILD ")
    reasons = []
    if errors or status not in (0,None):
        reasons.append("execution")
    viewport = buffers.get("viewport","")
    if viewport not in ("(3440, 1440)","(1920, 1080)") or buffers.get("internal") != viewport or buffers.get("aa") != "6" or buffers.get("upscale") != "0":
        reasons.append("buffers")
    if "method forward_plus" not in config:
        reasons.append("renderer")
    sequence = [("shared",n) for n in (0,1,8,40)]+[("split",8),("shared",8)]
    sequence += [(mode,40) for mode in ("shared","sector","pose","pose","sector","shared")]
    sequence += [(mode+suffix,40) for mode in ("shared","sector","pose") for suffix in ("-16","-edge")]
    sequence += [(mode+"-moving",40) for mode in ("shared","sector","sector","shared")]
    if [(r["mode"],r["actors"]) for r in runs] != sequence or len(build)!=1:
        reasons.append("windows")
    if any(r["frames"]<=0 or r["avg_ms"]<=0 or (r["actors"] and not r["calls"]) for r in runs):
        reasons.append("counters")
    if len(runs)>=6 and len({runs[i]["primitives"] for i in [2,4,5]})!=1:
        reasons.append("split_geometry")
    if build:
        # Logs predating the paired R2 lancets recorded only batches and surfaces.
        layout = build[0]
        if "parts" in layout or "meshes" in layout:
            valid = (layout.get("meshes"),layout.get("parts"),layout["batches"]) == (8,13,65)
        else:
            valid = layout["batches"] == 55
        if not valid or layout["surfaces"] != 2:
            reasons.append("model_layout")
    route = [(phase,d) for phase in ("light","dark","storm") for d in (160,96,79,16,6.5,5,6.5,8,16,79,96,160)]
    if [(r["weather"],r["meters"]) for r in views] != route:
        reasons.append("transitions")
    meta = dict(case=path.stem,pack=pack,viewport=viewport,valid=not reasons)
    tables["swarm_runs"].append(dict(**meta,status=status,errors=len(errors),exclude=" ".join(reasons),
        windows=len(runs),views=len(views),config=config,**(build[0] if build else {})))
    for i,run in enumerate(runs):
        # MultiMesh reports a mesh once per batch in 4.7.2. Also show the
        # estimated submission count if expanded to eight instances.
        copies = 8 if run["mode"].startswith("sector") else 1
        tables["swarm"].append(dict(**meta,index=i,**run,copies=copies,
            expanded_primitives=run["primitives"]*copies,expanded_shadows=run["shadow_primitives"]*copies))
    for i,view in enumerate(views):
        tables["swarm_views"].append(dict(**meta,index=i,**view))
    if reasons:
        print(path.stem,"excluded",*reasons)
        return
    images = path.with_name(path.stem+"-images")
    if args.images and images.is_dir():
        compare_images(images,meta)
    # Compare each variant to its own adjacent outer control. Zoom and
    # clipped-frustum results are diagnostic, with no replicated pairs.
    for ref,trial in [(2,4),(6,7),(11,10),(6,8),(11,9),(18,19),(21,20)]:
        a,b = runs[ref],runs[trial]
        record = dict(**meta,reference=ref,trial=trial,mode=b["mode"],actors=b["actors"])
        for field in ("avg_ms","cpu_ms","p95_ms","calls","objects","primitives","shadow_primitives"):
            record[field+"_delta"] = b[field]-a[field]
        tables["swarm_pairs"].append(record)
    print(path.stem,viewport,"calls for 8 shared/split",runs[2]["calls"],runs[4]["calls"],
        "moving sector upload us",[round(runs[i]["upload_us"],1) for i in [19,20]])

for path in sorted(args.source.glob("swarm-*.log")):
    collect(path)
if not tables:
    parser.error("no swarm-*.log files found")
args.out.mkdir(exist_ok=True,parents=True)
for table,records in tables.items():
    with (args.out/(table+".csv")).open("w",newline="") as out:
        writer = csv.DictWriter(out,fieldnames=dict.fromkeys(k for row in records for k in row),lineterminator="\n")
        writer.writeheader()
        writer.writerows(records)
if not tables["swarm_pairs"]:
    parser.error("no valid controls")
