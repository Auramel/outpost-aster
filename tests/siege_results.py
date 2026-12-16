#!/usr/bin/env python3
"""Stage 3 instrumented runs. Keep single-factor probes separate from real-time comparisons."""
import argparse, csv, json, statistics, subprocess, sys
from pathlib import Path
from collections import defaultdict

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("work",type=Path)
parser.add_argument("out",type=Path)
parser.add_argument("--images",action="store_true")
args = parser.parse_args()
args.out.mkdir(exist_ok=True,parents=True)
tables = defaultdict(list)

def add(table,**row):
    tables[table].append(row)

def records(path,tag):
    for line in path.read_text(errors="replace").splitlines():
        if line.startswith(tag+" "):
            yield json.loads(line[len(tag)+1:])

def cpu(path):
    for data in records(path,"ASTER MARCH COST"):
        block=data.pop("blocks_us")
        medians=data.pop("median_us")
        add("cpu",case=path.stem,**data,**medians)
        for i in range(len(block["tick"])):
            add("cpu_blocks",case=path.stem,dense=data["dense"],block=i,**{k:v[i] for k,v in block.items()})
    for data in records(path,"ASTER MARCH CAVES"):
        timings=data.pop("us")
        add("caves",case=path.stem,**data,total_us=sum(timings),**{f"cave{i}":us for i,us in enumerate(timings)})
    for data in records(path,"ASTER MARCH SERIES"):
        add("history",case=path.stem,**data)
    for data in records(path,"ASTER MARCH ROUTES"):
        add("routes",case=path.stem,**data)
    for data in records(path,"ASTER POSE COST"):
        add("poses",case=path.stem,**data)

def isolate(path):
    tag=path.stem[6:]
    output=path.with_suffix(".json")
    proc=json.loads(output.read_text()) if output.exists() else {}
    groups=list(records(path,"ASTER ISOLATE"))
    views=list(records(path,"ASTER FRONT"))
    ok=proc.get("status")==0 and not proc.get("errors") and len(views)==len(groups)>0
    add("diagnostics",case=tag,exit=proc.get("status"),errors=len(proc.get("errors",[])),complete=ok,
        views=len(views),finished=len(groups),args=" ".join(proc["command"][proc["command"].index("--")+1:]).split(" --capture-dir")[0] if proc else "")
    if not ok:
        return
    for view,group in zip(views,groups):
        add("views",case=tag,**view)
        for i,(name,count,ms,calls,primitives,objects) in enumerate(group):
            refs=[j for j,x in enumerate(group) if x[0]=="base"]
            left=max((j for j in refs if j<=i),default=refs[0])
            right=min((j for j in refs if j>=i),default=refs[-1])
            base=(group[left][2]+group[right][2])/2
            add("isolation",case=tag,zoom=view["zoom"],index=i+1,factor=name,count=count,
                frame_ms=ms,control_ms=base,delta_ms=ms-base,draws=calls,primitives=primitives,objects=objects)
    directory=args.work/("trial-"+tag)
    if args.images and directory.exists():
        from PIL import Image,ImageChops
        from frame_compare import metrics
        reference=Image.open(directory/"01-base.png").convert("RGB")
        for img in sorted(directory.glob("*.png")):
            with Image.open(img) as frame:
                add("material_images",case=tag,image=img.name,**metrics(ImageChops.difference(frame.convert("RGB"),reference)))

def volley(path):
    proc=json.loads(path.read_text())
    if proc["errors"] or proc["status"] or len(proc["runs"])!=2:
        raise ValueError(f"{path}: incomplete volley")
    for record in proc["runs"]:
        trace=record["volley"]
        raw=[dict(zip(trace["columns"],row)) for row in trace["rows"]]
        start=trace["first"]
        timed=raw[start:]
        if len(timed)!=record["frames"]:
            raise ValueError(f"{path}: unmatched samples")
        peak=trace["times_ms"].index(max(trace["times_ms"]))
        meta=dict(case=path.stem,run=record["run"])
        for i,row in enumerate(raw):
            add("volley_frames",**meta,index=i-start,ms=trace["times_ms"][i-start] if i>=start else "",**row)
        summary={k:record[k] for k in ["fps","low","p95","p99","max","shots","ticks","frames","ms","draws","primitives"]}
        add("volley",**meta,**summary,mounts=sum(n>0 for n in record["per_mount"].values()),
            spawn_ms=trace["spawn_us"]/1000,partial_ms=trace["times_ms"][0],peak_index=peak,
            peak_ticks=timed[peak]["ticks"],peak_physics_us=timed[peak]["physics_to_process_us"],
            peak_marks=timed[peak]["scorches"],pre_max_ms=max([r["dt_us"] for r in raw[1:start]] or [0])/1000)
        for s in range(0,16,4):
            chunk=[r for r in timed[1:] if s*1e6<=r["at_us"]-trace["start_us"]<(s+4)*1e6]
            if not chunk:
                continue
            valid=[r for r in chunk if r["ticks"] and r["physics_to_process_us"]>0]
            ticks=sum(r["ticks"] for r in valid)
            add("volley_steps",**meta,start_s=s,frames=len(chunk),
                mean_ms=statistics.mean(r["dt_us"] for r in chunk)/1000,
                ms_per_tick=sum(r["physics_to_process_us"] for r in valid)/1000/ticks if ticks else "",
                ticks_per_frame=sum(r["ticks"] for r in chunk)/len(chunk),
                max_ticks=max(r["ticks"] for r in chunk),marks=statistics.mean(r["scorches"] for r in chunk))

for path in sorted(args.work.glob("*.log")):
    if path.stem.startswith("front-"):
        isolate(path)
    elif path.stem.startswith(("march-cost-","march-eq-","pose-","routes")):
        cpu(path)
for path in sorted((args.work/"volleys").glob("*.json")):
    volley(path)
for name,rows in tables.items():
    with (args.out/(name+".csv")).open("w",encoding="utf-8",newline="") as stream:
        writer=csv.DictWriter(stream,fieldnames=dict.fromkeys(k for row in rows for k in row),lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({k:round(v,6) if isinstance(v,float) else v for k,v in row.items()})
    print(name,len(rows))
