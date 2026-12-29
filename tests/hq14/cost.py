"""Aggregate independent HQ-14 profiles. Time units are milliseconds per physics tick."""
import json
from statistics import mean
import sys
from bench import OUT

NAMES = ["bug", "draw_pose", "walk", "sand", "ray", "joints", "assault", "grid",
         "turrets", "find", "move", "pose", "sight", "batch", "event", "intent",
         "support", "transform", "clear", "walk_body", "air_slide", "ram_slide"]


def costs(base):
    line = next(s for s in base.with_suffix(".log").read_text().splitlines() if s.startswith("DIAG14 "))
    timings, totals, reasons, packet, wadi = json.loads(line[7:])
    window = json.loads(base.with_name(base.name+"-field.json").read_text())["native"]["window"]
    out = {"packet": packet, "wadi": wadi}
    for key in ["gate_damage","gate_repair"]:
        out[key] = [b-a for a,b in zip(window["start"][key],window["end"][key])]
    for name, ix in [("march",[0]),("peak",[1]),("contact",[2]),("window",[1,2])]:
        rows = [r for r in timings if r[0] in ix]
        n = len(rows)
        if not n:
            continue
        if name == 'window':
            assert n == window["ticks"], (n,window["ticks"])
        calls, incl = [dict(zip(NAMES, map(sum,zip(*(totals[i][j] for i in ix))))) for j in [0,1]]
        counts = {}
        for i in ix:
            for k, row in reasons[i].items():
                counts[k] = list(map(sum,zip(counts.get(k, [0,0,0]), row)))
        calls["slide"] = sum(x[0] for x in counts.values())
        incl["slide"] = sum(x[1] for x in counts.values())
        incl = {k:v/n/1000 for k,v in incl.items()}
        # Exclude immediate, timed children only. Eager reads like joints or
        # precise hits can occur under several parents and remain overlapping.
        own = {p:round(incl[p]-sum(incl[c] for c in children.split()),3) for p, children in
               {"bug":"move pose sight", "move":"walk", "walk":"sand slide intent walk_body",
                "sand":"clear transform support", "turrets":"find",
                "assault":"grid batch event"}.items()}
        between = [b[4]*1e-6 for a,b in zip(rows,rows[1:]) if b[4] and b[3]==a[3]]
        cpu = mean(r[1] for r in rows)/1000
        wall = mean(r[2] for r in rows)/1000
        phases = {"steps":n, "cpu":round(cpu,3), "wall":round(wall,3),
                  "engine_cpu":round(mean(between),3) if between else None,
                  "engine_samples":len(between), "own":own, "calls":calls,
                  "inclusive":{k:round(v,3) for k,v in incl.items()},
                  "slides":dict(sorted(counts.items(), key=lambda kv:-kv[1][1]))}
        out[name] = phases
        print(name,n,phases["cpu"],phases["engine_cpu"],own)
        if name=="window":
            print(phases["inclusive"])
            print("slide",calls["slide"],list(phases["slides"].items())[:12])
    base.with_suffix(".costs").write_text(json.dumps(out,indent=2))
    print("wadi",wadi, "gate",out["gate_damage"],out["gate_repair"])


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        costs(OUT/arg)
