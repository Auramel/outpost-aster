"""Print paired-run medians and audit event schedules independently from timing."""
import json
from statistics import median
import sys
from bench import OUT

METRICS = "fps normalized low p95 p99 worst step_frame rss step_ms render_cpu peak shots".split()


def data(path):
    return json.loads(path.read_text())


def individual(label, case):
    base = OUT/f"{label}-{case}"
    row = data(base.with_suffix(".summary"))
    if case in ("heavy","mixed"):
        window = data(OUT/f"{base.name}-field.json")["native"]["window"]
    else:
        lines = base.with_suffix(".log").read_text().splitlines()
        window = json.loads(next(r for r in lines if r.startswith("SIEGE TIMING approach ")).split(" ",3)[3])
    # Compute ratios and medians before rounding for display.
    row["fps"] = row["frames"] / window["seconds"]
    row["normalized"] = 960 * window["seconds"] / row["ticks"]
    row["step_frame"] = row["ticks"] / row["frames"]
    return row


def compare(case, labels):
    fields = [data(OUT/f"{label}-{case}-field.json") for label in labels]
    orig = fields[0]
    for label, field in zip(labels,fields):
        display = field["native"]["window"]["display"]
        ref = orig["native"]["window"]["display"]
        assert display == ref, (label, {k:(ref.get(k),v) for k,v in display.items() if ref.get(k) != v})
        assert field["meta"]["key"] == orig["meta"]["key"]
        assert field["native"]["planned"] == orig["native"]["planned"]
        differences = dict.fromkeys(["order","time","origin","id","phase","side"],0)
        # "carried" is also set by later pickups. Only carrier is stamped
        # at release. Compare its ordinal to handle different instance IDs.
        ids = [{r["id"]:i for i,r in enumerate(d["releases"])} for d in (orig,field)]
        for a,b in zip(orig["releases"],field["releases"],strict=True):
            ca,cb = [idx[r["carrier"]] if "carrier" in r else None for r,idx in zip((a,b),ids)]
            differences["order"] += int((a["kind"],ca) != (b["kind"],cb))
            differences["time"] += int(abs(a["time"]-b["time"]) > .001)
            for k in ("origin","id","phase","side"):
                differences[k] += int(a.get(k) != b.get(k))
        m = individual(label,case)
        s = {k:m[k] for k in ["peak","front","front_classes","width","shots","losses","stuck",
            "gate","loaded","landed","emergency","intrusion"]}
        print(label,list(differences.values()),list(s.values()),[round(x,2) for x in m["gates"][1]])


def report(case, before, after):
    print(case, *METRICS)
    groups = []
    for group in [before,after]:
        rows = [individual(label,case) for label in group]
        values = {k:median(r[k] for r in rows) for k in METRICS}
        groups.append(values)
        print(",".join(group), *[round(v,3) for v in values.values()])
        print("ranges", *[(k,min(r[k] for r in rows),max(r[k] for r in rows))
                         for k in ("fps","normalized","worst","rss")])
    print("change %",round(100*(groups[1]["fps"]/groups[0]["fps"]-1),2))
    if case in ["heavy","mixed"]:
        compare(case,before+after)


if __name__ == "__main__":
    for case in sys.argv[3:]:
        report(case,sys.argv[1].split(","),sys.argv[2].split(","))
