#!/usr/bin/env bash
# Checks GitHub for a newer TreeMiner than the one in tree_miner/, lists the
# new commits, and asks whether to update and build: [Y/n]. Yes moves
# tree_miner/ to GitHub's version and runs ./bin/end-user/build-treeminer.sh.
# It also offers the build alone when the miner is older than its source, as
# after an update whose build failed.
#
# Checking is safe while a miner runs. Updating isn't: the build replaces the
# miner, and its tests need GPU memory a running miner holds. So the script
# asks only when no miner is running.
#
# Usage: ./bin/end-user/check-for-treeminer-updates.sh

set -euo pipefail

readonly USAGE="Usage: ./bin/end-user/check-for-treeminer-updates.sh
Lists TreeMiner's new commits on GitHub, if any. When there are, and no miner
is running, asks whether to update and build: [Y/n]."
# Programs that mine on the GPU: TreeMiner's, named as in Woody Miner, which it
# forks, and the older xenblocks miner from xnm.pub.
readonly MINER_NAMES=(xenblocksMiner xenblocks)

# Prints a commit as its release and date, e.g. "v1.4.1 (065699b, 2026-09-04)",
# or "v1.4.1 + 4 commits (d445807, 2026-11-29)" for one past a release.
describe() {
    local tree=$1 commit=$2 label past
    if label=$(git -C "$tree" describe --tags --abbrev=0 "$commit" 2>/dev/null); then
        past=$(git -C "$tree" rev-list --count "$label..$commit")
        if ((past == 1)); then
            label+=" + 1 commit"
        elif ((past > 1)); then
            label+=" + $past commits"
        fi
        git -C "$tree" log -1 --date=short --format="$label (%h, %cd)" "$commit"
    else
        git -C "$tree" log -1 --date=short --format="%h (%cd)" "$commit"
    fi
}

# Prints "PID n: path" for each running miner. A miner that run-treeminer.sh
# has paused for its duty cycle still counts.
running_miners() {
    local name pid
    for name in "${MINER_NAMES[@]}"; do
        while read -r pid; do
            echo "  PID $pid: $(ps -o args= -p "$pid" | cut -d ' ' -f 1)"
        done < <(pgrep -x -- "$name" || true)
    done
}

# True, after saying why, when a miner is running.
miner_in_the_way() {
    local miners
    miners=$(running_miners)
    if [[ -z $miners ]]; then
        return 1
    fi
    echo "A miner is running:"
    echo "$miners"
    echo "Building replaces the miner, and the build's tests need GPU memory the"
    echo "miner holds. Stop it with Ctrl+C in its terminal, then run this again."
}

# Asks a yes-or-no question; Enter means yes. False for no, or when input ends.
confirm() {
    local answer
    while :; do
        if ! read -r -p "$1 [Y/n] " answer; then
            echo
            return 1
        fi
        case ${answer,,} in
            "" | y | yes) return 0 ;;
            n | no) return 1 ;;
            *) echo "Please answer y or n." ;;
        esac
    done
}

main() {
    local arg
    for arg in "$@"; do
        case $arg in
            -h | --help) echo "$USAGE"; return 0 ;;
            *) echo "unknown option: $arg" >&2; echo "$USAGE" >&2; return 2 ;;
        esac
    done

    local root tree miner
    root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
    tree=$root/tree_miner
    miner=$tree/build/bin/xenblocksMiner
    if ! git -C "$tree" rev-parse --git-dir >/dev/null 2>&1; then
        echo "No TreeMiner clone at $tree; see Install in README.md." >&2
        return 1
    fi

    echo "Checking GitHub for TreeMiner updates..."
    if ! GIT_TERMINAL_PROMPT=0 git -C "$tree" fetch --quiet; then
        echo "Couldn't reach TreeMiner's repository. Nothing changed." >&2
        return 1
    fi
    local upstream counts ahead behind
    if ! upstream=$(git -C "$tree" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null); then
        echo "tree_miner/ isn't on a branch that follows GitHub, so there's nothing to compare." >&2
        return 1
    fi
    counts=$(git -C "$tree" rev-list --left-right --count "HEAD...$upstream")
    read -r ahead behind <<<"$counts"

    echo "Installed: $(describe "$tree" HEAD)"
    # A miner older than the newest commit in its source was built before that
    # commit arrived, as when an update's build failed.
    local stale=0
    if [[ ! -x $miner ]] || (($(stat -c %Y "$miner") < $(git -C "$tree" log -1 --format=%ct HEAD))); then
        stale=1
    fi
    if ((behind == 0 && !stale)); then
        echo "TreeMiner is up to date."
        return 0
    fi

    local question
    if ((behind > 0)); then
        if ((behind == 1)); then
            echo "GitHub has 1 new commit:"
        else
            echo "GitHub has $behind new commits:"
        fi
        git -C "$tree" --no-pager log --date=short --format='  %h %cd %s' "HEAD..$upstream"
        if ((ahead > 0)) || [[ -n $(git -C "$tree" status --porcelain --untracked-files=no) ]]; then
            echo "tree_miner/ has changes of its own, so this script won't update it;" >&2
            echo "see Update in README.md." >&2
            return 1
        fi
        question="Update TreeMiner and build it now?"
    else
        echo "The source is up to date, but the miner wasn't built from it."
        question="Build TreeMiner now?"
    fi

    if miner_in_the_way; then
        return 0
    fi
    if [[ ! -t 0 ]]; then
        echo "Run this in a terminal to be asked about updating."
        return 0
    fi
    if ! confirm "$question"; then
        echo "Nothing changed."
        return 0
    fi
    # A miner may have started while the question waited.
    if miner_in_the_way; then
        return 1
    fi

    if ((behind > 0)); then
        if ! git -C "$tree" merge --ff-only --quiet "$upstream"; then
            echo "Couldn't update tree_miner/. Nothing was built." >&2
            return 1
        fi
        echo "Updated the source to $(describe "$tree" HEAD)."
    fi
    if ! "$root/bin/end-user/build-treeminer.sh"; then
        echo "The build failed. If it stopped with a vcpkg error about its baseline," >&2
        echo "update vcpkg as Update in README.md shows; this script then offers the" >&2
        echo "build again." >&2
        return 1
    fi
    echo "TreeMiner is up to date. Start mining again with ./bin/end-user/run-treeminer.sh."
}

main "$@"
