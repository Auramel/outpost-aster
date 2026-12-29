"""Condensed, version-independent tables for docs/HQ14.md."""
from statistics import median
import sys
from compare import compare, individual, data, OUT
from contextlib import redirect_stdout

COLS = ("fps", "low", "p95", "p99", "step_frame", "rss", "normalized", "render_cpu")
CASES = {"heavy":"Буря", "mixed":"Смешанная", "h500":"500", "ordinary":"Обычный"}


def fmt(v, places=2):
    if v is None:
        return "—"
    return f"{v:.{places}f}".replace(".",",")


def table(*cells):
    print("|", " | ".join(map(str,cells)), "|")


def med(rows, k):
    return median(r[k] for r in rows)


def sample(rows):
    cells = []
    for k in COLS:
        v = fmt(med(rows,k), 3 if k=="normalized" else 2 if k!="rss" else 1)
        if k in ["fps","normalized"] and len(rows)>1:
            lo,hi = min(r[k] for r in rows),max(r[k] for r in rows)
            v += f" ({fmt(lo,3 if k=='normalized' else 2)}–{fmt(hi,3 if k=='normalized' else 2)})"
        cells.append(v)
    return cells


def row(labels, case):
    return [individual(n,case) for n in labels]


def rollup(spec):
    runs = []
    print("### Покадровые результаты\n")
    table("Сцена, ключ", "Версия", "FPS (размах)", "1% low", "p95", "p99", "Шагов/кадр",
          "RSS", "с/960 (размах)", "CPU рендера, мс/кадр", "Худший кадр, мс")
    table("---","---",*(9*["---:"]))
    for label,case,a,b in spec:
        rows = [row(names,case) for names in [a,b]]
        if case in ("heavy","mixed"):
            with redirect_stdout(sys.stderr):
                compare(case, a+b)
        for x,g in zip("AE",rows):
            if not g:
                continue
            table(label,x,*sample(g),fmt(max(r["worst"] for r in g)))
            runs.extend(g)
    print("\n### Состав нагрузки по прогонам\n")
    table("Журнал","Кадры / шаги","Окно, с","Пик","Живых в среднем","Фронт","Ширина","Выстрелы",
          "Потери З / В","Задержки","Хватуны","Остаток HP","Вторжение, с")
    table("---",*(12*["---:"]))
    for r in runs:
        n = r["run"]
        link = f"[{n}](../.tools/tmp/hq14/{n}.summary)"
        if "mean_live" not in r:
            table(link,f'{r["frames"]} / {r["ticks"]}',fmt(r["wall"],3),r["peak"],"—","—","—",r["shots"],*(5*["—"]))
            continue
        crossings=" / ".join(str(r[k]) for k in ("gate","loaded","drops","landed","emergency")) if r["passengers"] else "—"
        table(link,f'{r["frames"]} / {r["ticks"]}',fmt(r["wall"],3),r["peak"],fmt(r["mean_live"],1),r["front"],
              fmt(r["width"],1),r["shots"]," / ".join(map(str,r["losses"])),sum(r["stuck"].values()),crossings,
              " / ".join(fmt(v,1) for v in r["gates"][1]),fmt(r["intrusion"]))
    print("\n### Прохождение линий и плотность фронта\n")
    table("Журнал","100 м","60 м","27 м","Внешние ворота","Наземные","Воздух","На борту","Подкоп")
    table("---",*(8*["---:"]))
    for r in runs:
        if "crossings" in r:
            table(r["run"],*r["crossings"][-4:],*r["front_classes"])
    print("\nСравнение независимых таймеров для орд, максимальное абсолютное расхождение —",
          fmt(max(abs(r["clock_error_ms"]) for r in runs if "external" in r)), "мс.")
    for label,case,a,b in spec:
        aa,bb = row(a,case),row(b,case)
        if not aa or not bb:
            continue
        print(label,"FPS",fmt(100*(med(bb,'fps')/med(aa,'fps')-1)), "с/960",fmt(med(bb,"normalized")-med(aa,"normalized"),3),
              "худший кадр",fmt(max(x["worst"] for x in aa)),fmt(max(x["worst"] for x in bb)),file=sys.stderr)


def by_mode(case, label, suffixes):
    """Keep distinct macOS fullscreen modes visible, even an unmatched run."""
    displays = {}
    for i,version in enumerate(("a","e")):
        for ending in suffixes:
            name = version+ending
            field = data(OUT/f"{name}-{case}-field.json")
            mode = field["native"]["window"]["display"]["mode"]
            displays.setdefault(mode, ([], []))[i].append(name)
    for mode in sorted(displays, reverse=True):
        yield (label+f" · {mode}", case, *displays[mode])


if __name__ == "__main__":
    groups = []
    selected = dict(arg.split("=", 1) for arg in sys.argv[1:])
    if selected.keys() - (CASES.keys() | {"heavy83","mixed83"}):
        raise ValueError("use e.g. mixed=1,2,3,4")
    for case,label in CASES.items():
        labels = selected.get(case, "1,2").split(",")
        if case in ("heavy","mixed"):
            groups.extend(by_mode(case, label+" 71", labels))
        else:
            groups.append((label+" 723",case,["a"+i for i in labels],["e"+i for i in labels]))
    for case in ["heavy","mixed"]:
        groups.extend(by_mode(case, CASES[case]+" 83", selected.get(case+"83","k83").split(",")))
    rollup(groups)
