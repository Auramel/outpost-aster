"""Verify capture metadata, compare every original pixel, publish a small offline viewer."""
import argparse
import csv
import json
from pathlib import Path
import subprocess
from stage8_review import measure
from stage81_gallery import CASES, DISPLAY, VIEWS, D, OUT, FILES

NAMES = ("Потрошитель", "Шершень", "Бастион", "Катапульта", "Смертник", "Хватун",
         "Таран", "Игломёт", "Крушитель", "Жнец", "Звездобой", "Громокрыл", "Буревестник")


def album(folder, case):
    path = folder / case
    for row in json.loads((path/"cameras.json").read_text()):
        yield row, path/(row[0]+".png")


def idle(folder, case):
    key = "B19/high_"+case+"_0_71"
    manifest = json.loads((folder/"v81idle.json").read_text())
    path = folder / manifest[key]
    result = json.loads(path.read_text())
    if result["peak"] or result["key"]!=71 or result["steps"]!=960:
        raise ValueError(path)
    yield [case,960,result["eye"],None,result["display"]],path.parent/"idle.png"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("albums", nargs=2, type=Path)
    parser.add_argument("--idle", nargs=2, type=Path)
    args = parser.parse_args()
    exe = D/"rgb"
    subprocess.run(["cc","-O2",FILES/"stage8_rgb.c","-o",exe,"-framework","CoreGraphics",
                    "-framework","ImageIO","-framework","CoreFoundation"],check=True)
    rows, scenes = [], []
    dest = OUT/"review"
    dest.mkdir(exist_ok=True)
    cases = CASES.copy()
    if args.idle:
        cases.update(empty="Пустой каньон", open="На стене", inside="Внутри базы")
    for case, title in cases.items():
        before, after = ([album(f,case) for f in args.albums] if case in CASES else
                         [idle(f,case) for f in args.idle])
        frames = []
        for (x,a),(y,b) in zip(before,after,strict=True):
            if x[:5]!=y[:5] or x[4]!=DISPLAY:
                raise ValueError(f"Different camera, tick, FOV or preset {case} {x} {y}")
            key = x[0]
            paths = [case+"-"+key+"-"+mode+".jpg" for mode in ("a","b")]
            for png, jpg in zip((a,b),paths):
                subprocess.run(["sips","-s","format","jpeg","-s","formatOptions","90",png,
                                "--out",dest/jpg],stdout=subprocess.DEVNULL,check=True)
            metrics = measure(exe,a,b)
            rows.append(dict(case=case, frame=key, tick=x[1], same_counts=int(x[5:]==y[5:]),
                             before=json.dumps(x[5:]), after=json.dumps(y[5:]), eye=x[2], fov=x[3], **metrics))
            label = VIEWS.get(key, "Проход" if case in CASES else title)
            if case=="kinds":
                label = NAMES[int(key[-2:])]
            frames.append(dict(key=key, a=paths[0], b=paths[1], title=label, tick=x[1],
                               same=x[5:]==y[5:], **metrics))
        if not frames:
            raise ValueError(case)
        scenes.append(dict(title=title+" · High 100%", frames=frames))
    with (dest/"comparison.csv").open("w",newline="") as stream:
        writer=csv.DictWriter(stream,fieldnames=rows[0].keys(),lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    html = (FILES/"stage8_review.html").read_text()
    html = (html.replace("　08","　08.1").replace("PNG","JPEG")
            .replace("В движении показан замедленный проход камеры.", "Ключ 71. Метрики RGB сняты с PNG до сжатия.")
            .replace("разное число живых или убийств", "отличается состояние боя или гарнизона")
            .replace("frames[i].key==='179'?3:i+1","(i+1)%frames.length")
            .replace("/*DATA*/[]",json.dumps(scenes,ensure_ascii=False)))
    (dest/"index.html").write_text(html)
    print("Pairs",len(rows),"different state",sum(1-r["same_counts"] for r in rows),
          "max MAE",max(r["mae"] for r in rows))


if __name__=="__main__":
    main()
