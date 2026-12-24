#!/usr/bin/env bash
# Runs the checks a change must pass before it merges. GitHub runs this same
# script on every pull request and every push to main
# (.github/workflows/pre-merge-checks.yml):
#   ShellCheck  every shell script, with all of its checks at every severity
#   actionlint  every GitHub workflow, with ShellCheck on their run: steps
#   zizmor      every GitHub workflow, for security problems of high severity
#   secretlint  every text file Git tracks or would add, for secrets such as
#               tokens, API keys and private keys, with its recommended rules
# The workflow checks and the secret scan are lp-ranger's
# (github.com/nottoseethesun/lp-ranger), at its settings. lp-ranger checks
# shell code only in its workflows' run: steps, through actionlint; here
# ShellCheck also runs on the scripts themselves. Every check runs even when
# one before it fails; a summary ends the output, and the exit status is 1 if
# any check failed.
#
# Each tool is a program from its project's own GitHub release, pinned below
# by version and SHA-256. The first run downloads them into .check-tools/,
# which Git ignores, and keeps a download only if it and the program in it
# have their pinned SHA-256. Every run checks each program again before
# running it, and downloads it afresh if it has changed.
#
# Usage: ./bin/dev/pre-merge-checks.sh

set -euo pipefail

readonly USAGE="Usage: ./bin/dev/pre-merge-checks.sh
Runs ShellCheck, actionlint, zizmor and secretlint, the checks GitHub runs on
every pull request, and exits with status 1 if any of them fails."

# Each tool's pin, in this order: its version; the release download; the
# download's SHA-256, as the release lists it; the program's path in the
# download, or "" when the download is the program; and the program's SHA-256.
readonly SHELLCHECK_PIN=(
    0.12.0
    https://github.com/koalaman/shellcheck/releases/download/v0.12.0/shellcheck-v0.12.0.linux.x86_64.tar.gz
    11b3672390576d2dc9d7172d52d51a90f917100b07e0f840a1a96bcc6bc9294e
    shellcheck-v0.12.0/shellcheck
    2e1c33d3178d2638978618a20bdb9d0dc099899d2570d91a6f5cc37224aece46
)
readonly ACTIONLINT_PIN=(
    1.7.12
    https://github.com/rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_linux_amd64.tar.gz
    8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8
    actionlint
    c872d6db8c6bf83a8eaa704fc93999f027d55dffbc63b8a6abdccb47df5f4cd4
)
readonly ZIZMOR_PIN=(
    1.33.1
    https://github.com/zizmorcore/zizmor/releases/download/v1.33.1/zizmor-x86_64-unknown-linux-gnu.tar.gz
    3e6a301c7a820a2501915f5a9de8c0486da82bdec7965f068477538a98743d43
    zizmor
    14970ef52920b926a53cd858ca98dced1c85c5b06415cc8a9298a641a41cb772
)
readonly SECRETLINT_PIN=(
    11.7.1
    https://github.com/secretlint/secretlint/releases/download/v11.7.1/secretlint-11.7.1-linux-x64
    ad9de5b975893be4084ef3a7ea958f9c0e6419e1323e841994ee54c62b49b929
    ""
    ad9de5b975893be4084ef3a7ea958f9c0e6419e1323e841994ee54c62b49b929
)

# True when a file's SHA-256 is $2.
has_sha256() {
    local sum
    sum=$(sha256sum "$1") || return 1
    [[ ${sum%% *} == "$2" ]]
}

# Downloads a release into a scratch folder beside the program's place,
# checks the download and the program in it against their SHA-256, and only
# then puts the program in its place, $5.
fetch_program() (
    local url=$1 url_sha256=$2 member=$3 sha256=$4 program=$5 scratch
    mkdir -p "$(dirname "$program")"
    scratch=$(mktemp -d "$(dirname "$program")/download.XXXXXX")
    trap 'rm -rf "$scratch"' EXIT
    curl -fsSL --retry 3 --proto '=https' --proto-redir '=https' -o "$scratch/download" "$url"
    if ! has_sha256 "$scratch/download" "$url_sha256"; then
        echo "$url doesn't have its pinned SHA-256, so it isn't used." >&2
        exit 1
    fi
    if [[ -n $member ]]; then
        tar -xzf "$scratch/download" -C "$scratch" "$member"
        mv "$scratch/$member" "$scratch/program"
    else
        mv "$scratch/download" "$scratch/program"
    fi
    if ! has_sha256 "$scratch/program" "$sha256"; then
        echo "The program in $url doesn't have its pinned SHA-256, so it isn't used." >&2
        exit 1
    fi
    chmod 755 "$scratch/program"
    mv "$scratch/program" "$program"
)

# Prints the path of a pinned program in $1, downloading it first unless the
# copy kept there has its pinned SHA-256. $2 names it; the rest is its pin.
pinned_program() {
    local tools=$1 name=$2 version=$3 url=$4 url_sha256=$5 member=$6 sha256=$7
    local program=$tools/$name-$version/$name
    if [[ ! -f $program ]] || ! has_sha256 "$program" "$sha256"; then
        echo "Downloading $name $version..." >&2
        fetch_program "$url" "$url_sha256" "$member" "$sha256" "$program" || return 1
    fi
    echo "$program"
}

# Prints, one per line, the files that Git tracks or would add and that match
# the pathspecs given.
project_files() {
    local path
    while IFS= read -r path; do
        if [[ -f $path ]]; then
            echo "$path"
        fi
    done < <(git ls-files --cached --others --exclude-standard -- "$@")
}

# Prints $1, a count, and $2, a noun, plural unless the count is 1.
count_of() {
    if (($1 == 1)); then
        echo "1 $2"
    else
        echo "$1 $2s"
    fi
}

# Prints, one per line, the text files that Git tracks or would add.
text_files() {
    git grep -I -l --untracked -e '' || true
}

# Runs one check, the rest of the arguments after $1 and $2, and records the
# result in the results array of main, which calls every check: PASS or FAIL,
# $1, the check's name, and $2, what it checked.
run_check() {
    local name=$1 what=$2
    shift 2
    echo "== $name: $what"
    if "$@"; then
        results+=("PASS  $name  $what")
    else
        results+=("FAIL  $name  $what")
    fi
}

# Adds the results to the run's page on GitHub.
github_summary() {
    local result
    {
        echo "### Pre-merge checks"
        echo
        echo "| Result | Check | Files |"
        echo "| --- | --- | --- |"
        for result in "${results[@]}"; do
            read -r status name what <<<"$result"
            echo "| $status | $name | $what |"
        done
    } >>"$GITHUB_STEP_SUMMARY"
}

main() {
    local arg
    for arg in "$@"; do
        case $arg in
            -h | --help) echo "$USAGE"; return 0 ;;
            *) echo "unknown option: $arg" >&2; echo "$USAGE" >&2; return 2 ;;
        esac
    done
    if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
        echo "The checks' pinned programs are for Linux on x86_64 only." >&2
        return 2
    fi

    local root tools
    root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
    tools=$root/.check-tools
    cd "$root"

    local shellcheck actionlint zizmor secretlint
    shellcheck=$(pinned_program "$tools" shellcheck "${SHELLCHECK_PIN[@]}") || return 1
    actionlint=$(pinned_program "$tools" actionlint "${ACTIONLINT_PIN[@]}") || return 1
    zizmor=$(pinned_program "$tools" zizmor "${ZIZMOR_PIN[@]}") || return 1
    secretlint=$(pinned_program "$tools" secretlint "${SECRETLINT_PIN[@]}") || return 1

    local scripts workflows texts
    mapfile -t scripts < <(project_files '*.sh')
    mapfile -t workflows < <(project_files '.github/workflows/*.yml' '.github/workflows/*.yaml')
    mapfile -t texts < <(text_files)
    # Git always finds some of each, so none means it failed.
    if ((${#scripts[@]} == 0 || ${#workflows[@]} == 0 || ${#texts[@]} == 0)); then
        echo "Couldn't list the files to check: is this a Git working tree?" >&2
        return 1
    fi

    local results=() result failed=0
    run_check ShellCheck "$(count_of "${#scripts[@]}" "shell script")" \
        "$shellcheck" --norc --severity=style "${scripts[@]}"
    run_check actionlint "$(count_of "${#workflows[@]}" workflow)" \
        "$actionlint" -shellcheck "$shellcheck" -pyflakes= "${workflows[@]}"
    run_check zizmor "$(count_of "${#workflows[@]}" workflow)" \
        "$zizmor" --offline --no-progress --min-severity high "${workflows[@]}"
    run_check secretlint "$(count_of "${#texts[@]}" "text file")" \
        "$secretlint" --secretlintrc .secretlintrc.json "${texts[@]}"

    echo
    echo "Pre-merge checks:"
    printf '  %s\n' "${results[@]}"
    if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
        github_summary
    fi
    for result in "${results[@]}"; do
        if [[ $result == FAIL* ]]; then
            failed=1
        fi
    done
    if ((failed)); then
        echo "Some checks failed."
        return 1
    fi
    echo "All checks passed."
}

main "$@"
