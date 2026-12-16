#!/usr/bin/env python3
"""Compare the four hit_contacts.gd captures and retain full-size PNG pairs."""
import argparse, csv, json, math, re, shutil, struct
from collections import Counter
from datetime import date
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("work",type=Path)
parser.add_argument("out",type=Path)
args = parser.parse_args()
sizes = {1920:1080,3440:1440}
cases = ["shell","claw","wing","tail","wall","armor","wall-edge"]
photos = {"claw":"Правая клешня обычного жука с земли","armor":"Панцирь сверхтанка со стены"}
issues = {"miss":"Пропуск","phantom":"Ложное попадание","wrong part":"Другая часть","surface":"Смещение","normal":"Нормаль"}
titles = {"claw":"Правая клешня","wrong":"Корпус рядом с клешнёй","gap":"Просвет между ногами",
          "wing-gap":"За кромкой крыла","tail":"Хвост летуна","wall-moving":"Движущийся жук со стены",
          "T1":"Т‑1, зажигательный","T2":"Т‑2, бронебойный","T3":"Т‑3, осколочный"}

def read(build,width):
    stem = args.work/f"{build}-{width}"
    log = stem.with_suffix(".log").read_text()
    expected = "true" if build=="A" else "false"
    if not re.search(rf"^ASTER CONTACTS shots=25 baseline={expected} .* failures=0$",log,re.M) or "ERROR:" in log:
        raise ValueError(f"{stem}: incomplete or failed run")
    rows = [json.loads(line[14:]) for line in log.splitlines() if line.startswith("ASTER CONTACT ")]
    splash = re.findall(r"^ASTER SPLASH (T[45]) rounds=(\d+) primary=(\S+) secondary=(\S+)$",log,re.M)
    if len(rows)!=25 or [s[0] for s in splash]!=["T4","T5"]:
        raise ValueError(f"{stem}: incomplete records")
    for case in cases:
        for phase in ["aim","result"]:
            image = stem/f"{case}-{phase}.png"
            with image.open("rb") as f:
                header = f.read(24)
            if header[:8]!=b"\x89PNG\r\n\x1a\n" or struct.unpack(">II",header[16:])!=(width,sizes[width]):
                raise ValueError(f"Bad capture: {image}")
    return rows,splash

def vec(value):
    return [float(x) for x in value.strip("()").split(",")]

def distance(a,b):
    if a and b:
        return round(math.dist(vec(a),vec(b)),6)

runs = {build:read(build,1920) for build in "AB"}
for build in "AB":
    if runs[build]!=read(build,3440):
        raise ValueError(f"{build}: differing contacts between resolutions")
if runs["A"][1]!=runs["B"][1]:
    raise ValueError("T4 or T5 splash changed")
rows = []
for number,pair in enumerate(zip(runs["A"][0],runs["B"][0]),1):
    for key in ["case","eye","aim","sight","launch","start","pose","phase","orientation","payload"]:
        if pair[0].get(key)!=pair[1].get(key):
            raise ValueError(f"Shot {number}: A/B mismatch in {key}")
    for build,shot in zip("AB",pair):
        if build=="B" and shot["difference"]:
            raise ValueError(f"Shot {number}: {shot['difference']}")
        rows.append(dict(shot=number,build=build,**shot,
                         point_error_m=distance(shot["contact"],shot["surface"]),
                         aim_distance_m=distance(shot.get("eye"),shot.get("aim"))))
dest = args.out/"contacts"
dest.mkdir(parents=True,exist_ok=True)
fields = ["shot","build","case","difference","hp_loss","mesh","organ","registered","point_error_m","ticks",
          "aim_distance_m","eye","aim","sight","preview","launch","dir","start","pose","phase","orientation",
          "surface","contact","reference_normal","normal","payload"]
with (args.out/"contacts.csv").open("w",newline="") as out:
    table = csv.DictWriter(out,fields,lineterminator="\n")
    table.writeheader()
    for row in rows:
        row["hp_loss"] = round(row["hp_loss"],6)
        table.writerow(row)

log = args.work/"A-1920.log"
header = log.read_text().splitlines()
base = args.work.parent/"base.txt"
sha = base.read_text().splitlines()[-1] if base.exists() else ""
lines = ["# Контроль выстрелов в игровой сцене","",
         f"{date.fromtimestamp(log.stat().st_mtime):%d.%m.%Y} · {header[0].split(' - ')[0]} · {header[1].split(' - ')[-1]}",""]
if sha:
    lines.extend([f"Исходная сборка A взята из `{sha}`. Сборка B содержит изменения регистрации попаданий.",""])
lines.extend([
         "Результаты 1920×1080 и 3440×1440 совпали для каждой сборки. В [таблице выстрелов](contacts.csv) повторы по разрешениям объединены. Сравнение охватывает 22 выстрела игрока и по одному прямому выстрелу Т‑1, Т‑2 и Т‑3 в каждом прогоне.","",
         "| Сборка | Выстрелов | " + " | ".join(issues.values()) + " |",
         "|---|---:|" + "---:|" * len(issues)])
for build,(shots,splash) in runs.items():
    counts = Counter(s["difference"] for s in shots)
    lines.append(f"| {build} | {len(shots)} | " + " | ".join(str(counts[k]) for k in issues) + " |")
lines.extend(["","При подсчёте каждый выстрел попадает максимум в одну категорию. Сначала проверяется факт попадания, затем орган, точка с допуском 1 см и скалярное произведение нормалей с порогом 0,99. Эталон строится по треугольникам видимых мешей в мировых координатах на каждом шаге полёта. Если старая форма останавливает снаряд до поверхности жука, проверка продолжает эталонный луч в текущей позе на остаток дальности.","",
              "| Сценарий | Меш | Урон A | Урон B |",
              "|---|---|---:|---:|"])
for a,b in zip(rows[::2],rows[1::2]):
    if a["difference"] in ["miss","phantom","wrong part"] or a["case"].startswith("T"):
        lines.append(f"| {titles.get(a['case'],a['case'])} | {a['mesh'] or 'Просвет'} | {a['hp_loss']:g} | {b['hp_loss']:g} |")
results = {r["case"]:r for r in rows if r["build"]=="B"}
lines.extend(["","## Движение и дальность","",
              "| Условие | От камеры до точки прицеливания, м | От камеры до контакта, м | Смещение цели за полёт, м | Шагов |",
              "|---|---:|---:|---:|---:|"])
for name,title in [("moving","Движущийся жук с земли"),("wall-moving","Движущийся жук со стены"),
                   ("edge","С земли у предела"),("wall-edge","Со стены у предела"),("outside","Вне дальности")]:
    row = results[name]
    contact = distance(row["eye"],row["surface"])
    travel = distance(row["start"],row["pose"])
    lines.append(f"| {title} | {row['aim_distance_m']:.2f} | {round(contact,2) if contact else '—'} | {travel:.2f} | {row['ticks']} |")
lines.extend(["","Измерения B. У границы дальности ближняя поверхность транспортировщика находится в пределах 65 м от камеры. В случае `wall-edge` центр прицеливания уже чуть дальше. Полёт начинается у модели в руках игрока. При стрельбе в цель за пределом дальности выстрел завершается без урона.","",
              "## Урон по площади","","Т‑4 и Т‑5 проверены отдельно по расходу снарядов, взрыву, урону по двум целям и сохранности здоровья органов. Результаты A и B совпали.","",
              "| Турель | Снаряды | Урон первой цели | Урон второй цели |","|---|---:|---:|---:|"])
for name,count,first,second in runs["A"][1]:
    lines.append(f"| {name} | {count} | {float(first):.3f} | {float(second):.3f} |")
lines.extend(["","## Контрольные кадры","","После выстрела камера уже смещена отдачей. Кадр снят при завершении полёта. Положение игрока и модель в руках после выстрела зафиксированы. Для промаха и попадания это разные шаги. Ссылки открывают исходные PNG без изменения размера.",""])
for case,title in photos.items():
    lines.extend(["### "+title,"","| Размер | A | B |","|---|---|---|"])
    for width,height in sizes.items():
        links = []
        for build in "AB":
            stem = f"{build}-{width}"
            out = dest/f"{case}-{stem}.png"
            shutil.copyfile(args.work/stem/f"{case}-result.png",out)
            damage = next(r["hp_loss"] for r in rows if r["build"]==build and r["case"]==case)
            links.append(f"[![{build} {width}](contacts/{out.name})](contacts/{out.name}) Урон {damage:g}")
        lines.append(f"| {width}×{height} | " + " | ".join(links) + " |")
    lines.append("")
lines.extend(["## Чтение таблицы","",
    "Для A и B проверено совпадение исходного положения камеры, точки прицеливания, места старта снаряда, позы и начального положения цели. Направление после штатной коррекции от камеры к точке вылета может отличаться. В `sight` указан первый меш на центральном луче без учёта укрытия, в `preview` записан результат игрового запроса по центру прицела. В `dir` уже учтены реальный разброс и точка вылета.",
    "",
    "Поля `surface` и `contact` содержат эталонную и зарегистрированную точки на фактической траектории. Для выстрела в укрытие `contact` указывает на преграду. В `organ` и `registered` значение `-1` означает урон по телу. Пустое поле означает отсутствие контакта с жуком. Поле `ticks` показывает число шагов по 1/60 с до остановки снаряда или исчерпания дальности.",
    "",
    "Это контролируемые одиночные выстрелы при начальном значении генератора 723. В `moving` и `wall-moving` жук движется по штатным правилам. Для остальных выстрелов положение цели фиксируется. Основная логика волн выключена, попадания применяет штатный шаг баллистики. Эти сценарии не измеряют скорость игры или долю промахов в обычном матче.","",
    "## Повтор проверки","",
    "Стенд [hit_contacts.gd](../../tests/hit_contacts.gd) запускается с `--fixed-fps 60` и пользовательскими аргументами `--automated --capture-dir КАТАЛОГ`. Для A нужен `--baseline`, для 1920×1080 нужен `--hd`. Для проверки регрессии на A запуск без `--baseline` должен завершиться ошибкой.",
    "",
    "Каталоги A-1920, A-3440, B-1920 и B-3440 располагаются рядом с одноимёнными журналами с расширением `.log`. [Скрипт сводки](../../tests/hit_contacts.py) проверяет все 56 изображений и сопоставляет записи всех четырёх прогонов.",
    "",
    "`python3 tests/hit_contacts.py .tools/tmp/contact-siege/contacts docs/hitboxes_01`",""])
(args.out/"contacts.md").write_text("\n".join(lines))
print("Verified 4 runs, 100 direct shots, 56 captures and T4/T5. Wrote",args.out/"contacts.md")
