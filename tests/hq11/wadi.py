"""Decode the observation-only FileAccess.store_var stream from field.gd.inc."""
from collections import Counter
import json
import math
from pathlib import Path
import struct
import sys


def decode(file):
    def take(fmt):
        fmt = "<" + fmt
        return struct.unpack(fmt, file.read(struct.calcsize(fmt)))

    def read():
        value, = take("I")
        if value in (1, 2):
            return take("i")[0]
        if value == 65538:
            return take("q")[0]
        if value == 65539:
            return take("d")[0]
        if value == 3:
            return take("f")[0]
        if value in (4, 21):
            n, = take("I")
            return file.read((n + 3) // 4 * 4)[:n].decode()
        if value == 9:
            return take("fff")
        if value == 28:
            return [read() for _ in range(take("I")[0])]
        raise ValueError(f"Unknown variant {value} at {file.tell()}")

    while file.peek(1):
        size, = take("I")
        end = file.tell() + size
        row = read()
        if end != file.tell() or len(row) != 13:
            raise ValueError("Malformed Wadi record")
        yield row


def gap(row):
    x, _, z = row[5]
    return math.hypot(x + 34.45, z - 129.01)


def source(hit):
    return ("sand" if hit[2] else "other") if hit else "missing"


def error(row, i):
    return math.dist(row[5], row[i][0]) * 1000


def describe(rows):
    counts = Counter(source(r[-2]) + "/" + source(r[-1]) for r in rows)
    group = {"count": len(rows), "contacts": counts, "actors": len({(r[1], r[2]) for r in rows})}
    for i, label in ((-2, "short"), (-1, "upper")):
        sand = [r for r in rows if source(r[i]) == "sand"]
        under = [(r[i][0][1] - r[5][1]) * 1000 for r in sand]
        bad = [r for r in sand if error(r, i) >= 4]
        group[label] = {
            "max_mm": max((error(r, i) for r in sand), default=None),
            "signed_mm": (min(under, default=None), max(under, default=None)),
            "under4_or_more": sum(d >= 4 for d in under),
            "above4_or_more": sum(d <= -4 for d in under),
            "offset4_or_more": len(bad),
            "by_phase": Counter(r[3] + ("_slide" if r[7] else "_no_slide") for r in bad),
            "first": min((r[0] for r in bad), default=None),
        }
    return group


def analyze(path):
    with path.open("rb") as file:
        columns, *rows = decode(file)
    field = json.loads(path.with_suffix("").read_text())
    if (columns[-2:] != ["short", "upper"] or field["meta"]["key"] != 83
            or len(rows) != field["siege"]["h11"]["floor"]
            or any(abs(r[0] - 9702) > 120 or gap(r) > 6.001 for r in rows)):
        raise ValueError("Incomplete or inconsistent Wadi data")
    result = {"all": describe(rows)}
    middle = [r for r in rows if r[0] == 9702]
    phases = [{(r[1], r[2]) for r in middle if r[3] == ph} for ph in ("pre", "post")]
    result["paired"] = len(phases[0] & phases[1])
    result["step"] = describe(middle)
    result["nearest"] = min(rows, key=gap)
    result["nearest_m"] = gap(result["nearest"])
    result["near"] = describe([r for r in rows if gap(r) <= .5])
    for step in (9701, 9702, 9703):
        for ph in ("pre", "post"):
            sample = [r for r in rows if r[0] == step and r[3] == ph]
            result[f"{step}_{ph}"] = {"nearest": min(sample, key=gap), **describe(sample)}
    return result


if __name__ == "__main__":
    print(json.dumps(analyze(Path(sys.argv[1])), indent=2))
