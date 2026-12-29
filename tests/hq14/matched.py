"""Check equal-load portions of clean, 8-step frames, without touching live combat."""
from statistics import median
import sys
from compare import OUT, data


def frames(label, case):
    doc = data(OUT/f"{label}-{case}-field.json")
    w = doc["native"]["window"]
    key = doc["meta"]["key"], doc["native"]["planned"], w["display"]
    return key, [row for row in doc["native"]["frames"] if row[2] == 8]


def matched(case, left, right):
    key, a = frames(left, case)
    other, b = frames(right, case)
    assert key == other
    # Greedy one-to-one pairing by distance in population, then clock.
    # Never use the duration to choose a pair.
    candidates = []
    for i, x in enumerate(a):
        for j, y in enumerate(b):
            dt = abs(x[0]-y[0])
            dg, df = abs(x[3]-y[3]), abs(x[4]-y[4])
            if dt <= 500 and dg <= 10 and df <= 10:
                candidates.append((dg+df, dt, i, j))
    used_a, used_b, pairs = set(), set(), []
    for _, _, i, j in sorted(candidates):
        if i not in used_a and j not in used_b:
            used_a.add(i)
            used_b.add(j)
            pairs.append((a[i][1]/1000, b[j][1]/1000))
    print(case, left, right, "matched",len(pairs), "of", len(a),len(b),end=" ")
    if pairs:
        print("median A/E/delta (ms)",*(round(median(series), 3) for series in
              ([x for x,y in pairs], [y for x,y in pairs], [y-x for x,y in pairs])))
    else:
        print("no estimate")


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        matched(*arg.split(":"))
