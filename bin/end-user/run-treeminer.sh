#!/usr/bin/env bash
# Starts TreeMiner from one fixed folder, the project's run/, so its state
# always lands in the same place: config.txt, difficulty.cache, and
# treeminer-journal.db (the queue of finds still waiting for the XenBlocks
# server).
# The console is only reachable from this machine: http://127.0.0.1:42069
#
# Usage: ./bin/end-user/run-treeminer.sh 0xYourChecksummedAddress [--gpu-duty PERCENT] [more xenblocksMiner flags]
#   e.g. ./bin/end-user/run-treeminer.sh 0xAbC...123 --totalDevFee 50 --gpu-duty 90
# --gpu-duty is this script's own option, because TreeMiner has no usage limit:
# the miner runs for PERCENT of every 10 seconds and is paused for the rest,
# which keeps the GPU about that busy. All other flags go to the miner as given.
# Stop with Ctrl+C; unsent finds stay in the journal and go out on the next run.

set -euo pipefail

readonly USAGE="Usage: ./bin/end-user/run-treeminer.sh 0xYourChecksummedAddress [--gpu-duty PERCENT] [more xenblocksMiner flags]"
# GPU work the miner queued before a pause keeps running for a fraction of a
# second, so pauses must be long next to that for the GPU to really rest.
readonly DUTY_PERIOD_MS=10000

# True when the extra flags already set this option, so ours doesn't clash.
has_flag() {
    local flag=$1 arg
    shift
    for arg in "$@"; do
        if [[ $arg == "$flag" || $arg == "$flag="* ]]; then
            return 0
        fi
    done
    return 1
}

# True while the process runs or is paused. A child that has exited stays a
# zombie until it is reaped, so its PID can't be handed to another process.
is_alive() {
    local stat
    read -r stat 2>/dev/null <"/proc/$1/stat" || return 1
    [[ ${stat##*) } != Z* ]]
}

# Runs the miner in the background and pauses it for the rest of each period,
# so the GPU is busy about duty% of the time. A stop is passed on as SIGTERM,
# which the miner handles like Ctrl+C, and the miner is never left paused.
run_with_duty() {
    local duty=$1
    shift
    local on off pid stopping=0 status=0
    local on_ms=$((DUTY_PERIOD_MS * duty / 100))
    local off_ms=$((DUTY_PERIOD_MS - on_ms))
    printf -v on '%d.%03d' $((on_ms / 1000)) $((on_ms % 1000))
    printf -v off '%d.%03d' $((off_ms / 1000)) $((off_ms % 1000))

    "$@" &
    pid=$!
    trap 'stopping=1; kill -CONT "${pid:-}" 2>/dev/null || true; kill -TERM "${pid:-}" 2>/dev/null || true' INT TERM HUP
    trap 'kill -CONT "${pid:-}" 2>/dev/null || true' EXIT

    while ((!stopping)) && is_alive "$pid"; do
        sleep "$on" || true
        if ((stopping)) || ! is_alive "$pid"; then
            break
        fi
        kill -STOP "$pid" 2>/dev/null || break
        sleep "$off" || true
        kill -CONT "$pid" 2>/dev/null || break
    done
    kill -CONT "$pid" 2>/dev/null || true

    # A wait cut short by a signal returns above 128 while the miner still
    # runs, so wait again until the miner itself has exited.
    while :; do
        wait "$pid" && status=0 || status=$?
        if ((status > 128)) && is_alive "$pid"; then
            continue
        fi
        return "$status"
    done
}

main() {
    if (($# == 0)); then
        echo "$USAGE" >&2
        return 2
    fi
    if [[ $1 == -h || $1 == --help ]]; then
        echo "$USAGE"
        return 0
    fi

    local address=$1
    shift
    local duty=100 miner_args=()
    while (($# > 0)); do
        case $1 in
            --gpu-duty)
                if (($# < 2)); then
                    echo "--gpu-duty needs a percentage" >&2
                    return 2
                fi
                duty=$2
                shift 2
                ;;
            --gpu-duty=*)
                duty=${1#*=}
                shift
                ;;
            *)
                miner_args+=("$1")
                shift
                ;;
        esac
    done
    duty=${duty%\%}
    if [[ ! $duty =~ ^[0-9]{1,3}$ ]] || ((10#$duty < 1 || 10#$duty > 100)); then
        echo "--gpu-duty must be a whole percentage from 1 to 100" >&2
        return 2
    fi
    duty=$((10#$duty))

    local root run
    root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
    run=$root/run

    local defaults=()
    has_flag --totalDevFee "${miner_args[@]}" || defaults+=(--totalDevFee 0)
    has_flag --journalPath "${miner_args[@]}" || defaults+=(--journalPath "$run/treeminer-journal.db")
    has_flag --dashboard-bind "${miner_args[@]}" || defaults+=(--dashboard-bind 127.0.0.1)
    local miner=("$root/tree_miner/build/bin/xenblocksMiner" --execute
        --minerAddr "$address" "${defaults[@]}" "${miner_args[@]}")

    mkdir -p "$run"
    cd "$run"
    if ((duty == 100)); then
        exec "${miner[@]}"
    fi
    run_with_duty "$duty" "${miner[@]}"
}

main "$@"
