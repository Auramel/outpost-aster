"""Pair full resolution Release captures and prepare a local, offline review."""
import argparse
import csv
import json
from pathlib import Path
import subprocess
from stage8 import D

VIEWS = {"020":"С позиции игрока", "045":"Общий вид", "075":"Вид сверху",
         "092":"Средняя дистанция", "145":"Сближение", "179":"Ближний план",
         "210":"Орудия", "312":"Массовый бой", "419":"Линия обороны"}
SITUATIONS = {"mixed":"Ясно, смешанная орда", "storm":"Буря, наземная орда",
              "empty":"Пустой каньон", "inside":"Интерьер", "open":"Открытая позиция"}


def pairs(before, after, case):
    left, right = D / before / case, D / after / case
    cameras = [json.loads((f / "cameras.json").read_text()) for f in (left,right)]
    for x,y in zip(*cameras, strict=True):
        if x[:3] != y[:3] or x[5] != y[5]:
            raise ValueError(f"Different camera, tick or preset at {case} {x} {y}")
        key = x[0]
        yield key, left/(key+".png"), right/(key+".png"), x[1], x[3:5] == y[3:5]


def idle_pair(manifest, builds, case):
    paths = [D/manifest[b+"/"+case+"_0_71"] for b in builds]
    a,b = (json.loads(f.read_text()) for f in paths)
    if a["eye"] != b["eye"] or a["display"] != b["display"]:
        raise ValueError(case)
    yield "idle", paths[0].parent/"idle.png", paths[1].parent/"idle.png", 960, True


def measure(exe, a, b):
    line = subprocess.check_output([exe, "rgb", a, b], text=True)
    _, mae, delta, large = line.strip().split(",")
    return dict(mae=float(mae), changed_pct=float(delta), gt16_pct=float(large))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before")
    parser.add_argument("after")
    parser.add_argument("--idle", type=Path)
    parser.add_argument("--builds", nargs=2)
    parser.add_argument("--name", default="review")
    args = parser.parse_args()
    manifest = json.loads(args.idle.read_text()) if args.idle else None
    exe = D/"rgb"
    subprocess.run(["cc", "-O2", Path(__file__).with_name("stage8_rgb.c"), "-o", exe,
                    "-framework", "CoreGraphics", "-framework", "ImageIO", "-framework", "CoreFoundation"], check=True)
    scenes, rows = [], []
    for mode,title in SITUATIONS.items():
        for q in ("high","low"):
            case = q+"_"+mode
            if mode in ("mixed", "storm"):
                source = pairs(args.before,args.after,case)
            elif manifest:
                source = idle_pair(manifest, args.builds, case)
            else:
                continue
            frames = []
            for key, a,b,tick,same in source:
                metrics = measure(exe, a,b)
                rows.append(dict(case=case, frame=key, tick=tick, same_counts=int(same), **metrics))
                frames.append(dict(key=key, a=str(a.relative_to(D)), b=str(b.relative_to(D)),
                                   title=VIEWS.get(key, "Обзор" if key == "idle" else "Проход"),
                                   tick=tick, same=same, **metrics))
            scenes.append(dict(title=title+" · "+("High 100%" if q=="high" else "Low 55%"), frames=frames))
    with (D/(args.name+".csv")).open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0].keys(), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    html = Path(__file__).with_name("stage8_review.html").read_text()
    (D/(args.name+".html")).write_text(html.replace("/*DATA*/[]", json.dumps(scenes,ensure_ascii=False)))
    print("Pairs", len(rows), "different population or kills", sum(1-r["same_counts"] for r in rows))


if __name__ == "__main__":
    main()
