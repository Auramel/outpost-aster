#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/Outpost Aster.app/Contents/MacOS/Форпост Астер"
if [[ ! -x "$app" ]]; then
    echo "Нужна сборка игры для macOS с пробой роя."
    exit 1
fi
echo "1 000 Потрошителей. Во время замера оставь окно игры активным."
echo "1  Новый марш"
echo "2  Марш HQ-14 для сравнения"
echo "3  Новый марш вблизи"
echo "4  Марш HQ-14 вблизи"
echo "5  Замер процессора и FPS за три пары запусков"
echo "6  Замер видеокарты через Xcode"
echo "7  Бой с новым роем, играешь сам"
echo "8  Бой HQ-14, играешь сам"
echo "9  Сравнение боя за три пары запусков"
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
    *) exit 0 ;;
esac
"$app" -- --automated "$@" | python3 -c '
import json, sys
for line in sys.stdin:
    if line.startswith("MARCH RESULT "):
        d = json.loads(line[len("MARCH RESULT "):])
        print("%s   %.2f FPS   %.2f мс на шаг роя" % (d["cpu"], d["fps"], d["cpu_ms"]))
'
