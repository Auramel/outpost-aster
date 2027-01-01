#!/usr/bin/env python3
"""Read run_probe logs without pooling frames from different matches."""
import argparse, csv, json, statistics, re
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("source",type=Path)
parser.add_argument("out",type=Path)
args = parser.parse_args()
args.out.mkdir(exist_ok=True,parents=True)
tables = {}
runs = {}
median = statistics.median

def add(table, row):
    tables.setdefault(table,[]).append(row)

def stats(path):
    payload = json.loads(path.read_text())
    if not payload.get("runs"):
        return
    record = payload["runs"][0]
    name = path.stem
    scene,label = name.rsplit("-",1)
    if not re.fullmatch("[AB][0-9]+",label):
        return
    if len(payload["runs"])!=1 or payload["status"] or payload["errors"]:
        raise ValueError(f"{name}: failed probe")
    samples = record["samples"]
    flags = record["args"]
    seconds = float(flags[flags.index("--seconds")+1])
    pack = payload["command"]
    method = "pck" if "--main-pack" in pack else "source"
    buffers = record["gpu_buffers"]
    scale = int(flags[flags.index("--render-scale")+1])
    mode = int(flags[flags.index("--upscale")+1]) if "--upscale" in flags else 0
    valid = (record["seed"]==723 and record["seconds"]>=seconds and record["display"]=="(3440, 1440)"
        and record.get("focused", True)
        and buffers["viewport"]==record["display"] and not record["vsync"] and not record["max_fps"]
        and not record["lost"] and buffers["internal"]==str((3440*scale//100,1440*scale//100))
        and buffers["upscale"]==mode and buffers["aa"]==(7 if mode in [3,5] else 6))
    row = dict(case=name,source=method,valid=valid,**buffers)
    for k in ["warmup","seed","display","seconds","frames","ticks","fps","low","ms","median",
            "p95","p99","max","over_16.67","over_33.33","over_50.0","draws","primitives",
            "rendered","map_ms","build_ms","max_fps","vsync","lost"]:
        row[k] = record[k]
    for k in ["active","near","turrets","battery","drones","engineers","fill","storm","physics_ms",
            "process_ms","setup_ms","view_cpu","view_gpu","objects","nodes","orphans","static_mib",
            "renderer_mib","texture_mib","buffer_mib"]:
        row[k] = statistics.mean(s[k] for s in samples)
    for k in ["active","near","drones","engineers","storm","clock"]:
        row[k+"_min"] = min(s[k] for s in samples)
        row[k+"_max"] = max(s[k] for s in samples)
    row["rss_peak_mib"] = max((x[1] for x in payload["rss_mib"]),default=None)
    row["mounts_firing"] = sum(n>0 for n in record["per_mount"].values())
    if full_battery(scene):
        row["valid"] = row["valid"] and row["mounts_firing"]==30
    row["shots"] = sum(record["shots"])
    row["ticks_per_frame"] = record["ticks"]/record["frames"]
    counts=record.get("tick_counts",[])
    if counts:
        if sum(counts)!=record["ticks"] or len(counts)!=record["frames"]:
            raise ValueError(f"{name}: tick totals")
        row["ticks_max"]=max(counts)
        row["ticks_capped"]=counts.count(8)
        row["worst_ticks"]=counts[record["frame_ms"].index(max(record["frame_ms"]))]
    if "look" in samples[0]:
        row["look"]=samples[0]["look"]
        row["fov"]=samples[0]["fov"]
    for i in range(len(samples[0]["units"])):
        row[f"kind{i}"]=statistics.mean(s["units"][i] for s in samples)
    if "frame_ms" in record and not record.get("march"):
        for i,ms in enumerate(record["frame_ms"]):
            add("frames",dict(case=name,frame=i,ms=ms,ticks=counts[i]))
    for event in record.get("march",[]):
        add("transitions",dict(case=name,**dict(zip(["clock","unit","kind","event","z","travel"],event))))
    if record.get("march"):
        at=0.
        for i,ms in enumerate(record["frame_ms"]):
            at+=ms
            add("march_frames",dict(case=name,frame=i,at=at,ms=ms,ticks=counts[i]))
    for k in ["eye","units","center","stock","kills"]:
        row[k+"_start"],row[k+"_end"]=samples[0][k],samples[-1][k]
    for i,n in enumerate(record["shots"]):
        row["T"+str(i+1)]=n
    row.update(prewindow=record["start"],first_by_kind=record["spawn_ms"],args=" ".join(flags))
    add("scaling" if scene.startswith("scale-") else "burst" if scene.startswith("burst-") else "runs",row)
    add("mounts",dict(case=name,**record["per_mount"]))
    for s in samples:
        add("samples",dict(case=name,relative_ms=s["at"]-samples[0]["at"],**{k:v for k,v in s.items() if k!="at"}))
    for i,frame,ms,ok,next_ms in record.get("events",[]):
        add("works",dict(case=name,event=["order","build","breach","repair_wall","repair_turret"][int(i)],
            frame=frame,call_ms=ms,next_ms=next_ms,ok=ok))
    runs.setdefault(scene,{})[label]=row

def full_battery(scene):
    return re.fullmatch(r"(?:control-)?fixed(?:-\d+x)?",scene) is not None

def load_check(a,b,scene=""):
    reasons = []
    if not a["valid"] or not b["valid"] or a["source"]!=b["source"] or a["args"]!=b["args"] or a["seed"]!=b["seed"]:
        reasons.append("setup")
    if full_battery(scene) and (a["mounts_firing"]!=30 or b["mounts_firing"]!=30):
        reasons.append("not_all_firing")
    if a["eye_start"]!=b["eye_start"] or any(a.get(k)!=b.get(k) for k in ["look","fov"]):
        reasons.append("camera")
    if any(a[k]!=b[k] for k in ["turrets","battery"]):
        reasons.append("fleet")
    for k,absolute,fraction in [("active",1,.02),("near",2,.04),("shots",3,.10),("drones",.5,.1),
            ("engineers",.5,.15),("storm",.05,0),("mounts_firing",1,0)]:
        if abs(a[k]-b[k])>max(absolute,max(a[k],b[k])*fraction):
            reasons.append(k)
    for k in [f"kind{i}" for i in range(len(a["units_start"]))]:
        if abs(a[k]-b[k])>max(1,max(a[k],b[k])*.1):
            reasons.append(k)
    for k in ["T1","T2","T3","T4","T5"]:
        if abs(a[k]-b[k])>max(3,max(a[k],b[k])*.2):
            reasons.append(k)
    return reasons

for path in sorted(args.source.glob("*.json")):
    if re.search(r"-[AB]\d+$",path.stem):
        stats(path)
for scene,rows in runs.items():
    pairs=[]
    for label,a in sorted(rows.items()):
        other = "B"+label[1:]
        if not label.startswith("A") or other not in rows:
            continue
        b = rows[other]
        reasons=load_check(a,b,scene)
        add("pairs",dict(scene=scene,attempt=label[1:],comparable=not reasons,exclude=" ".join(reasons),fps_a=a["fps"],fps_b=b["fps"]))
        if not reasons:
            pairs.append((a,b))
    # Secondary sensitivity check. Match without replacement, using load only.
    # Preserve the original chronological pairs and their exclusions separately.
    a_list = sorted(label for label in rows if label.startswith("A"))
    b_list = sorted(label for label in rows if label.startswith("B"))
    def distance(left,right):
        a,b = rows[left],rows[right]
        if load_check(a,b,scene):
            return None
        return sum(abs(a[k]-b[k])/max(1,a[k],b[k]) for k in
            ["active","near","shots","T1","T2","T3","T4","T5","mounts_firing","engineers","drones","storm"])
    def match(i,available):
        if i==len(a_list):
            return 0,[]
        left=a_list[i]
        options=[match(i+1,available)]
        for right in available:
            cost=distance(left,right)
            if cost is not None:
                total,tail=match(i+1,tuple(x for x in available if x!=right))
                options.append((cost+total,[(left,right),*tail]))
        return min(options,key=lambda item:(-len(item[1]),item[0],item[1]))
    assignments = match(0,tuple(b_list))[1]
    for left,right in assignments:
        a,b = rows[left],rows[right]
        add("matched",dict(scene=scene,a=left,b=right,load_distance=distance(left,right),
            shots_a=a["shots"],shots_b=b["shots"],fps_a=a["fps"],fps_b=b["fps"]))
    selected=[(rows[left],rows[right]) for left,right in assignments]
    for table,subset in [("comparison",pairs),("sensitivity",selected)]:
        if not subset:
            continue
        result=dict(scene=scene,pairs=len(subset))
        for k in ["fps","low","ms","median","p95","p99","max","over_16.67","over_33.33","over_50.0",
                "ticks_per_frame","physics_ms","process_ms","setup_ms","view_cpu","view_gpu","draws","primitives","rendered",
                "static_mib","rss_peak_mib","renderer_mib","texture_mib","buffer_mib","active","near","drones","engineers","shots"]:
            a,b=[median(p[i][k] for p in subset) for i in [0,1]]
            result[k+"_a"],result[k+"_b"],result[k+"_delta"]=a,b,b-a
        result["fps_pct"]=result["fps_delta"]/result["fps_a"]*100
        add(table,result)
def comparable_flags(row):
    return re.sub(r" --upscale [0-9]+","",re.sub(r" --render-scale [0-9]+","",row["args"]))

# Compare a scaler only with the native run from the same block.
for scene,rows in runs.items():
    group=scene.split("-")[0]
    if group not in ["scale","burst"]:
        continue
    for label,b in sorted(rows.items()):
        a=runs.get(group+"-100-0",{}).get(label)
        if not a:
            continue
        reasons=load_check(dict(a,args=comparable_flags(a)),dict(b,args=comparable_flags(b)))
        if group=="burst" and min(a["mounts_firing"],b["mounts_firing"])!=30:
            reasons.append("not_all_firing")
        add("scaling_pairs",dict(reference=a["case"],case=b["case"],comparable=not reasons,
            exclude=" ".join(reasons),shots_native=a["shots"],shots=b["shots"],
            fps_native=a["fps"],fps=b["fps"],fps_pct=(b["fps"]/a["fps"]-1)*100 if not reasons else ""))
for name,rows in tables.items():
    with (args.out/(name+".csv")).open("w",encoding="utf-8",newline="") as stream:
        writer=csv.DictWriter(stream,fieldnames=dict.fromkeys(k for r in rows for k in r),lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({k:round(v,6) if isinstance(v,float) else v for k,v in row.items()})
    print(name,len(rows))
