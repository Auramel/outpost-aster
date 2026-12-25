"""Render combat_matrix.gd JSON as Markdown using only the standard library."""
import argparse
import json
from math import ceil, isclose
from pathlib import Path


def num(value):
    if value is None:
        return "—"
    if isinstance(value, bool):
        return "да" if value else "нет"
    if isinstance(value, (float, int)):
        return f"{value:.3f}".rstrip("0").rstrip(".")
    return str(value)


def table(headers, rows):
    def row(values):
        return "| " + " | ".join(num(x).replace("|", "∣") for x in values) + " |"
    return "\n".join([row(headers), row(["---"] * len(headers)), *(row(v) for v in rows)])


def cycle(p, rounds):
    """From the first shot to the next lot's first shot. Reload overlaps cooldown."""
    if rounds <= 0 or p["gap"] <= 0:
        return 0
    return within(p, rounds - 1) + max(p["reload"], p["gap"], p["pause"])


def within(p, index):
    full, rest = divmod(index, p["salvo"])
    return full * ((p["salvo"] - 1) * p["gap"] + p["pause"]) + rest * p["gap"]


def shot(p, index):
    if index < p["capacity"] or not p["capacity"]:
        return within(p, index)
    full, rest = divmod(index - p["capacity"], p["lot"])
    return cycle(p, p["capacity"]) + cycle(p, p["lot"]) * full + within(p, rest)


def rate(p):
    if p["id"] == "mine":
        return None
    if not p["lot"]:
        return 1 / p["gap"]
    return p["lot"] / cycle(p, p["lot"])


def matches(p, target):
    return p["domain"] == "any" or p["domain"] == ("air" if target["air"] else "ground")


def duel(data, p, target):
    hp = target["hp"]
    net = target["hits"][p["id"]]
    if p["id"] == "orbital":
        return 1, data["orbital_delay"]
    count = ceil(hp / net - 1e-10)
    if p["id"] == "mine":
        return count, 0 if count == 1 else None
    if p["effect"] == "INCENDIARY" and net > p["damage"] * data["min_fraction"]:
        damage, period, duration = data["burn"]
        tick, end = period, 0
        for i in range(count):
            at = shot(p, i)
            while tick <= min(end, at) + 1e-9:
                hp -= damage
                if hp <= 1e-9:
                    return i, tick
                tick += period
            if at >= end:
                tick = at + period
            end = at + duration
            hp -= net
            if hp <= 1e-9:
                return i + 1, at
    return count, shot(p, count - 1)


def validate(data):
    if data["version"] != 1 or data["errors"]:
        raise ValueError(f"Недействительный замер {data['errors']}")
    ids = {p["id"] for p in data["profiles"]}
    if len(ids) != 36 or len(data["profiles"]) != 36 or len(data["targets"]) != 16:
        raise ValueError("Неполная матрица")
    expected = {(p["id"], k) for p in data["profiles"] for k in (
        [1] if p["domain"] == "air" else [0] if not p["radius"] else
        [0, 2] if p["id"] == "mine" else [0, 2, 1])}
    if expected != {(g["id"], g["kind"]) for g in data["groups"]}:
        raise ValueError("Нет замеров группы")
    for g in data["groups"]:
        if len(g["losses"]) != 9 or not isclose(sum(g["losses"]), g["total"], abs_tol=1e-5):
            raise ValueError(g)
    for t in data["targets"]:
        if ids != set(t["hits"]) or not isclose(t["rifle_loss"], min(t["hp"], t["hits"]["rifle"]), abs_tol=1e-4):
            raise ValueError(t["name"])


def render(data):
    validate(data)
    profiles, targets = data["profiles"], data["targets"]
    by_id = {p["id"]: p for p in profiles}
    parts = ["# Стенд боевых характеристик",
             "В сцене проверены удары по корпусу, повреждения органов и группа. "
             "Время уничтожения рассчитано по параметрам из этого же запуска. "
             "У личного оружия нет рангов. Знак + означает специальный боеприпас. "
             "Для максимума турели повышены также загрузка и грузоподъёмность дрона.",
             "## Характеристики",
             "Урон указан за одну дробину или снаряд. Прочерк означает отсутствие параметра. "
             "Для Т-4 указан шаг между ракетами и пауза после залпа. "
             "Загрузка начинается при опустошении, одновременно с паузой оружия. "
             "В расчёте дрон уже на месте, следующая поставка равна одному грузу. "
             "Темп предполагает пополнение запасов, без перелётов и задержек склада. "
             "Для гранат указан предел по анимации, для орбиты — по откату.",
             table(["Оружие", "Урон", "Проб.", "Дальн., м", "Радиус, м", "Шаг, с", "Залп", "Пауза, с",
                    "БК", "Резерв", "Пополнение", "Загрузка, с", "Выстр./с", "Эффект"],
                   ([p["name"], ("все ОЗ" if p["id"] == "orbital" else num(p["damage"]) +
                                 (f" × {p['pellets']}" if p["pellets"] > 1 else "")),
                     "∞" if p["id"] == "orbital" else p["pen"], p["reach"] or None, p["radius"] or None,
                     p["gap"] or None, p["salvo"], p["pause"] if p["salvo"] > 1 else None,
                     p["capacity"] or None, p["reserve"] or None, p["lot"] if p["reload"] else None,
                     p["reload"] or None, rate(p), p["effect"] or None] for p in profiles)),
             "## Корпус и зоны брони",
             table(["Вид", "ОЗ", "Потеря ОЗ от винтовки", *targets[0]["zones"]],
                   ([t["name"], t["hp"], t["rifle_loss"], *[t["zones"][z] for z in targets[0]["zones"]]]
                    for t in targets)),
             "## Выстрелы и время уничтожения",
             "В ячейке указаны чистый урон по корпусу до ограничения остатком ОЗ, число выстрелов и секунды. "
             "Время отсчитывается от первого попадания, для орбиты от команды. "
             "Все дробины попадают, взрыв в центре цели, поджог обновляется без суммирования. "
             "Не учтены промахи, наведение, полёт, поворот, заклинивания и дискретизация кадров. "
             "Знак † означает нехватку переносимого БК. Для мин приведено число подрывов. "
             "Знак × означает цель вне штатной специализации. Т-4 и Т-5 рассчитаны для допустимой наземной группы."]
    for start in range(0, len(targets), 4):
        subset = targets[start:start + 4]
        rows = []
        for p in profiles:
            row = [p["name"]]
            for t in subset:
                if not matches(p, t):
                    row.append("×")
                    continue
                count, time = duel(data, p, t)
                limited = "model" not in p and p["capacity"] and count > p["capacity"] + p["reserve"]
                row.append(f"{num(t['hits'][p['id']])} / {count} / {num(time)}" +
                           ("†" if limited and p["id"] != "mine" else ""))
            rows.append(row)
        parts.append(table(["Оружие", *(t["name"] for t in subset)], rows))
    parts.extend(["## Вклад игрока",
                  "Сравнение расчётной огневой мощи по корпусу в ОЗ/с при одновременном доступе всех "
                  "подходящих установок к одной цели. Участие игрока показано как прибавка к батарее "
                  "от одной винтовки или КП-12. Исключены горение, соседи и избыточный урон по убитым. "
                  "Это верхняя оценка доступности огня, без учёта секторов и маршрутов снабжения."])
    for maximum in (False, True):
        guns = [p for p in profiles if p.get("maximum") is maximum and p["special"] == maximum]
        field = "sites" if maximum else "installed"
        parts.append(("Полная оборона" if maximum else "Старт") + " · " +
                     ", ".join(f"{p['name']} × {p[field]}" for p in guns))
        rows = []
        for t in targets:
            def dps(p):
                return rate(p) * t["hits"][p["id"]]
            battery = sum(p[field] * dps(p) for p in guns if matches(p, t))
            row = [t["name"], battery]
            for key in ["rifle+" if maximum else "rifle", "hmg"]:
                value = dps(by_id[key])
                row.extend([value, value * 100 / battery if battery else None])
            rows.append(row)
        parts.append(table(["Цель", "Батарея", "Винтовка", "+ %", "КП-12", "+ %"], rows))
    parts.extend(["## Фактические попадания в плотной группе",
                  f"Девять остановленных целей одного вида на сетке 3 × 3 с шагом {data['spacing']} м. "
                  "Центр взрыва совпадает с точкой поражения средней цели на открытом стенде. "
                  "Воздушный замер взрыва показывает побочный эффект даже вне штатного выбора цели. "
                  "Потери ОЗ ограничены здоровьем каждой цели. Итог включает догорание.",
                  table(["Оружие", "Вид", "Центр сразу", "Центр итог", "Соседи", "Всего", "Поражено", "Убито"],
                        ([by_id[g["id"]]["name"], targets[g["kind"]]["name"], g["immediate"],
                          g["losses"][4], g["total"] - g["losses"][4], g["total"],
                          sum(x > 0 for x in g["losses"]), g["dead"]] for g in data["groups"])),
                  "## Орган и корпус",
                  "Два контрольных удара с полным пробитием снимают по половине ОЗ органа. "
                  "Показаны состояния до, после первого и после второго удара. power — базовая сила "
                  "ближнего удара с поправкой на хвост. legs и wing_speed_factor — множители скорости. "
                  "В трёх последних столбцах приведено расчётное число прямых попаданий "
                  "до разрушения органа и до гибели от попаданий в корпус. "
                  "Звёздочка означает, что при такой атаке ОЗ цели уже исчерпаны. "
                  "Для остальных стволов урон по каждой зоне доступен в JSON."])
    rows = []
    for t in targets:
        for o in t["organs"]:
            changes = []
            for key in o["before"]:
                values = [o[s][key] for s in ("before", "half", "after")]
                if key != "hp" and len(set(values)) > 1:
                    changes.append(key.lstrip("_") + " " + " → ".join(map(num, values)))
            counts = []
            for key in ("rifle", "rifle+", "sniper"):
                hit = o["hits"][key]
                n = ceil(o["hp"] / hit - 1e-10)
                body = ceil(t["hp"] / t["hits"][key] - 1e-10)
                counts.append(f"{n}{'*' if n * hit >= t['hp'] else ''} / {body}")
            rows.append([t["name"], f"{o['name']} #{o['index']}", t["zones"][o["zone"]], o["hp"],
                         o["left"], o["after"]["hp"], ", ".join(changes) or None, *counts])
    parts.append(table(["Вид", "Орган", "Броня", "ОЗ органа", "Остаток", "ОЗ цели", "Изменения",
                        "А-02", "А-02+", "СВ-12"], rows))
    return "\n\n".join(parts) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("report", type=Path)
    args = parser.parse_args()
    if args.report.suffix != ".md":
        parser.error("Expected .md output")
    args.report.write_text(render(json.loads(args.source.read_text(encoding="utf-8"))), encoding="utf-8")
