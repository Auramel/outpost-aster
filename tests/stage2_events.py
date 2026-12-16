#!/usr/bin/env python3
"""Extract stage 2 event traces and diagnostic controls. Frame and run indices start at zero."""
import argparse, csv, json, re, shlex
from collections import defaultdict
from pathlib import Path

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("source",type=Path,nargs="?",default=root/".tools/tmp/perf02")
parser.add_argument("output",type=Path,nargs="?",default=root/"docs/performance_02")
args = parser.parse_args()
tables = defaultdict(list)

def context(path, data):
    command = data.get("command",[])
    peak = max((value for at,value in data.get("rss_mib",[])),default=None)
    pack = Path(command[command.index("--main-pack")+1]).name if "--main-pack" in command else "source" if command else ""
    return dict(case=path.stem,pack=pack,status=data.get("status"),errors=len(data.get("errors",[])) if data else None,
        process_peak_mib=peak,args=shlex.join(command[command.index("--")+1:]).replace(str(path.parent),"<input>") if "--" in command else "")

def volley(path, data, run):
    trace = run["volley"]
    start, times, columns = trace["first"], trace["times_ms"], trace["columns"]
    if len(trace["rows"]) != start+len(times) or len(times) != run["frames"] or not times:
        raise ValueError(f"{path}: frame count mismatch")
    peak = start+times.index(max(times))
    key = dict(case=path.stem,run=run["run"])
    summary = {**key,**context(path,data),**{k:trace.get(k) for k in
        ["spawn_us","warm_quill_us","warmup_us","start_us","first","pipelines_before"]},
        "first_partial_ms":times[0],"peak_frame":peak,"peak_ms":max(times),"prewindow_shots":run["start"]}
    counters = columns[columns.index("draws")+1:]
    if len(counters) != len(trace["pipelines_before"]):
        raise ValueError(f"{path}: pipeline columns")
    prev = dict(zip(counters,trace["pipelines_before"]))
    seen = set()
    for i, values in enumerate(trace["rows"]):
        if len(columns) != len(values):
            raise ValueError(f"{path}: row {i}")
        row = dict(zip(columns,values))
        timed = times[i-start] if i>=start else None
        markers = []
        if i==0:
            markers.append("spawn")
        if i==start:
            markers.append("window_start")
            summary["first_interval_us"] = row["dt_us"]
        if i==peak:
            markers.append("window_peak")
            for name in ["ticks","physics_to_process_us","process_to_pre_us","pre_to_post_us"]:
                summary["peak_"+name] = row[name]
        for name in ["T1","T2","T3","T4","T5","blast_cursor","scorches","wound_cached","plate_cached"]:
            if row[name] != prev.get(name,0):
                markers.append(name)
        for event, occurred in [("quill",row["quills"]),("rock",row["rocks"]),
                ("T5",row["T5"]>prev.get("T5",0)),("blast",row["blast_cursor"]!=prev.get("blast_cursor",0))]:
            if occurred:
                first = event not in seen
                seen.add(event)
                markers.append(("first_" if first else "repeat_")+event)
                if first:
                    summary[event+"_frame"] = i
                    summary[event+"_interval_us"] = row["dt_us"]
                if event in ("quill","rock"):
                    field = ("first_" if first else "repeat_")+event+"_max_us"
                    summary[field] = max(summary.get(field,0),row[event+"_max_us"])
        changes = {"delta_"+k:row[k]-prev[k] for k in counters}
        if any(changes.values()):
            markers.append("pipeline")
        tables["volley_frames"].append({**key,"frame":i,"first_in_window":int(i==start),
            "window_frame":i-start if i>=start else None,"timed_ms":timed,"events":" ".join(markers),**row,**changes})
        prev = row
    tables["volley"].append(summary)

def fields(text):
    return dict(re.findall(r'\b(\w+)=(\([^)]*\)|\{.*\}|\[.*\]|\S+)',text))

def session(meta, lines):
    summary = {**meta,"complete":0}
    match = {}
    last = 0
    for line in lines:
        if line.startswith("SESSION sample "):
            row = json.loads(line[len("SESSION sample "):])
            seconds = row["s"]-last
            tables["session"].append(dict(case=meta["case"],segment_s=round(seconds,6),**row))
            last = row["s"]
        elif line.startswith("SESSION menu_ms="):
            summary.update(fields(line))
        elif line.startswith("SESSION match "):
            match = dict(case=meta["case"],match=int(line.split()[2]),**fields(line))
            tables["session_matches"].append(match)
        elif line.startswith("SESSION menu "):
            match.update({"menu_"+k:v for k,v in fields(line).items()})
        elif line.startswith("SESSION done "):
            summary.update(fields(line),complete=1)
    warnings = re.findall(r"(\d+) ObjectDB instances were leaked","\n".join(lines))
    summary["objectdb_at_exit"] = int(warnings[-1]) if warnings else 0
    verbose = any("Leaked instance: " in line for line in lines)
    for kind in ["RefCounted","AudioStreamPlaybackWAV","AudioStreamWAV"]:
        summary["reported_"+kind] = sum("Leaked instance: "+kind+":" in line for line in lines) if verbose else ""
    tables["sessions"].append(summary)

def controls(path):
    lines = path.read_text(errors="replace").splitlines()
    sidecar = path.with_suffix(".json")
    data = json.loads(sidecar.read_text()) if sidecar.exists() else {}
    meta = context(path,data)
    if any(line.startswith("SESSION ") for line in lines):
        session(meta,lines)
        for at,value in data.get("rss_mib",[]):
            tables["session_rss"].append(dict(case=path.stem,process_s=at,rss_mib=value))
    info = {}
    for line in lines:
        if line.startswith("POSE ["):
            info["pose_hashes"],info["hash"] = line[5:].split(" HASH ")
        elif line.startswith("ASTER FIXTURES "):
            info.update(fields(line),checks=line.split()[2])
        elif line.startswith("OCCLUDER "):
            info.update(occluder_faces=line.split()[1],build_us=line.split()[3])
        elif line.startswith("LAMPS "):
            info.update(fields(line),intersecting=line.split()[1])
    index = 0
    for line in lines:
        if line.startswith("ASTER POSE COST "):
            tables["pose"].append({**meta,**info,**json.loads(line[len("ASTER POSE COST "):])})
        elif line.startswith("ASTER STILL SCALE "):
            tables["scale_static"].append({**meta,**json.loads(line[len("ASTER STILL SCALE "):])})
        elif line.startswith("ASTER RESIDUE "):
            tables["residue"].append({**meta,**json.loads(line[len("ASTER RESIDUE "):])})
        elif line.startswith("ASTER BIND COST "):
            tables["fixtures"].append({**meta,**info,**json.loads(line[len("ASTER BIND COST "):])})
        elif line.startswith("ASTER FIRST "):
            for item in json.loads(line[len("ASTER FIRST "):]):
                tables["first"].append({**meta,**item})
        elif line.startswith(("ASTER ISOLATE ","TECH ")):
            tech = line.startswith("TECH ")
            values = [json.loads(line[5:])] if tech else json.loads(line[len("ASTER ISOLATE "):])
            for label,count,ms,draws,primitives,rendered in values:
                tables["tech" if tech else "isolation"].append({**meta,**info,"index":index,"factor":label,
                    ("frames" if tech else "changed"):count,"ms":ms,"draws":draws,"primitives":primitives,"rendered":rendered})
                index += 1
        elif line.startswith("HIT "):
            name,distance,reach,angle = line[4:].rsplit(" ",3)
            tables["tech_lights"].append(dict(case=path.stem,name=name,distance=distance,reach=reach,angle=angle))
        elif line.startswith("MATERIAL "):
            _,kind,part,_ = line.split(" ",3)
            tables["tech_materials"].append(dict(case=path.stem,kind=kind,part=part,**fields(line)))

for path in sorted(args.source.glob("volley-*.json")):
    data = json.loads(path.read_text())
    if not data["runs"]:
        raise ValueError(f"{path}: no completed volley")
    for run in data["runs"]:
        volley(path,data,run)
for path in sorted(args.source.glob("*.log")):
    if re.search(r"stage2_|session|soak|first|isolate|effects|inside|tech-(front|bridge)|residue-|masks-front|occlusion-bridge|scale-gallery",path.stem,re.I):
        controls(path)
if not tables:
    parser.error("No completed event traces in "+str(args.source))
args.output.mkdir(exist_ok=True,parents=True)
for name,rows in tables.items():
    columns = dict.fromkeys(k for row in rows for k in row)
    with (args.output/(name+".csv")).open("w",encoding="utf-8",newline="") as stream:
        writer = csv.DictWriter(stream,fieldnames=list(columns),lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    print(name,len(rows))
