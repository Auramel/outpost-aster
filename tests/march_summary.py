#!/usr/bin/env python3
"""Summarize --natural --march from profile_summary.py, one process at a time.

Transition clocks are simulation seconds observed before the next physics step.
Frames are whole post-draw intervals, in milliseconds. The frame completing the
first shot belongs to the contact window. Snapshots are sampled, never inferred
from transitions (the event log does not record removals or fatal hits).
Event snapshots precede the event. Window snapshots describe the last sample
at or before the worst frame. The distance bins start at 0, 60, 150 and 300 m.
"""
import argparse, ast, csv, math, re, statistics
from bisect import bisect_left
from collections import defaultdict
from pathlib import Path

HZ = 60

def read(folder,name):
    groups = defaultdict(list)
    with (folder/(name+".csv")).open(newline="") as stream:
        for row in csv.DictReader(stream):
            if re.fullmatch(r"(?:control-)?march-[AB]\d+",row["case"]):
                groups[row["case"]].append(row)
    return groups

def step(row):
    ticks = float(row["clock"])*HZ
    if abs(ticks-round(ticks))>.001:
        raise ValueError(f"{row['case']} clock off physics grid")
    return round(ticks)

def snapshot(row):
    units,ranges,states = [ast.literal_eval(row[key]) for key in ("units","ranges","states")]
    if not (len(units)==12 and len(ranges)==4 and ranges[0]==int(row["near"])
            and sum(units)==sum(ranges)==sum(states.values())==int(row["active"])):
        raise ValueError(f"{row['case']} inconsistent sample at {row['clock']}")
    return {"sample_s":row["clock"],**{k:row[k] for k in
        ("active","near","ranges","states","units","kills","storm","physics_ms","drones","engineers")}}

def summarize(run,frames,samples,events,windows,landmarks):
    case = run["case"]
    times,ends = [],[]
    ticks = elapsed = 0
    for index,f in enumerate(frames):
        us = round(float(f["ms"])*1000)
        ticks += int(f["ticks"])
        elapsed += us
        if index!=int(f["frame"]) or elapsed!=round(float(f["at"])*1000) or us<=0:
            raise ValueError(f"{case} inconsistent frame {index}")
        times.append(us/1000)
        ends.append(ticks)
    if (len(times)!=int(run["frames"]) or ticks!=int(run["ticks"]) or elapsed!=round(float(run["seconds"])*1e6)
            or not samples or step(samples[0])!=0 or float(run["warmup"])!=0):
        raise ValueError(f"{case} expected full march from zero")
    sample_ticks = [step(s) for s in samples]
    if sample_ticks!=sorted(sample_ticks) or not set(sample_ticks).issubset(ends+[0]):
        raise ValueError(f"{case} sample clock inconsistent with physics ticks")
    for s in samples:
        snapshot(s)
    events.sort(key=step)
    # The last pre-step observer sees the result of N-1 steps. No assumption
    # about which of the missing units survived to that cutoff is possible.
    horizon = ticks-1
    base = dict(case=case,valid=run["valid"])
    cuts = {}
    for label,tag,ground in [("first_ground","incoming",True),("first_shot","first_shot",False),
            ("first_damage","damage",False),("first_ground_damage","damage",True),
            ("first_z39","z39",False),("first_ground_z39","z39",True)]:
        found = [e for e in events if e["event"]==tag and (not ground or int(e["kind"])==0)
            and (tag!="incoming" or float(e["travel"])==0)]
        item = dict(**base,event=label,count=len(found),status="observed" if found else "censored",
            observed_through_s=horizon/HZ)
        if found:
            e = found[0]
            tick = step(e)
            if tick>horizon:
                raise ValueError(f"{case} event beyond observed steps")
            position = bisect_left(ends,tick)
            cuts[label] = position
            item.update(clock_s=e["clock"],tick=tick,frame=position,frame_end_ms=frames[position]["at"])
            if int(e["unit"])>=0:
                item.update(unit=e["unit"],kind=e["kind"],z_m=e["z"],travel_s=e["travel"])
            prior = bisect_left(sample_ticks,tick)-1
            if prior>=0:
                item.update(snapshot(samples[prior]))
        landmarks.append(item)
    for key in ("active","near","physics_ms"):
        sample = max(samples,key=lambda s:float(s[key]))
        landmarks.append(dict(**base,event="max_"+key,status="sample",**snapshot(sample)))

    n = len(frames)
    shot = cuts.get("first_shot",n)
    ground_hit = max(shot,cuts.get("first_ground_damage",n))
    for label,start,stop in [("all",0,n),("before_shot",0,shot),
            ("shot_to_ground_damage",shot,ground_hit),("from_ground_damage",ground_hit,n)]:
        if start==stop:
            continue
        ordered = sorted(times[start:stop])
        size = len(ordered)
        slow = math.ceil(.01*size)
        total = math.fsum(ordered)
        peak = times.index(ordered[-1],start,stop)
        prior = ends[start-1] if start else 0
        count = ends[stop-1]-prior
        sample = samples[bisect_left(sample_ticks,ends[peak]+1)-1]
        row = dict(**base,window=label,first_frame=start,last_frame=stop-1,frames=size,seconds=total/1000,
            ticks=count,ticks_per_frame=count/size,fps=1000*size/total,ms=total/size,median=statistics.median(ordered),
            p95=ordered[math.ceil(.95*size)-1],p99=ordered[math.ceil(.99*size)-1],low=1000*slow/math.fsum(ordered[-slow:]),
            max=ordered[-1],peak_frame=peak,peak_at_ms=frames[peak]["at"],peak_ticks=frames[peak]["ticks"],
            peak_clock_s=ends[peak]/HZ,**snapshot(sample))
        if label=="all":
            for key in ("fps","ms","median","p95","p99","low","max"):
                if abs(row[key]-float(run[key]))>1e-5:
                    raise ValueError(f"{case} {key} disagrees with runs.csv")
        windows.append(row)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("summary_dir",type=Path)
    folder = parser.parse_args().summary_dir
    runs,frames,samples,events = [read(folder,k) for k in ("runs","march_frames","samples","transitions")]
    if not runs or runs.keys()!=frames.keys() or runs.keys()!=samples.keys() or events.keys()-runs.keys():
        raise ValueError("Check march cases in the four summary tables")
    windows,landmarks = [],[]
    for case,records in runs.items():
        run, = records
        summarize(run,frames[case],samples[case],events[case],windows,landmarks)
    for name,rows in [("march_windows",windows),("march_events",landmarks)]:
        with (folder/(name+".csv")).open("w",newline="") as stream:
            writer = csv.DictWriter(stream,fieldnames=dict.fromkeys(k for row in rows for k in row),lineterminator="\n")
            writer.writeheader()
            for row in rows:
                writer.writerow({k:round(v,6) if isinstance(v,float) else v for k,v in row.items()})
        print(name,len(rows))

if __name__=="__main__":
    main()
