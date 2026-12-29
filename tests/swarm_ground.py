"""Release comparison. Traced runs always have their own output folders."""
import argparse
from pathlib import Path
import time
from swarm_battle import APP, BINARY, GROUND, ROOT, run


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--scenarios", choices=["control", *GROUND], nargs="+", default=list(GROUND))
    parser.add_argument("--baseline", type=Path, help="Сохранённая сборка 2.3 для варианта control")
    parser.add_argument("--low", action="store_true")
    parser.add_argument("--trace", action="store_true")
    parser.add_argument("--repeat", type=int, default=1)
    args = parser.parse_args()
    root = ROOT / ".tools/tmp/swarm3" / time.strftime("%Y%m%d-%H%M%S")
    print(root, flush=True)
    for index in range(args.repeat):
        for name in args.scenarios[::(-1 if index % 2 else 1)]:
            control = name == "control"
            app = args.baseline.resolve() / BINARY if control and args.baseline else APP
            for attempt in range(3):
                folder = root / f"{index}-{name}-{attempt}"
                row = run(folder, "load", args.trace, app, index, args.low, None if control else name)
                if row:
                    break
            if row is None:
                raise RuntimeError("Три потери фокуса")
            if abs(row["seconds"] - 16) > .2:
                raise RuntimeError(f"Нарушена скорость симуляции {folder}")


if __name__ == "__main__":
    main()
