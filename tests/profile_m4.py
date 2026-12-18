"""Compact profile_summary outputs and siege_timing windows without pooling frames."""
import argparse
import csv
import gzip
import json
import math
import statistics as stats
from pathlib import Path

from swarm_perf import expected_units

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("work", type=Path)
parser.add_argument("dest", type=Path)
parser.add_argument("--paired", nargs="*", default=[], metavar="A1:B1",
                    help="Chronological natural pairs, in A:B order regardless of launch order")
options = parser.parse_args()
paired = [item.split(":") for item in options.paired]
labels = {run for pair in paired for run in pair}
if len(labels) != 2 * len(paired) or any(len(pair) != 2 for pair in paired):
    parser.error("Use unique A:B pairs")
work, dest = options.work, options.dest
dest.mkdir(parents=True, exist_ok=True)
(dest/'.gdignore').touch()
windows, details, frames, loads, shots, setups = [], [], [], [], [], []
size = "(3440, 1440)"
native = {"aa": 6, "upscale": 0, "internal": size, "viewport": size}


def frame_stats(block, scene, label, rows, seconds, valid):
    # time (ms), interval (us), physical step count, ground, air, band, group
    dt = [x[1] / 1000 for x in rows]
    ordered = sorted(dt)
    count = len(dt)
    slow_count = math.ceil(.01 * count)
    ticks = [x[2] for x in rows]
    worst = dt.index(ordered[-1])
    entry = dict(block=block, scene=scene, run=label, valid=valid, frames=count, seconds=seconds,
                 fps=count / seconds, mean=sum(dt)/count, median=stats.median(dt),
                 p95=ordered[math.ceil(.95*count)-1], p99=ordered[math.ceil(.99*count)-1],
                 low=1000/stats.mean(ordered[-slow_count:]), maximum=dt[worst],
                 over33=sum(x>33.33 for x in dt), over50=sum(x>50 for x in dt),
                 over100=sum(x>100 for x in dt), ticks=sum(ticks), max_ticks=max(ticks),
                 worst_index=worst, worst_at_s=rows[worst][0]/1000, worst_ticks=ticks[worst])
    assert abs(sum(dt) - 1000*seconds) < .1, entry
    windows.append(entry)
    for i, row in enumerate(rows):
        frames.append([block,scene,label,i,*row])
    return worst


def read_block(block, summary):
    path = work/summary/"runs.csv"
    if not path.exists():
        return
    with path.open() as stream:
        for record in csv.DictReader(stream):
            name = record["case"]
            scene, label = name.rsplit("-", 1)
            raw = work/block/name
            obj = json.loads(raw.with_suffix(".json").read_text())
            r, = obj["runs"]
            lines = raw.with_suffix(".log").read_text().splitlines()
            load = [s for s in lines if s.startswith(("ASTER MIXED", "ASTER DISPLAY", "ASTER CAPACITY"))]
            args = r["args"]
            ground = int(args[args.index("--stress-count")+1]) if "--stress-count" in args else 80
            expected = expected_units(ground)
            ok = record["valid"] == "True" and r["focused"] and r["window_mode"] in (3,4) and r["screen"] == size
            ok &= (r["gpu_buffers"] == native and not obj["errors"] and obj["status"] == 0
                   and f"ASTER MIXED {expected}" in load
                   and any(f"starting_enemies={ground+40} | turrets=21 | artillery=2 | drone_slots=8 | engineer_slots=5" in s for s in load))
            if "--swarm" in args or ground != 80:
                fixture = r.get("fixture", {})
                ok &= (fixture.get("units") == expected and fixture.get("cap") == [ground, 40]
                       and fixture.get("ground") == ground and fixture.get("air") == 40
                       and fixture.get("mounts") == [10, 3, 4, 4] and fixture.get("t5") == 2
                       and len(r["per_mount"]) == 23 and min(r["per_mount"].values()) > 0)
            elapsed = 0
            rows = []
            for ms,ticks in zip(r["frame_ms"], r["tick_counts"]):
                elapsed += round(ms*1000)
                rows.append([round(elapsed/1000,3), round(ms*1000), ticks])
            assert len(rows)==r["frames"] and sum(x[2] for x in rows)==r["ticks"]
            worst = frame_stats(block,scene,label,rows,r["seconds"],ok)
            for key in ["p95","p99","low","fps","median"]:
                assert abs(windows[-1][key]-float(record[key])) < .01, (key, name)
            samples = r["samples"]
            at = rows[worst][0]
            snap = min(samples,key=lambda x:abs(x["at"]-samples[0]["at"]-at))
            details.append(dict(block=block,scene=scene,run=label,closest_sample_ms=snap["at"]-samples[0]["at"],
                                active=snap["active"],near=snap["near"],drones=snap["drones"],
                                engineers=snap["engineers"],storm=snap["storm"],units=snap["units"]))
            record["valid"]=ok
            loads.append(dict(block=block,**record))
            shots.append(dict(block=block,case=name,**r["per_mount"]))
            setups.append(dict(block=block,case=name,focused=r["focused"],mode=r["window_mode"],
                               screen=r["screen"],setup=" / ".join(load)))
            if not ok:
                print("Excluded",block,name)


def read_timing(path):
    name = path.stem.removeprefix("timing-")
    data = {}
    for line in path.read_text().splitlines():
        if line.startswith(("SIEGE TIMING ","SIEGE FRAMES ")):
            _, kind, tag, raw = line.split(" ",3)
            data[kind,tag] = json.loads(raw)
    setup, gap = (data["TIMING",k] for k in ("setup","gap"))
    ok = (setup["buffers"] == native and setup["mode"] in (3,4) and setup["arch"]=="arm64"
          and setup["window"]==setup["screen"]==size and setup["size"] in (size,"(3440.0, 1440.0)") and setup["seed"]==723
          and setup["vsync"]==setup["max_fps"]==0 and setup["scale"]==1
          and setup["mounts"] in ([2,0,1,0],[6,0,1,0]) and abs(gap["tick_error"]) <= .01)
    for tag in ("release","approach"):
        block = 'paired' if name in labels else 'natural'
        r, rows = data["TIMING",tag],data["FRAMES",tag]
        good = (ok and not r['failed'] and r['focused'] and r['buffers']==native
                and len(rows)==r['frames'] and abs((r["end"]-r["start"])*60-sum(x[2] for x in rows))<.1
                and abs(r["end"]-r["start"]-r["seconds"])<=.2
                and (r["max_gain"]>0 if tag=="release" else r["max_band"]>0))
        i = frame_stats(block,tag,name,rows,r['seconds'],good)
        assert abs(windows[-1]['fps'] - r['fps'])<.01 and abs(windows[-1]['maximum'] - r['max_ms'])<.01
        first = next((row for row in rows if row[3]+row[4]), None) if tag=="release" else None
        timing.append(dict(case=name,window=tag,valid=good,ground=rows[i][3],air=rows[i][4],band=rows[i][5],
                           group=rows[i][6],first_departure_ms=first[0] if first else "",
                           departure_frame_ms=first[1]/1000 if first else "",first_roster=first[3:5] if first else "",
                           first_ticks=first[2] if first else "",setup=setup,gap=gap,**r))
        if not good:
            print("Excluded",tag,name)


def save(name, table):
    if not table:
        return
    with (dest/(name+".csv")).open("w", newline="") as stream:
        writer=csv.DictWriter(stream,fieldnames=dict.fromkeys(k for row in table for k in row),lineterminator="\n")
        writer.writeheader()
        for row in table:
            writer.writerow({k:round(x,5) if isinstance(x,float) else x for k,x in row.items()})


timing = []
for folder, summary in (("raw","summary"), ("ab","ab-summary"), ("control","control-summary"), ("active","active-summary")):
    read_block(folder,summary)
for path in sorted(work.glob("timing-*.log"),key=lambda p:p.stat().st_mtime_ns):
    read_timing(path)
save("windows",windows)
save("worst",details)
save("runs",loads)
save("mounts",shots)
save("environment",setups)
save("natural",timing)
lookup={(row["case"],row["window"]):row for row in timing}
pairs=[]
for a,b in paired:
    for tag in ("release","approach"):
        left,right=lookup[a,tag],lookup[b,tag]
        reasons=[]
        if left["setup"]["mounts"] != right["setup"]["mounts"]:
            reasons.append("mounts")
        if not (left["valid"] and right["valid"]):
            reasons.append("setup")
        for key in ("first_roster","max_gain","max_band","max_group"):
            if left[key]!=right[key]:
                reasons.append(key)
        if abs(left["max_ground"]-right["max_ground"])>1:
            reasons.append("ground")
        row=dict(a=a,b=b,window=tag,comparable=not reasons,exclude=" ".join(reasons))
        for key in ("fps","p95_ms","p99_ms","max_ms","first_departure_ms","departure_frame_ms","over_50","over_100",
                    "first_roster","max_ground","max_band","max_group"):
            row[key+"_a"],row[key+"_b"]=left[key],right[key]
        pairs.append(row)
save("natural_pairs",pairs)
for prefix in ("ab","control","active"):
    for file in ("pairs","comparison"):
        path=work/(prefix+"-summary")/(file+".csv")
        if path.exists():
            (dest/(prefix+"-"+file+".csv")).write_bytes(path.read_bytes())
# Store the original integer intervals, not a histogram.
with (dest/"frames.csv.gz").open("wb") as stream:
    payload = "block,scene,run,frame,at_ms,us,ticks,ground,air,band,group\n"
    payload += "".join(",".join(map(str,row+[""]*(11-len(row))))+"\n" for row in frames)
    stream.write(gzip.compress(payload.encode(),mtime=0))
groups = {}
for r in windows:
    if r['valid']:
        groups.setdefault((r["block"],r["scene"],r["run"][0]),[]).append(r)
summary=[]
for (block,scene,version), items in groups.items():
    line=dict(block=block,scene=scene,version=version,n=len(items))
    for k in ["fps","low","mean","median","p95","p99","maximum","over33","over50","over100"]:
        values=[r[k] for r in items]
        line[k]=stats.median(values)
        line[k+"_min"]=min(values)
        line[k+"_max"]=max(values)
    summary.append(line)
    print(block,scene,version,len(items),*[round(line[k],2) for k in ("fps","low","p95","p99","maximum","maximum_max")])
save("medians",summary)
# Separate diagnostic processes. Do not mix them into scored windows.
entries, starts = [], []
for path in sorted(work.glob("entry-*.log")) + sorted(work.glob("diag-entry.log")):
    label = path.stem.replace("entry-", "")
    for line in path.read_text().splitlines():
        if line.startswith("ENTRY DATA "):
            info = json.loads(line[11:])
            if "spawn_ms" not in info:
                continue
            entries.append(dict(run=label, **{k:v for k,v in info.items() if k != 'diag'}))
            for stage, values in info.get("diag",{}).items():
                starts.append(dict(run=label,match=info["match"],stage=stage,count=values[0],
                                   sum_us=values[1],max_us=values[2]))
        if line.startswith("ENTRY FRAMES "):
            rows = json.loads(line[13:])
            first = next(i for i,row in enumerate(rows) if row[4])
            before, stop = rows[max(0, first-1)], rows[first]
            entries[-1].update(departure_ms=stop[3],air_plus_ground=stop[4],caves_ready=before[5],
                               loaders=before[7:9],surfaces_pre=before[6],surfaces_post=stop[6],
                               pipelines=[r[9] for r in rows[first-1:first+4]],
                               next_ms=[r[1]/1000 for r in rows[first+1:first+4]],
                               draws=[r[10] for r in rows[first-1:first+4]])
save("entry", entries)
save("start_costs", starts)

diag, contacts, lens = [], [], []
for path in sorted((work/"diag").glob("*.json")):
    data = json.loads(path.read_text())
    r, = data["runs"]
    assert data["status"]==0 and not data["errors"] and not r['lost']
    focused = r["focused"]
    if not focused:
        print("Excluded diagnostic", path.stem)
    if "volley" in r:
        v = r["volley"]
        assert len(v["times_ms"]) == r["frames"]
        series = [dict(zip(v["columns"],row)) for row in v["rows"]]
        samples = r["samples"]
        # The first pre-draw callback spans staging. Keep the actual timed
        # interval and discard the phase breakdown of this partial frame.
        start = v["first"]
        for i,ms in enumerate(r["frame_ms"]):
            series[start+i]["dt_us"]=round(ms*1000)
        for k in ("physics_to_process_us","process_to_pre_us","pre_to_post_us"):
            series[start][k]=-1
        if "exit_at" in v:
            assert v["exit_at"]==start+r["frames"] and len(series)-v["exit_at"]==70
            for sec in range(0,16,4):
                selection=[a for a in series[start:v["exit_at"]]
                           if sec*1e6 <= a["at_us"]-v["start_us"] < (sec+4)*1e6]
                lens.append(dict(run=path.stem,focused=focused,second=sec,
                                 scorches_start=selection[0]["scorches"],scorches_end=selection[-1]["scorches"],
                                 worst_ms=max(a["dt_us"] for a in selection)/1000,
                                 avg_ms=stats.mean(a["dt_us"] for a in selection)/1000))
        for phase,rows in [("main",series[v["first"]:v["first"]+r["frames"]]),
                           ("exit",series[v.get("exit_at",len(series)):])]:
            if not rows:
                continue
            peak=max(rows,key=lambda i:i["dt_us"])
            item = dict(run=path.stem,phase=phase,focused=focused,frames=len(rows),buffer=r["gpu_buffers"] if phase=="main" else v["exit_buffers"],
                        eye=samples[0]["eye"],look=samples[0]["look"],
                        fov=samples[0]["fov"] if phase=="main" else v["exit_fov"],
                        shots=r["shots"] if phase=="main" else "",active=peak["active"],
                        worst_s=sum(x["dt_us"] for x in rows[:rows.index(peak)+1])/1e6,
                        ticks=peak["ticks"],scorches=[rows[0]["scorches"],peak["scorches"],rows[-1]["scorches"]],
                        over33=sum(x["dt_us"]>33330 for x in rows),over50=sum(x["dt_us"]>50000 for x in rows))
            for key in ["dt_us","physics_to_process_us","process_to_pre_us","pre_to_post_us","view_cpu_ms","view_gpu_ms","draws"]:
                vals=[x[key] for x in rows if x[key]>=0]
                item[key] = stats.mean(vals) if vals else ""
                item[key+"_worst_frame"] = peak[key]
            item["p95_us"]=sorted(x["dt_us"] for x in rows)[math.ceil(.95*len(rows))-1]
            diag.append(item)
    else:
        stat, = (json.loads(s[8:]) for s in path.with_suffix(".log").read_text().splitlines() if s.startswith("CONTACT "))
        for group,counts in zip(("flight","area","aim"),stat):
            names="calls trace_us candidates contact_us parts boxes triangles hits max_trace_us".split()
            rec=dict(zip(names,counts))
            full=rec['calls'] if group!="area" else 0
            # Explicit query object, exclude array and dictionary results. No estimate of allocator bytes.
            contacts.append(dict(run=path.stem,group=group,focused=focused,frames=r["frames"],seconds=r["seconds"],**rec,
                                 queries=full,exclude_arrays=full,ray_results=rec['calls']+full+rec['candidates'],
                                 contact_dicts=rec['candidates']+rec['triangles']+rec['hits'],
                                 trace_pct=rec["trace_us"]/r["seconds"]/1e4,contact_pct=rec["contact_us"]/r["seconds"]/1e4))
save("diagnostics",diag)
save("contacts",contacts)
save("lens",lens)
