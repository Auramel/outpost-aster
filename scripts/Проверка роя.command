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
read -r -p "Выбери номер и нажми Enter. По умолчанию 1. " choice
case "${choice:-1}" in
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
    *) exit 0 ;;
esac
"$app" -- --automated "$@" | python3 -c '
import json, sys
for line in sys.stdin:
    if line.startswith("MARCH RESULT "):
        d = json.loads(line[len("MARCH RESULT "):])
        print("%s   %.2f FPS   %.2f мс на шаг роя" % (d["cpu"], d["fps"], d["cpu_ms"]))
'
