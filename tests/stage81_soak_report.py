"""Audit one process only. Excluded windows and every long interval stay in the output."""
from bisect import bisect_left, bisect_right
from collections import Counter
import csv
import json
from statistics import median

from stage81_hitch import ERRORS, tails
from stage8 import scale
from stage8_report import check_front, write_csv

KEYS = (71,83,101)
DISPLAY = dict(aa=0,internal="(1892, 792)",upscale=1,viewport="(3440, 1440)")
TAGS = ("HITCH_SCHEMA","SOAK_START","RAW_US","BATTLE RESULT","SOAK_WINDOW","HITCH_FRAME",
        "HITCH_FOCUS","SOAK_RESTART","SOAK_END")


def schedule(mode):
    rows = []
    for third in range(1,4 if mode=="full" else 2):
        for i in range(144 if mode=="full" else 2):
            rows.append((third,"air" if i%2 else "ground",KEYS[i//2%3]))
        if mode!="smoke":
            rows.append((third,"relief",71))
    return rows


def read_log(path, errors):
    tags = {tag:[] for tag in TAGS}
    expected = []
    with path.open(errors="replace") as stream:
        for line in stream:
            if any(error in line for error in ERRORS):
                errors.append(line.strip()[:240])
            for tag in TAGS:
                if line.startswith(tag+" "):
                    tags[tag].append(json.loads(line[len(tag)+1:]))
                    if not tag.startswith("HITCH"):
                        expected.append(tag)
                    break
    return tags,expected


def load_host(path, receipt, errors):
    with path.open() as stream:
        host = [{k:(float(v) if v else None) for k,v in row.items()} for row in csv.DictReader(stream)]
    if not host or any(b["monotonic"]<=a["monotonic"] or b["epoch"]<=a["epoch"] for a,b in zip(host,host[1:])):
        raise ValueError("Missing or non-monotone host samples")
    if (host[0]["epoch"]-receipt["epoch"]>3 or
            receipt["elapsed"]-(host[-1]["monotonic"]-host[0]["monotonic"])>3 or
            any(r["gap_ms"]>1500 or not r["rss"] for r in host)):
        errors.append("Gaps in system sampling")
    if any(r["another_game"] for r in host):
        errors.append("Competing game or trace process")
    return host


def check_staff(s):
    return (s["running"] and s["visual"] and not s["lost"] and s["stock_ok"] and
            s["staff"]==s["views"]==s["bodies"]==19-s["losses"]+s["recruits"] and
            0 < s["staff"] <= 19)


def check_display(s):
    return (s["hz"]==60 and s["rate"]==1 and not s["cap"] and not s["vsync"] and
            s["size"]=="(3440, 1440)" and s["mode"] in (3,4) and abs(s["scale"]-.55)<.0001 and
            s["display"]==DISPLAY)


def check_relief(r):
    if (not r or r["planned"]!=[2000,1000] or r["issued"]!=r["planned"] or r["wave"]!=3000
            or not r["finished"] or r["regular_total"]<=0 or r["during"]<=0 or
            r["before"]+r["during"]+r["after"] != r["regular_total"] or
            r["delay"]!=120 or r["vacancy"]<34-.05 or r["arrival"]-r["vacancy"]<120
            or not r["arrivals"] or not r["losses"] or len(r["history"])!=12):
        return False
    if not {1,2,3}.issubset({p[1] for p in r["phases"]}):
        return False
    alive,hits,kills,staff,phase = r["on_arrival"]
    if min(alive,hits,kills,staff)<=0 or phase!=2:
        return False
    for i,(step,total,active,lost,ground,air,extra) in enumerate(r["history"],1):
        if step!=60+i*960 or total!=active+lost or total!=ground+air+extra:
            return False
    return True


def audit_window(w,raw,host,epochs,kind,turn,key,third,front):
    a,b = w["start"],w["end"]
    dt = sum(raw)
    seconds = dt*1e-6
    n = len(raw)
    ticks = w["steps"]
    failures = []
    if (len(ticks)!=n or any(type(t) is not int or not 0<=t<=8 for t in ticks)
            or sum(ticks)!=960 or b["step"]-a["step"]!=960 or not w["rendered"] or not w["real_time"]
            or abs(b["staff_clock"]-a["staff_clock"]-16)>.002 or b["at_us"]-a["at_us"]!=dt
            or abs(seconds-16)>.2 or abs((b["epoch"]-a["epoch"])-seconds)>.1):
        failures.append("clock")
    if not a["focus"] or not b["focus"] or a["focus_losses"]!=b["focus_losses"] or a["unfocused"]!=b["unfocused"]:
        failures.append("focus")
    if not all(check_staff(s) for s in (a,b)):
        failures.append("staff")
    if not all(check_display(s) for s in (a,b)):
        failures.append("display")
    if any(s["storm"]!=int(kind=="ground") for s in (a,b)):
        failures.append("weather")
    if kind=="relief":
        if not (a["regular"] and b["regular"] and w["regular_all"]):
            failures.append("regular")
    else:
        if (front["key"]!=key or front["frames"]!=n or front["lost_focus"] or
                abs(front["seconds"]-seconds)>.001 or
                abs(front["max_ms"]-max(raw)*.001)>.0001 or w["peak_alive"]!=3000 or
                any(s["pool"]!=3000 or s["storm"]!=int(kind=="ground") for s in front["samples"])):
            failures.append("battle")
        try:
            check_front(front,3000,kind=="air")
            scale.validate_combat(front,True,f"turn {turn}")
        except ValueError as exc:
            failures.append(str(exc))
    subset = host[bisect_left(epochs,a["epoch"]):bisect_right(epochs,b["epoch"])]
    if len(subset)<40:
        failures.append("system coverage")
    summary = dict(turn=turn,third=third,case=kind,key=key,window=w["index"],eligible=not failures,
                   rejection=" | ".join(failures),seconds=seconds,steps=sum(ticks),first_us=a["at_us"],last_us=b["at_us"],
                   min_staff=w["min_staff"],losses=b["losses"]-a["losses"],arrivals=b["recruits"]-a["recruits"],
                   crew_shots=b["crew_shots"]-a["crew_shots"],shots=b["shots"]-a["shots"],kills=b["killed"]-a["killed"],
                   alive0=a["alive"],alive1=b["alive"],peak_alive=w["peak_alive"],
                   physics_ms=w["physics_us"]/960000,process_ms=w["process_us"]/n/1000,
                   view_ms=w["view_us"]/n/1000,survey_ms=w["survey_us"]/1000,
                   probe_us=w["probe_us"]/n,probe_max_us=w["probe_max_us"],**tails(raw))
    for k in ("rss","footprint","wired","swap"):
        values = [s[k] for s in subset if s[k] is not None]
        if values:
            summary[k+"_mib"] = median(values)/2**20
    return summary


def classify(row):
    # A location, never a proof of GPU stalls or a particular external process.
    if not row["frame"]:
        return "scene_transition"
    if not row.get("focus",1):
        return "unfocused"
    half = row["dt_us"]*.5
    if row.get("probe_prev_us",0)+row.get("survey_us",0)>=half:
        return "recorder_or_survey"
    if row["max_gap_ms"]>=500 and row["max_gap_ms"]*1000>=half:
        return "host_observer_late"
    for field in ("crew_us","swarm_us","audio_us","view_us","physics_us","process_us","render_us"):
        if row.get(field,0)>=half:
            return field[:-3]
    return "outside_callbacks_or_mixed"


def bursts(tags, host, epochs, offset):
    columns, = tags["HITCH_SCHEMA"]
    prior = None
    context = []
    peaks = []
    for values in tags["HITCH_FRAME"]:
        if len(values)!=len(columns):
            raise ValueError("Mismatched hitch columns")
        row = dict(zip(columns,values))
        if prior and row["serial"]<=prior["serial"]:
            raise ValueError("Duplicate or unordered hitch frames")
        context.append(row)
        if row["dt_us"]>50000:
            # Callback wall intervals overlap their nested script counters.
            # Name only the largest interval, never attribute the root cause.
            phase = {k:row[k] for k in ("idle_us","physics_us","process_us","after_process_us","render_us")}
            phase["between_us"] = max(0,row["dt_us"]-sum(phase.values()))
            biggest = max(phase,key=phase.get)
            onset = offset+(row["at_us"]-row["dt_us"])/1e6
            end = offset+row["at_us"]/1e6
            lo,hi = max(0,bisect_right(epochs,onset)-1),min(len(host)-1,bisect_left(epochs,end))
            bracket = host[lo:hi+1]
            peak = dict(**row,largest_interval=biggest,epoch=round(end,6),host_span_s=epochs[hi]-epochs[lo],
                        max_gap_ms=max(s["gap_ms"] for s in bracket),observer_max_us=max(s["sample_us"] for s in bracket))
            for k in ("thermal","pressure","rss","wired","footprint","swap"):
                peak[k+"_before"] = host[lo][k]
                peak[k+"_after"] = host[hi][k]
            for k in ("pageins","bytes_read","faults","switches","user_ticks","system_ticks"):
                if None not in (host[hi][k],host[lo][k]):
                    peak[k+"_delta"] = host[hi][k]-host[lo][k]
            if prior and row["serial"]==prior["serial"]+1:
                for k in columns:
                    if "PIPELINE_COMPILATIONS_" in k or k in ("buffer_bytes","resources","pages","nodes","kills","audio_requests"):
                        if row[k] is not None and prior[k] is not None:
                            peak[k+"_delta"] = row[k]-prior[k]
            peak["location"] = classify(peak)
            peaks.append(peak)
        prior = row
    return context,peaks


def summarize(rows,full):
    out = []
    for part in ((0,1,2,3) if full else (0,)):
        for kind in ("ground","air","relief"):
            for key in (0,*KEYS):
                pairs = [(r,raw) for r,raw in rows if r["case"]==kind and (not key or r["key"]==key)
                         and (not part or part==r["third"])]
                if not pairs or (kind=="relief" and key):
                    continue
                frames = [dt for _,raw in pairs for dt in raw]
                record = dict(third=part,case=kind,key=key,windows=len(pairs),
                              rejected=sum(not r["eligible"] for r,_ in pairs),**tails(frames))
                # Relief contains approach, release, flight and contact, never
                # present its heterogeneous frame tail as a controlled scene.
                if kind=="relief":
                    record["low001"] = None
                for field in ("physics_ms","process_ms","view_ms","rss_mib","wired_mib","footprint_mib","probe_us"):
                    values = [r[field] for r,_ in pairs if field in r]
                    if values:
                        record[field] = median(values)
                out.append(record)
    return out


def compare_thirds(pools):
    early = {(r["case"],r["key"]):r for r in pools if r["third"]==1}
    changes = []
    for late in pools:
        if late["third"]!=3:
            continue
        first = early[late["case"],late["key"]]
        for field in ("fps","low","low001","p95","p99","maximum","over50","physics_ms","view_ms",
                      "footprint_mib","rss_mib","probe_us"):
            a,b = first.get(field),late.get(field)
            if None not in (a,b):
                changes.append(dict(case=late["case"],key=late["key"],field=field,first=a,last=b,delta=b-a,
                                    percent=100*(b-a)/a if a else None))
    return changes


def analyze(folder,receipt):
    mode = receipt["mode"]
    plan = schedule(mode)
    errors = list(receipt["errors"])
    if receipt["status"] or not receipt["unchanged"]:
        errors.append("Exit status or input identity")
    host = load_host(folder/"host.csv",receipt,errors)
    epochs = [r["epoch"] for r in host]
    tags,seen = read_log(folder/"soak.log",errors)
    order = ["SOAK_START"]
    for third,kind,key in plan:
        order += ["SOAK_WINDOW"]*12 if kind=="relief" else ["RAW_US","BATTLE RESULT","SOAK_WINDOW"]
        order.append("SOAK_RESTART")
    if seen!=order+["SOAK_END"]:
        raise ValueError(f"Incomplete or unordered process, {len(seen)} markers")
    start, = tags["SOAK_START"]
    end, = tags["SOAK_END"]
    if (not start["release"] or start["driver"]!="metal" or start["renderer"]!="forward_plus" or
            not start["focus"] or start["mode"]!=mode or start["count"]!=end["turns"] or
            end["turns"]!=len(plan) or start["pid"]!=end["pid"] or end["pid"]!=receipt["pid"]):
        errors.append("Release, renderer, focus, PID or plan mismatch")
    if (end["focus_losses"] or end["unfocused"] or not end["focus"] or
            any(event[4] and not event[3] for event in tags["HITCH_FOCUS"])):
        errors.append("Focus lost during the run, including between trials")
    offset = start["epoch"]-start["at_us"]*1e-6
    context,peaks = bursts(tags,host,epochs,offset)
    windows = iter(tags["SOAK_WINDOW"])
    fights = iter(zip(tags["RAW_US"],tags["BATTLE RESULT"]))
    resets = tags["SOAK_RESTART"]
    last = start["at_us"]
    rows = []
    high_frames = Counter()
    for turn,((third,kind,key),reset) in enumerate(zip(plan,resets),1):
        if (reset["turn"]!=turn or reset["key"]!=key or reset["case"]!=kind or
                not last<=reset["created_us"]<reset["at_us"] or
                abs(reset["epoch"]-reset["at_us"]*1e-6-offset)>.1 or not reset["focus"]
                or reset["orphans"] or reset["nodes"]!=3 or reset["subscriptions"]!=1):
            errors.append(f"{turn} restart, clock, orphan or focus error")
        if kind=="relief" and not check_relief(reset["relief"]):
            errors.append(f"{turn} ordinary event or relief validation")
        last = reset["created_us"]
        for index in range(1,13 if kind=="relief" else 2):
            w = next(windows)
            raw,front = (w["raw"],None) if kind=="relief" else next(fights)
            if (w["index"]!=index or w["case"]!=kind or w["turn"]!=turn or
                    w["start"]["step"]!=60+960*(index-1) or
                    not last<=w["start"]["at_us"]<w["end"]["at_us"]<reset["at_us"] or
                    index>1 and last!=w["start"]["at_us"]):
                errors.append(f"{turn}/{index} chronology")
            row = audit_window(w,raw,host,epochs,kind,turn,key,third,front)
            if not row["eligible"]:
                errors.append(f"{turn}/{index} {row['rejection']}")
            rows.append((row,raw))
            last = row["last_us"]
            high_frames.update((turn,index,i,dt) for i,dt in enumerate(raw,1) if dt>50000)
        last = reset["at_us"]
    if not sum(r["crew_shots"] for r,_ in rows):
        errors.append("No garrison fire during the run")
    if high_frames!=Counter((r["turn"],r["window"],r["frame"],r["dt_us"]) for r in peaks if r["frame"]):
        errors.append("Hitch context does not match the raw intervals")
    active = sum(row["seconds"] for row,_ in rows)
    duration = (end["at_us"]-start["at_us"])*1e-6
    if (duration>receipt["elapsed"]+.1 or end["at_us"]<last or
            mode=="full" and min(active,duration,receipt["elapsed"])<7200):
        errors.append("Insufficient active or process duration")
    pools = summarize(rows,mode=="full")
    for filename,items in (("windows",[r for r,_ in rows]),("restarts",[{k:v for k,v in r.items() if k!="relief"} for r in resets]),
                           ("context",context),("over50",peaks),("tails",pools),("change",compare_thirds(pools) if not errors else [])):
        if items:
            write_csv(folder/(filename+".csv"),items)
    report = dict(mode=mode,seconds=duration,load_seconds=active,turns=len(resets),windows=len(rows),
                  frames=sum(r["frames"] for r,_ in rows),over50=sum(high_frames.values()),
                  over50_outside_windows=len(peaks)-sum(high_frames.values()),
                  max_us=max(max(raw) for _,raw in rows),rejections=errors,
                  focus_losses=end["focus_losses"],unfocused=end["unfocused"],
                  crew_shots=sum(r["crew_shots"] for r,_ in rows),recruits=sum(r["arrivals"] for r,_ in rows),
                  relief=[r["relief"] for r in resets if r["relief"]],
                  active_stage_counts=dict(Counter(r["location"] for r in peaks if r["frame"])),
                  clock_s=[min(r["seconds"] for r,_ in rows),max(r["seconds"] for r,_ in rows)],
                  restart_vram_mib=[resets[0]["vram"]/2**20,resets[-1]["vram"]/2**20],
                  probe_median_us=median(r["probe_us"] for r,_ in rows),
                  probe_max_us=max(r["probe_max_us"] for r,_ in rows))
    for field in ("rss","wired","footprint","thermal","pressure","swap","gap_ms","observer_pct"):
        values = [h[field] for h in host if h.get(field) is not None]
        report[field] = [min(values),max(values)] if values else None
    return report
