"""Independent replay from a closed G15 series, archival and paired comparisons."""
import argparse
import json
import math
from pathlib import Path
import shutil
import statistics
import sys
import time

import garrison_measure as gm
import stage8
import stage8_report
from stage81_series import sequence, verify

OUT = gm.ROOT/".tools/results/stage81"
GROUPS = ("core","field","idle","small")
METRICS = ("fps","low","p50","p95","p99","cpu","physics","sim","view","draws","prim","rss",
           "min_staff","last_shots","losses","empty_person_s","live0","live1","peak")
KEY = ("quality","case","n","build")


def read(path, candidate):
    stage8.D = path
    result = {}
    manifest = path/("candidate.json" if candidate else "inputs.json")
    for group in GROUPS:
        prefix = "v81"+group
        spec = json.loads((path/(prefix+"-spec.json")).read_text())
        if spec["plan"]!=[list(k) for k in sequence(group,candidate)] or spec["inputs"]!=gm.digest(manifest):
            raise ValueError(f"{group} parameters changed")
        listing = json.loads((path/(prefix+".json")).read_text())
        if len(listing)!=len(spec["plan"]):
            raise ValueError(f"{group} incomplete")
        for build,q,c,n,key in spec["plan"]:
            source = path/listing[f"{build}/{q}_{c}_{n}_{key}"]
            if not source.resolve().is_relative_to(path) or not source.is_file():
                raise ValueError(source)
            row = gm.sample(source,build)
            if (row["build"],row["quality"],row["case"],row["n"],row["key"])!=(build,q,c,n,key):
                raise ValueError("Swapped input")
            if row["steps"]!=960 or abs(row["seconds"]-16)>.2 or not row["tag"].startswith(prefix+"-"):
                raise ValueError(source)
            result.setdefault((q,c,n,build),[]).append(row)
        print(path.name,group,len(listing),flush=True)
    return result


def summarize(series, data):
    for keys, values in data.items():
        if [v["key"] for v in values]!=[71,83,101]:
            raise ValueError(keys)
        flat = sorted(x for v in values for x in v["_raw"])
        n = len(flat)
        summary = dict(series=series,**dict(zip(KEY,keys)),samples=len(values),frames=n,
                       min_s=min(x["seconds"] for x in values),max_s=max(x["seconds"] for x in values),
                       maximum=max(flat)/1000, over33=sum(x["over33"] for x in values),
                       over50=sum(x["over50"] for x in values), low001=gm.tail(flat),
                       slowest_n=math.ceil(n*.001), slowest_fps=1e6/statistics.mean(flat[-math.ceil(n*.001):]))
        for metric in METRICS:
            if all(isinstance(v.get(metric),(int,float)) for v in values):
                summary[metric]=statistics.median(v[metric] for v in values)
        # Match the profiler's 0, 4, 8, 12, 16 second snapshots. A death
        # can happen on either edge. Do not interpolate a time of death.
        if all(not v["arrivals"] for v in values):
            samples = [[x["staff"] for x in v["_timeline"]] for v in values]
            summary.update(staff_seconds_min=4*sum(sum(r[1:]) for r in samples),
                           staff_seconds_max=4*sum(sum(r[:-1]) for r in samples))
        yield summary


def pairs(data):
    for (q,c,n,build),right in data.items():
        if build!="B19":
            continue
        def matched(source):
            return all(left[metric]==target[metric] for left,target in zip(source,right,strict=True)
                       for metric in ("key","machine","opening","guns_initial","stock0","shipments","pre_shipments"))
        for ref in ("A","B0","B15","Bsim"):
            if (q,c,n,ref) not in data:
                continue
            left=data[q,c,n,ref]
            full = all(r["min_staff"]==gm.STAFF[r["build"]] and not r["losses"] for r in left+right)
            ammo = not any(r["empty_person_s"] for r in left+right)
            fire = all(not gm.STAFF[r["build"]] or r["last_shots"] or c not in ("air","mixed") for r in left+right)
            controlled = c not in ("mixed","heavy") and ref!="Bsim"
            valid = full and ammo and fire and controlled and matched(left)
            delta = [1000/b["fps"]-1000/a["fps"] for a,b in zip(left,right,strict=True)]
            change = [100*(a["fps"]/b["fps"]-1) for a,b in zip(left,right,strict=True)]
            yield dict(quality=q,case=c,n=n,source=ref,dest=build,comparable=valid,full=full,
                       ammo=ammo,fire=fire,served=matched(left),ms=statistics.median(delta),
                       pct=statistics.median(change),pct71=change[0],pct83=change[1],pct101=change[2])


def archive(path, candidate):
    # Revalidate every signed input against the frozen tree before retiring
    # only these app bundles. A directory move preserves all raw relative paths.
    dest = OUT/path.name
    if dest.exists() or path.parent!=gm.BASE or path.resolve()!=path:
        raise ValueError(path)
    verify(path,candidate)
    apps = [path/k/"pack/Measure.app" for k in (("B0","B19") if candidate else gm.STAFF)]
    if set(path.rglob("*.app"))!=set(apps) or any(f.is_symlink() for f in path.rglob("*")):
        raise ValueError("Unexpected export or link")
    if any(f.suffix==".trace" for f in path.rglob("*")):
        raise ValueError("Inspect remaining trace first")
    report = dict(removed=sum(f.stat().st_size for app in apps for f in app.rglob("*") if f.is_file()),
                  before=shutil.disk_usage(path).free)
    path.rename(dest)
    for app in apps:
        shutil.rmtree(dest/app.relative_to(path))
    time.sleep(2.)
    report.update(after=shutil.disk_usage(dest).free,kept=sum(f.stat().st_size for f in dest.rglob("*") if f.is_file()))
    print(report)
    (dest/"disk.json").write_text(json.dumps(report,indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("name")
    parser.add_argument("--candidate",action="store_true")
    parser.add_argument("--archive",action="store_true")
    parser.add_argument("--against")
    args = parser.parse_args()
    if not args.name.isidentifier() or (args.against and not args.against.isidentifier()):
        parser.error("Use a local series name")
    sys.path.insert(0,str(gm.ROOT/"scripts"))
    from oa_workspace import Workspace,supervise
    supervise("stage81",50_000_000)
    with Workspace().task_lock("stage8"):
        path=(gm.BASE if args.archive else OUT)/args.name
        data=read(path,args.candidate)
        overview=list(summarize(args.name,data))
        stage8_report.write_csv(OUT/(args.name+"-samples.csv"),overview)
        stage8_report.write_csv(OUT/(args.name+"-cost.csv"),list(pairs(data)))
        if args.against:
            baseline=read(OUT/args.against,False)
            table=[]
            for row in overview:
                key=tuple(row[k] for k in KEY)
                a,b=baseline[key],data[key]
                if not all(x["machine"]==y["machine"] and x["key"]==y["key"] for x,y in zip(a,b,strict=True)):
                    raise ValueError(key)
                old,=summarize(args.against,{key:a})
                for k in ["fps","low","p95","p99","maximum","over50","cpu","physics","sim","view","draws","prim","rss"]:
                    if k not in row or k not in old:
                        continue
                    u,v=old[k],row[k]
                    table.append(dict(zip(KEY,key),metric=k,before=u,after=v,pct=100*(v/u-1) if u else "",
                                      delta=v-u,wins=sum((x[k]<y[k] if k in ("fps","low") else x[k]>y[k])
                                                         for x,y in zip(a,b,strict=True))))
            stage8_report.write_csv(OUT/"paired.csv",table)
        if args.archive:
            archive(path,args.candidate)


if __name__=="__main__":
    main()
