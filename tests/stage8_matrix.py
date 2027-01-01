"""Serial AB/BA matrix with an explicit manifest of accepted windows."""
import argparse
import json
import sys
import time
from pathlib import Path
from stage8 import D, trial
from stage8_report import get, write_csv

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from oa_workspace import preflight, supervise


def matrix(section):
    if section == "core":
        for key in (71,83,101):
            for case in ("ground","air","heavy","mixed"):
                for n in (1500,3000):
                    for q in ("low","high"):
                        yield q,case,n,key
    elif section == "curve":
        for case in ("ground","air","march"):
            for n in (100,500,1000,1500,2000,2500,3000):
                if case != "march" and n in (1500,3000):
                    continue
                for key in ((71,83,101) if n in (1500,3000) else (71,)):
                    for q in ("low","high"):
                        yield q,case,n,key
    elif section == "idle":
        for key in (71,83,101):
            for case in ("empty","open","inside"):
                for q in ("low","high"):
                    yield q,case,0,key
    elif section == "metal":
        for case in ("ground","air","heavy","mixed","march","empty","open","inside"):
            for n in ((0,) if case in ("empty","open","inside") else (1500,3000)):
                for q in ("low","high"):
                    yield q,case,n,71


def run(section, label, versions, previous):
    output = D / (label+"-"+section+".csv")
    manifest = output.with_suffix(".json")
    try:
        prior = json.loads(manifest.read_text()) if manifest.exists() else {}
        if not isinstance(prior, dict):
            raise ValueError(manifest)
    except ValueError as exc:
        print("REINDEX", manifest, repr(exc), flush=True)
        prior = {}
    done, rows = {}, []

    def save(entries):
        tmp = manifest.with_suffix(".tmp")
        tmp.write_text(json.dumps(entries, indent=2))
        tmp.replace(manifest)

    for i, spec in enumerate(matrix(section)):
        quality,case,n,key = spec
        stem = "_".join(map(str,spec))
        field = case in ("mixed","heavy")
        suffix = stem+"-"+case+"-field.json" if field else stem+"/result.json"
        for version in versions[::(-1 if i%4 in (1,2) else 1)]:
            k = version+"/"+stem
            root = D/version
            prefix = f"{label}-{section}-"
            # Inspect existing attempts without consuming the three fresh retries.
            # Even a .log without a result must remain untouched.
            used = set()
            if root.is_dir():
                for folder in root.iterdir():
                    num = folder.name.removeprefix(prefix)
                    if folder.name.startswith(prefix) and num.isdecimal() and (
                            any(folder.glob(stem+"-"+case+"*")) if field else (folder/stem).exists()):
                        used.add(int(num))
            candidates = []
            if isinstance(prior.get(k), str):
                candidates.append(D/prior[k])
            candidates.extend(root/tag/suffix for tag in previous)
            candidates.extend(root/(prefix+str(a))/suffix for a in sorted(used))
            fresh = max(used, default=-1)+1
            attempts = [(p, None) for p in dict.fromkeys(candidates) if p.is_file()]
            for a in range(fresh, fresh+3):
                tag = prefix+str(a)
                attempts.append((root/tag/suffix, tag))
            for path, tag in attempts:
                if tag is not None:
                    # Check before launching the game, outside the measured frames.
                    preflight("stage8", 6_000_000_000 if section == "metal" else 60_000_000)
                try:
                    if tag is not None:
                        trial(version, tag, *spec, trace=section=="metal")
                    row = get(path)
                    if ("cpu" not in row or ("gpu" in row) != (section=="metal") or row["build"] != version
                            or tuple(row[x] for x in ("quality","case","n","key")) != spec):
                        raise ValueError(path)
                    relative = str(path.relative_to(D))
                except Exception as exc:
                    print("REJECT" if tag else "OMIT", path, repr(exc), flush=True)
                    continue
                if prior.get(k) != relative:
                    save(prior | done | {k: relative})
                done[k] = relative
                rows.append(row)
                print("OK", k, round(row["fps"],2), round(row["low"],2), row["tag"], flush=True)
                break
    save(done)
    write_csv(output, rows)
    pending = len(list(matrix(section))) * len(versions)-len(done)
    print(time.asctime(), output, "missing", pending, flush=True)
    return pending


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("label")
    p.add_argument("before")
    p.add_argument("after")
    p.add_argument("sections", nargs="+", choices=("core","curve","idle","metal"))
    p.add_argument("--previous", nargs="+", default=[])
    args = p.parse_args()
    if args.before == args.after:
        p.error("Two distinct builds required")
    missing = 0
    for value in (args.label, args.before, args.after, *args.previous):
        if not value or Path(value).name != value or value in (".",".."):
            p.error("Use directory names, not paths")
    supervise("stage8", 6_000_000_000 if "metal" in args.sections else 60_000_000, exclusive=True)
    for section in args.sections:
        try:
            missing += run(section, args.label, [args.before,args.after], args.previous)
        except Exception as exc:
            print("INCOMPLETE SECTION", section, repr(exc), flush=True)
            missing += 1
    if missing:
        raise SystemExit(f"Missing {missing} windows or interrupted sections")
