#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/Outpost Aster.app/Contents/MacOS/Форпост Астер"
if [[ ! -x "$app" ]]; then
    echo "Нужна сборка игры для macOS с пробой роя."
    exit 1
fi
echo "1 000 Потрошителей в сравнении, 1 500 в нагрузочном бою. Во время замера оставь окно игры активным."
echo "1  Новый марш"
echo "2  Марш HQ-14 для сравнения"
echo "3  Новый марш вблизи"
echo "4  Марш HQ-14 вблизи"
echo "5  Замер процессора и FPS за три пары запусков"
echo "6  Замер видеокарты через Xcode"
echo "7  Бой 2.3 с новым роем, играешь сам"
echo "8  Бой HQ-14, играешь сам"
echo "9  Сравнение боя за три пары запусков"
echo "10  Бой 2.3 с 1 500 Потрошителями, играешь сам"
echo "11  Нагрузка 2.3, постоянно 1 500 живых, три запуска"
echo "12  Metal System Trace, бой на 1 000 и на 1 500"
echo "13  Гибридный этап 2, играешь сам"
echo "14  Один замер каждого режима, HQ-14, этап 2, этап 2.3 и нагрузка"
echo "15  Сравнение сборок 2.2 и 2.3, по три пары на 1 000 и 1 500"
echo "16  Бой 2.3 вблизи с 1 500 Потрошителями, играешь сам"
echo "17  Отдельный замер Low 55%, постоянно 1 500 живых, три запуска"
echo "18  Наземные виды, отдельный бой или крупный план"
echo "19  Девять видов вместе, играешь сам"
echo "20  Орда в бурю, 1 500, естественные потери"
echo "21  Та же орда с Крушителем и стражами, 1 503"
echo "22  Плотный бой с пробоем внешних ворот"
echo "23  Выход стражей у улья"
echo "24  Ночной выход Крушителя по тяжёлому маршруту"
echo "25  Автозамер орды, восполнение, естественные потери, прорыв и девять видов"
echo "26  Воздушный вид отдельно или вблизи"
echo "27  Воздушная группа с пассажиром"
echo "28  Вылет четырёх видов из гнёзд"
echo "29  Воздушные 500 с обороной"
echo "30  Смешанная орда 1 000 + 500"
echo "31  Все 13 видов, 1 503 участника"
echo "32  Прорыв с высадкой за стеной"
echo "33  Начало бури через 8 секунд"
echo "34  Автозамер шести воздушных сценариев"
echo "35  Обычная игра с нативным роем"
echo "36  Обычная игра HQ-14 для сравнения"
read -r -p "Выбери номер и нажми Enter. По умолчанию 1. " choice
case "${choice:-1}" in
    35) exec "$app" ;;
    36) exec "$app" -- --hq14 ;;
    1) set -- --swarm-march ;;
    2) set -- --hq14-march ;;
    3) set -- --swarm-march --march-close ;;
    4) set -- --hq14-march --march-close ;;
    5) exec python3 -B tests/swarm_march.py ;;
    6) exec python3 -B tests/swarm_march.py --mode gpu ;;
    7) exec "$app" -- --swarm-battle ;;
    8) exec "$app" -- --hq14-battle ;;
    9) exec python3 -B tests/swarm_battle.py ;;
    10) exec "$app" -- --swarm-battle --battle-1500 ;;
    11) exec python3 -B tests/swarm_battle.py --modes load load load ;;
    12) exec python3 -B tests/swarm_battle.py --trace --modes new load ;;
    13) exec "$app" -- --hybrid-battle ;;
    14) exec python3 -B tests/swarm_battle.py --modes old hybrid new load ;;
    15)
        baseline="$PWD/.tools/tmp/swarm23/base.app"
        echo "Нужна исходная сборка 2.2 от 6840f2f. Перетащи её .app в окно или введи путь."
        read -p "Enter для $baseline " path
        exec python3 -B tests/swarm_battle.py --baseline "${path:-$baseline}" --modes new load
        ;;
    16) exec "$app" -- --swarm-battle --battle-1500 --battle-close ;;
    17) exec python3 -B tests/swarm_battle.py --low --modes load load load ;;
    18|19|20|21|22|23|24|26|27|28|29|30|31|32|33)
        set --
        case "$choice" in
            18)
                echo "0 Потрошитель   7 Игломёт   6 Таран   2 Бастион   3 Катапульта"
                echo "12 Буревестник  8 Крушитель  9 Жнец   10 Звездобой"
                read -r -p "Номер вида [7] " kind
                case "${kind:-7}" in
                    0|2|3|6|7|8|9|10|12) set -- --ground-kind "${kind:-7}" ;;
                    *) echo "Нет такого наземного вида"; exit 1 ;;
                esac ;;
            19) set -- --ground-squad ;;
            20) set -- --ground-horde --ground-natural ;;
            21) set -- --ground-all ;;
            22) set -- --ground-breach ;;
            23) set -- --ground-posts ;;
            24) set -- --ground-arrival ;;
            26)
                echo "1 Шершень   4 Смертник   5 Хватун с пассажиром   11 Громокрыл"
                read -r -p "Номер вида [1] " kind
                case "${kind:-1}" in
                    1|4|5|11) set -- --air-kind "${kind:-1}" ;;
                    *) echo "Нет такого воздушного вида"; exit 1 ;;
                esac ;;
            27) set -- --air-squad ;;
            28) set -- --air-nests ;;
            29) set -- --air-500 ;;
            30) set -- --air-mixed ;;
            31) set -- --air-all ;;
            32) set -- --air-breach ;;
            33) set -- --air-storm ;;
        esac
        read -r -p "Режим [1] нативный, 2 HQ-14 " engine
        tag=--swarm-battle
        if [[ "$engine" == 2 ]]; then tag=--hq14-battle; fi
        if [[ "$choice" -lt 23 || "$choice" == 26 || "$choice" == 27 ]]; then
            read -r -p "Оператор [1] на позиции, 2 крупный план " camera
            if [[ "$camera" == 2 ]]; then set -- "$@" --battle-close; fi
        fi
        exec "$app" -- "$tag" "$@" ;;
    25|34)
        set --
        read -r -p "Профиль [1] High, 2 Low " profile
        if [[ "$profile" == 2 ]]; then set -- --low; fi
        read -r -p "Замер [1] обычный, 2 Metal System Trace " trace
        if [[ "$trace" == 2 ]]; then set -- "$@" --trace; fi
        if [[ "$choice" == 34 ]]; then exec python3 -B tests/swarm_air.py "$@"; fi
        exec python3 -B tests/swarm_ground.py "$@" ;;
    *) exit 0 ;;
esac
"$app" -- --automated "$@" | python3 -c '
import json, sys
for line in sys.stdin:
    if line.startswith("MARCH RESULT "):
        d = json.loads(line[len("MARCH RESULT "):])
        print("%s   %.2f FPS   %.2f мс на шаг роя" % (d["cpu"], d["fps"], d["cpu_ms"]))
'
