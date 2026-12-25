"""Read one or two HQ7 budgets. Print Markdown; never write into the game."""
import argparse
import json
from pathlib import Path
from statistics import mean

def show(x):
    return f"{x:.2f}".rstrip("0").rstrip(".") if isinstance(x, float) else str(x)

def table(title, header, rows):
    print(f"\n## {title}\n")
    print("| " + " | ".join(header) + " |")
    print("| " + " | ".join(["---"] * len(header)) + " |")
    for row in rows:
        assert len(row) == len(header)
        print("| " + " | ".join(map(show,row)) + " |")

def spread(xs):
    return f"{show(mean(xs))} ({min(xs)}…{max(xs)})"

def ledger_rows(data, label):
    runs = data["runs"]
    for row in runs[0]["ledgers"]:
        p, share = row["profile"], row["player_pct"]
        batch = [next(x for x in run["ledgers"] if (x["profile"],x["player_pct"]) == (p,share)) for run in runs]
        marks = [next(y for y in x["snapshots"] if y["minute"] == 60) for x in batch]
        values = [spread([m[k] for m in marks]) for k in ("gross_bo","supply_bo","replacement_bo","remaining_bo")]
        yield [label,p,share,*values,show(mean(sum(m["missing"]) for m in marks)),show(mean(m["drone_sorties_floor"] for m in marks))]

def compare(reports):
    tags = list(reports)
    first = next(iter(reports.values()))
    print("# Экономика осады\n")
    print("Сценарные расчёты на одних и тех же seed. Они не измеряют выживаемость и длительность партии.\n")
    for item in reports.values():
        assert item["failures"] == 0
        assert item["assumptions"] == first["assumptions"]
        assert [x["seed"] for x in item["runs"]] == [x["seed"] for x in first["runs"]]
    print("Seed " + ", ".join(str(x["seed"]) for x in first["runs"]) + ".")
    labels = {"gross_tuning_bo":"Тюнинг до возврата","armory_rebate_bo":"Возврат за тюнинг","empty_mounts_bo":"Пустые площадки","personal_special_ammo_bo":"Спецбоеприпасы бойца","weapon_basket_bo":"Покупка всех стволов по разу","upgrade_and_build_bo":"Тюнинг, стройка и оружие за вычетом возврата","initial_field_bo":"Полное минное поле","salvo_bo":"Залп","orbital_bo":"Орбитальная поддержка","recovery_bo":"Восстановление"}
    rows = [[desc,*[d["catalog"][key] for d in reports.values()]] for key,desc in labels.items()]
    for key in ["walls_once_bo","empty_sites_once_bo"]:
        rows.append(["Доход за весь ремонт стен" if key=="walls_once_bo" else "Доход за полную ручную стройку",*[d["manual"][key] for d in reports.values()]])
    for tier in ["opening","maximum"]:
        for key in ["fleet_expansion_bo","lost_pair_bo"]:
            rows.append([("Расширение парка" if key=="fleet_expansion_bo" else "Замена дрона и КСМ")+" · "+tier,*[d["tiers"][tier]["service"][key] for d in reports.values()]])
    table("Цены и доход за обслуживание в БО",["Статья",*tags],rows)
    rows=[]
    for i,base in enumerate(first["tiers"]["opening"]["payouts"]):
        values=[]
        for d in reports.values():
            for tier in ["opening","maximum"]:
                item=d["tiers"][tier]["payouts"][i]
                assert item["kind"]==base["kind"]
                values.append(show(item["auto_bo"])+" / "+show(item["player_bo"]))
        rows.append([base["kind"],*values])
    table("БО за убийство до бонуса за серию · оборона / игрок",["Вид",*[tag+" "+tier for tag in tags for tier in ["старт","макс."]]],rows)
    rows=[]
    for tag,d in reports.items():
        for tier,part in d["tiers"].items():
            for wave in part["hordes"]:
                for v in wave["variants"]:
                    all_paid=v["all_killed"]
                    rows.append([tag,tier,"1000+500" if wave["mixed"] else "1500+0",v["personal_pct"],all_paid["personal"],all_paid["bonus"],all_paid["bo"],v["all_air_lost_stress"]["bo"]])
    table("Полное уничтожение орды и предельная потеря всей авиации без вознаграждения",["Версия","Тариф","План","Игрок, %","Личных","Бонус","Всего БО","Без авиации"],rows)
    rows=[]
    for tag,d in reports.items():
        for tier,part in d["tiers"].items():
            for x in part["service"]["ammo"]:
                rows.append([tag,tier,x["id"],x["capacity"],x["fill_bo"],x["orbital_flights"],x["fill_seconds_unqueued"],x.get("payload","—"),x.get("sorties_per_mag","—")])
    table("Склад и доставка без очереди",["Версия","Тариф","Калибр","Ёмкость","Полный склад, БО","Рейсы флота","Время, с","Дрон, шт.","Вылеты на БК"],rows)
    rows=[]
    for tag,d in reports.items():
        for p in d["runs"][0]["pressure"]:
            rows.append([tag,p["seconds"]/60,p["pressure"],p["ground"],p["air"],p["packet_pause"],p["air_interval"]])
    table("Целевые параметры обычной волны вне пауз",["Версия","Минута","Давление","Земля","Воздух","Пауза группы, с","Интервал авиации, с"],rows)
    rows=[]
    for tag,d in reports.items():
        for run in d["runs"]:
            events=run["hordes"]
            x=next(x for x in run["ledgers"] if x["profile"]=="opening" and x["player_pct"]==10)
            rows.append([tag,run["seed"],run["storm_seconds"],sum(e["mixed"] for e in events),sum(not e["mixed"] for e in events),x["weather_deaths"],x["foregone_bo"]])
    table("Прогноз погоды и недополученные БО на 65-й минуте · личная доля 10%",["Версия","Seed","Буря, с","Смешанных","Наземных","Потери","Упущено БО"],rows)
    rows=[row for tag,d in reports.items() for row in ledger_rows(d,tag)]
    table("Модель к 60-й минуте · среднее и границы по seed",["Версия","Сценарий","Игрок, %","Доход","Снабжение","Замена","Остаток БО","Недостача, шт.","Вылеты дронов"],rows)
    print("\n## Ограничения модели\n")
    print("Все сценарии получают одинаковый поток врагов для одного seed. Убийства заданы моделью и не сокращаются при нехватке патронов. Расход считается по номинальному темпу, без симуляции очередей перезарядки турелей. Остатки БО рассчитаны до вложений в развитие. Максимальный профиль и стресс начинают с готовой обороной.\n")
    for line in first["assumptions"]:
        print("- "+line)

if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("before",type=Path)
    parser.add_argument("after",type=Path,nargs="?")
    args=parser.parse_args()
    compare({tag:json.loads(path.read_text(encoding="utf-8")) for tag,path in [("До",args.before),("После",args.after)] if path})
