"""Run from the imported project root. check, install, run, replay, compare.
All commands accept --case heavy|mixed and --key 71|83 (default both).
check, install, run and inspect accept --edition A|B (default both).
The completed A heavy 83 fixture is read-only. No automatic retries of failed runs.
"""
import argparse
from collections import Counter
import fcntl
import hashlib
from itertools import zip_longest
import json
from pathlib import Path
import re
import subprocess
import sys
import types

sys.dont_write_bytecode = True
ROOT = Path.cwd().resolve()
H = ROOT / ".tools/tmp/hq12"
BASE = H / "behavior"
COPIED = BASE / "siege"
sys.path.insert(0, str(ROOT / "tests/hq12/wadi"))
import probe as w
from hq10_report import behavior, require

require(w.ROOT == ROOT and BASE.resolve() == BASE, "run from the project root without symlinks")
w.BASE = w.control.HQ = BASE
w.COPIED = COPIED
FIXTURE = w.fixture().replace('ROOT / ".tools/tmp/hq12/wadi"', 'ROOT / ".tools/tmp/hq12/behavior"')
PIN = ("A", "heavy", 83)
INSIDE = ".tools/tmp/hq10/siege"
identity_files = ("scripts/red_canyon.gd", "project.godot", "native/aster.gdextension",
                  "native/bin/libaster.template_debug.dylib", "native/bin/libaster.template_release.dylib")


def save(path, data):
    text = json.dumps(data, ensure_ascii=False, indent=2, allow_nan=False)
    if path.exists():
        require(path.read_text() == text, f"preserving different result: {path}")
        return
    with path.open("x") as f:
        f.write(text)


def read(path):
    return json.loads(path.read_text())


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def identity(project):
    return {f: sha(project / f) for f in identity_files}


def harness():
    module = types.ModuleType("siege")
    module.__file__ = str(COPIED / "siege.py")
    exec(compile(FIXTURE, module.__file__, "exec"), module.__dict__)
    module.HERE = H / "A/source/tests/hq10/siege"
    return module


def files(edition):
    source = H / edition / "source"
    siege = harness()
    original = siege.read_files(source)
    patched, replay = w.patch(siege, original)
    info = {"source": edition, "before": siege.digests(original), "after": siege.digests(patched)}
    return source, patched, replay, info


def verify(project, edition):
    source, patched, replay, info = files(edition)
    require(project.resolve() == project, f"unexpected link {project}")
    require(read(project / "hq10-observer.json") == info, "wrong fixture manifest")
    require(harness().read_files(project) == patched, "observer drift")
    require((project / "tests/wadi_replay.gd").read_text() == replay, "replay drift")
    hashes = identity(project)
    require(hashes == identity(source), "source or native library changed")
    return hashes


def install(edition):
    source, patched, replay, info = files(edition)
    BASE.mkdir(exist_ok=True)
    if not COPIED.exists():
        w.control.copy(H / "A/source/tests/hq10/siege", COPIED)
        (COPIED / "siege.py").write_text(FIXTURE)
    require(COPIED.resolve() == COPIED and (COPIED / "siege.py").read_text() == FIXTURE, "wrong fixture")
    project = COPIED / edition
    if not project.exists():
        w.control.copy(source, project)
        siege = w.control.load_file(COPIED / "siege.py")
        siege.install(edition, edition)
        for key, text in patched.items():
            (project / key).write_text(text)
        with (project / "tests/wadi_replay.gd").open("x") as f:
            f.write(replay)
        (project / siege.MANIFEST).write_text(json.dumps(info, indent=2))
    print("verified", project, verify(project, edition))


def target(edition, case, key, label):
    if (edition, case, key) == PIN:
        return H / "wadi/siege/field", "w12"
    return COPIED / edition, label


def field_path(edition, case, key, label):
    project, tag = target(edition, case, key, label)
    return project / INSIDE / f"{tag}-{case}-{key}.json"


def load(edition, case, key, label):
    project, _ = target(edition, case, key, label)
    hashes = verify(project, edition)
    path = field_path(edition, case, key, label)
    cmd = read(path.with_suffix(".command.json"))
    log = path.with_suffix(".stdout").read_text(errors="replace")
    f = read(path)
    meta, s = f["meta"], f["siege"]
    require(cmd[cmd.index("--path")+1] == str(project) and cmd[cmd.index("--fixed-fps")+1] == "60"
            and cmd[cmd.index("--")+1:] == meta["args"] and "--headless" in cmd
            and not any(arg.startswith("--hq10-") for arg in cmd), "wrong ref command")
    require("FIELD DONE " in log and "ERROR:" not in log and not s["issues"], "failed siege")
    require(meta["key"] == key and meta["seconds"] == 206 and meta["sample"] == 2 and
            meta["mode"] == ("storm" if case == "heavy" else "mixed") and
            meta["defense"] == ("heavy" if case == "heavy" else "full") and
            ("--breach" in cmd) == (case == "heavy") and meta["limit"] == 1500
            and not meta["hold"] and not s["window"], "wrong scenario")
    require(f["steps"] == 12360 and len(f["tick_ms"]) == 12360 and
            [x["step"] for x in f["samples"]] == list(range(120, 12361, 120)) and
            [x["step"] for x in s["h11"]["survey"]] == list(range(10080, 10921, 120)),
            "incomplete step, sample or exact ray window")
    stats = behavior(f)
    if (edition, case, key) == PIN:
        require(s["h11"]["floor"] == read(H / "wadi/report.json")["all"]["count"] > 0, "wrong A fixture")
    else:
        require(read(path.with_suffix(".verified.json")) == {"sha": sha(path), "identity": hashes},
                "run provenance mismatch")
    walls = list(s["walls"].values())
    shots = f["samples"][-1]["base"]
    stats.update(path=str(path), identity=hashes, warnings=[l for l in log.splitlines() if "WARNING:" in l],
        peak=f["peak"], active_peak=max(x["siege"]["active"] for x in f["samples"]),
        end_states=Counter(x["end"][0] for x in f["releases"] if "end" in x),
        deaths_by_source=Counter(x["source"] for x in f["releases"] if "death" in x),
        shots=shots["shots"], hmg=shots["hmg"], turret_total=sum(shots["shots"].values()),
        wall_repair=sum(x["repair"] for x in walls), repair_calls=sum(x["repair_calls"] for x in walls),
        wall_damage=sum(x["damage"] for x in walls), events=f["events"],
        **{k: s[k] for k in ("initial", "final", "core_damage", "core_repair", "award_count", "bo_awards",
           "first_intrusion", "first_ground_wall_strike", "by_kind", "by_target", "steps", "issues", "h11")})
    return f, stats


def run(edition, case, key, label):
    project, tag = target(edition, case, key, label)
    path = field_path(edition, case, key, label)
    if (edition, case, key) != PIN and not path.exists():
        require((COPIED / "siege.py").read_text() == FIXTURE, "wrong fixture")
        hashes = verify(project, edition)
        subprocess.run([sys.executable, "-B", COPIED / "siege.py", "run", edition, "ref", tag,
                        case, "--keys", str(key)], check=True)
        save(path.with_suffix(".verified.json"), {"sha": sha(path), "identity": hashes})
    else:
        print("reusing", path, flush=True)
    return load(edition, case, key, label)


def replay(label, candidate="B"):
    load(candidate, "heavy", 83, label)
    w.PROJECT = COPIED / candidate
    w.OUT = field_path(candidate, "heavy", 83, label)
    w.BASE = BASE / (label + f"-{candidate}-wadi")
    w.BASE.mkdir(exist_ok=True)
    log = Path(str(w.OUT) + ".static.stdout")
    if not log.exists():
        require(not Path(str(w.OUT) + ".static").exists(), "partial static fixture")
        w.replay()
    require("HQ12 Wadi static cases" in log.read_text() and "ERROR:" not in log.read_text(), "failed replay")
    if not (w.BASE / "report.json").exists():
        w.report()
    print("static replay", w.BASE / "report.json")


def actors(f):
    ids = {x["id"]: i for i, x in enumerate(f["releases"])}
    ids.update({n: f"ambient/{i}/{kind}" for i, (n, kind) in enumerate(f["meta"]["seeded"])})
    return ids


def parts(f):
    # Compare every release and every synchronized sample, not just averages.
    # Preserve raw IDs separately. The game uses IDs in several decisions.
    ids = actors(f)
    meta = {k: v for k, v in f["meta"].items() if k not in ("args", "pid", "seeded")}
    meta["seeded"] = [kind for _, kind in f["meta"]["seeded"]]
    result = {"settings": meta, "field": {k: v for k, v in f.items() if k not in
              ("meta", "siege", "samples", "tick_ms", "wall_s", "survey_s", "releases")}}
    result["releases"] = [{k: v for k, v in x.items() if k != "id"} for x in f["releases"]]
    result["samples"] = [{k: v for k, v in x.items() if k not in ("physics_ms", "objects", "orphans")}
                         for x in f["samples"]]
    for k, v in f["siege"].items():
        if k == "ground_entries":
            v = [[t, ids.get(n, f"unknown/{n}"), *rest] for t, n, *rest in v]
        elif k == "walls":
            v = sorted(v.values(), key=lambda row: row["title"])
        result["siege/" + k] = v
    return result


def delta(a, b):
    """Count all different leaves. Keep the first examples and their paths."""
    diff = Counter()
    examples = []

    def walk(left, right, path):
        if left == right:
            return
        if isinstance(left, dict) and isinstance(right, dict):
            for key in sorted(left.keys() | right.keys()):
                walk(left.get(key, "<absent>"), right.get(key, "<absent>"), path + [key])
        elif isinstance(left, list) and isinstance(right, list):
            for index, (x, y) in enumerate(zip_longest(left, right, fillvalue="<absent>")):
                walk(x, y, path + [index])
        else:
            diff[str(path[0])] += 1
            if len(examples) < 12:
                examples.append({"path": path, "A": left, "B": right})
    walk(a, b, [])
    return {"different": diff, "examples": examples}


def normalized_trace(row, ids):
    # Keep shape index, geometry, layers, masks, transforms, travel and normals.
    # RIDs are process-local. Bind dynamic contacts by release and static ones by path.
    def actor(n):
        return ids.get(n, f"unknown/{n}")

    def body(binding):
        rid, obj, path, cls, gen, layer, mask, index, shape_id, typ, owner, *geometry = binding
        return [ids.get(obj, path), cls, gen, layer, mask, index, typ, *geometry]

    def collision(hit):
        rid, obj, index, binding, *contact = hit
        if not binding:
            return ["unresolved", obj, index, *contact]
        require(binding[:2] == [rid, obj] and binding[7] == index, "wrong shape binding")
        return [body(binding), *contact]

    def probe(hit):
        if not hit:
            return []
        require(hit[3:5] == [hit[5][0], hit[5][2]], "probe binding mismatch")
        return hit[:3] + [collision(hit[5])] + hit[6:]

    last, op, capsule = row[8:11]
    return {"key": [row[0], actor(row[1]), row[2], row[3]], "state": row[4:8],
            "last": last[:4] + [actor(last[4])] + last[5:] if last else [],
            "motion": [op[0], actor(op[1]), op[2]],
            "contacts": [collision(x) for x in op[3]],
            "capsule": [body(capsule[0]), *capsule[1:]], "short": probe(row[11]), "upper": probe(row[12])}


def trace_check(a, b, paths):
    ids = [actors(f) for f in (a, b)]
    result = {"rows": [0, 0], "contacts": [0, 0], "different": Counter(), "examples": []}
    with open(paths[0] + ".trace", "rb") as left, open(paths[1] + ".trace", "rb") as right:
        for i, pair in enumerate(zip_longest(w.wadi.decode(left), w.wadi.decode(right))):
            values = []
            for side, row in enumerate(pair):
                if row is not None:
                    result["rows"][side] += 1
                    result["contacts"][side] += len(row[9][3])
                values.append(normalized_trace(row, ids[side]) if row is not None else {})
            x, y = values
            if x != y:
                mismatch = delta(x, y)
                result["different"].update(mismatch["different"])
                if len(result["examples"]) < 4:
                    result["examples"].append({"index": i, "A": x.get("key"), "B": y.get("key"),
                                               "diff": mismatch["examples"]})
    require(result["rows"] == [f["siege"]["h11"]["floor"] for f in (a, b)], "incomplete Wadi trace")
    return result


def compare(case, key, labels, candidate="B"):
    (a, sa), (b, sb) = [load(e, case, key, labels[e]) for e in ("A", candidate)]
    diff = delta(parts(a), parts(b))
    result = {"A": sa, candidate: sb, "comparison": diff,
              "different_release_ids": sum(x["id"] != y["id"] for x, y in zip(a["releases"], b["releases"], strict=True)),
              "different_orphan_samples": sum(x["orphans"] != y["orphans"] for x, y in
                                              zip(a["samples"], b["samples"], strict=True))}
    equal = not diff["different"]
    if case == "heavy":
        trace = trace_check(a, b, [sa["path"], sb["path"]])
        result["wadi"] = trace
        equal &= not trace["different"]
        if key == 83:
            records = []
            for path, stats in ((H / "wadi", sa), (BASE / (labels[candidate] + f"-{candidate}-wadi"), sb)):
                data = read(path / "report.json")
                require(data["all"]["count"] == stats["h11"]["floor"], "wrong Wadi report")
                records.append({"all": data["all"], "actions": data["actions"], "by_last": data["by_last"],
                    "replay": [{k: v for k, v in r.items() if k not in ("key", "prior")} for r in data["replay"]]})
            result["replay"] = {"A": records[0], candidate: records[1], **delta(*records)}
            equal &= not result["replay"]["different"]
    result["equal_observed_behavior"] = equal
    report = BASE / f'{labels["A"]}-{labels[candidate]}-{case}-{key}.json'
    save(report, result)
    print("MATCH" if equal else "REVIEW", report, diff["different"], result.get("wadi", {}).get("different"))
    return equal


def token(value):
    if not re.fullmatch(r"[a-zA-Z0-9_]+", value):
        raise argparse.ArgumentTypeError(value)
    return value


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("check", "install", "run", "inspect", "replay", "compare"))
    parser.add_argument("--case", choices=("heavy", "mixed"))
    parser.add_argument("--key", type=int, choices=(71, 83))
    parser.add_argument("--edition", choices=("A", "B", "D"))
    parser.add_argument("--candidate", choices=("B", "D"), default="B")
    for name in ("a", "b"):
        parser.add_argument(f"--{name}-label", type=token, default="w12")
    x = parser.parse_args()
    if x.edition and x.edition not in ("A",x.candidate):
        parser.error("edition and candidate disagree")
    labels = {"A": x.a_label, x.candidate: x.b_label}
    if x.candidate == "D" and x.b_label == "w12":
        parser.error("provide a distinct --b-label for D")
    editions = [x.edition] if x.edition else ["A", x.candidate]
    if x.action == "check":
        for edition in editions:
            src, _, _, info = files(edition)
            print("anchors", edition, info["after"], identity(src))
        if "A" in editions:
            load(*PIN, labels["A"])
            print("A heavy 83 verified, will not rerun")
    elif x.action == "install":
        with (H / "tmp/measurement.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            for edition in editions:
                install(edition)
    elif x.action == "replay":
        if x.edition == "A" or x.case == "mixed" or x.key == 71:
            parser.error("replay applies only to the candidate heavy 83")
        replay(x.b_label, x.candidate)
    else:
        if x.action == "compare" and x.edition:
            parser.error("comparison requires both editions")
        ok = True
        for key in ([x.key] if x.key else [83, 71]):
            for case in ([x.case] if x.case else ["heavy", "mixed"]):
                if x.action == "compare":
                    ok &= compare(case, key, labels, x.candidate)
                else:
                    for edition in editions:
                        _, stats = (run if x.action == "run" else load)(edition, case, key, labels[edition])
                        print(edition, case, key, stats["losses"], stats["final"], stats["warnings"], flush=True)
        if not ok:
            raise SystemExit(2)


if __name__ == "__main__":
    main()
