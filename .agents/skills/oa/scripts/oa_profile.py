"""Resolve a project profile for Codex spawn_agent and compare reported settings."""
import argparse
import json
from pathlib import Path
import re
import sys
import tomllib

ROOT = Path(__file__).resolve().parents[4]
PROFILES = ROOT / ".codex" / "agents"
# A task path labels the assignment. Its role must be resolved separately.
ALIASES = {"engineering": "developer", "weather": "developer",
           "effects": "graphics", "ui": "junior", "perf_docs": "docs"}


def resolve(task, role=None):
    if not re.fullmatch(r"[a-z][a-z0-9_]*", task):
        raise ValueError("Недопустимое имя задачи")
    role = role or ALIASES.get(task, task)
    if not re.fullmatch(r"[a-z][a-z0-9_]*", role) or role == "director":
        raise ValueError("Для исполнителя нужен отдельный профиль")
    path = PROFILES / (role + ".toml")
    if not path.is_file():
        raise ValueError("Укажи существующий профиль через --role")
    data = tomllib.loads(path.read_text(encoding="utf-8"))
    for field in ("name", "description", "model", "model_reasoning_effort", "developer_instructions"):
        if not isinstance(data.get(field), str) or not data[field].strip():
            raise ValueError(f"{path.name} — отсутствует {field}")
    if data["name"] != role:
        raise ValueError("Имя профиля расходится с именем файла")
    # Do not silently skip additional policy, tool or environment settings.
    extra = set(data) - {"name", "description", "model", "model_reasoning_effort", "developer_instructions"}
    if extra:
        raise ValueError(f"Проверь дополнительные поля профиля вручную {sorted(extra)}")
    return dict(task_name=task, fork_turns="none", model=data["model"],
                reasoning_effort=data["model_reasoning_effort"],
                message=f"Проект {ROOT}. Профиль {role}.\n" + data["developer_instructions"].strip())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("task")
    parser.add_argument("--role")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--assignment", help="Поручение и границы работы")
    group.add_argument("--observed", nargs=2, metavar=("MODEL", "EFFORT"),
                       help="Только значения model и reasoningEffort из метаданных дочернего потока")
    args = parser.parse_args()
    try:
        request = resolve(args.task, args.role)
    except (ValueError, OSError) as exc:
        parser.error(str(exc))
    if args.observed:
        expected = [request["model"], request["reasoning_effort"]]
        if args.observed != expected:
            print("Расхождение", args.observed, "ожидалось", expected, file=sys.stderr)
            return 1
        print("Переданные значения совпадают с профилем", *expected)
        return 0
    if not args.assignment or not args.assignment.strip():
        parser.error("Нужно поручение --assignment или пара фактических значений --observed")
    request["message"] += (
        f"\nДля временных данных используй python3 -B scripts/oa_workspace.py run --task {args.task} "
        "-- <команда>. Правила и критерии завершения в AGENTS.md и docs/WORKSPACE.md. "
        "Сохрани результаты, освободи только свои временные файлы и отчитайся о месте.\n"
        + args.assignment.strip())
    print(json.dumps(request, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
