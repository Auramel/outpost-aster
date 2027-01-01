# Source this file before changing directory in a project Bash entry point.
# Re-exec once to keep signals and the original command's exit code intact.
oa_supervise_task() {
    local task="$1" peak="$2" manager
    shift 2
    manager="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/oa_workspace.py"
    if [[ -z "${OA_RUN_ID:-}" || -z "${OA_TASK_DIR:-}" ]]; then
        exec "${PYTHON:-python3}" -B "$manager" run --task "$task" --exclusive --expect-gb "$peak" -- bash "$0" "$@"
    fi
    "${PYTHON:-python3}" -B "$manager" check --task "$task" --expect-gb "$peak" >/dev/null
}
