#!/usr/bin/env bash
# Tests, on a fresh Linux machine, that the helper installs and that the miner
# starts up normally. The machine is an LXD container with this computer's
# NVIDIA GPU passed through.
#
# Setup follows the README's Prerequisites and User install in the container,
# as its ubuntu user: the packages they name, Homebrew and Ninja, TreeMiner's
# source, the CUDA 12.8 toolkit, vcpkg, and ./bin/end-user/build-treeminer.sh.
# In place of Step One's clone, this folder's files are copied in, so the test
# covers changes not yet pushed. The first run takes a while: the CUDA
# installer alone is about 5 GB. It is kept in .lxd-test-cache/, so it is
# downloaded only once. A setup that stops part way resumes where it stopped.
#
# The startup check then copies this folder's files in again, starts the miner
# with ./bin/end-user/run-treeminer.sh, lets it mine for 20 seconds after its
# console comes up, and stops it with Ctrl+C (SIGINT). It passes when:
#   - the log shows the test's address and developer fee, the GPU passing
#     its self-test, the console starting and a hashrate above zero, and no
#     ERROR, FATAL or WARN line apart from the miner's difficulty readings;
#   - the console's /stats shows a hashrate above zero, the server up, no
#     durability failure, and the difficulty the XenBlocks server gave;
#   - the miner exits cleanly;
#   - everything the container sent matches "What Leaves the Machine" in
#     docs/architecture.md: DNS lookups of xenblocks.io and woodyminer.com,
#     plain-HTTP requests to xenblocks.io for /difficulty, /verify and
#     /get_block, the stats report over HTTPS to woodyminer.com, and nothing
#     else: no other connection, UDP packet or ping. A /difficulty request
#     must be answered, and the stats report's host must be looked up. The
#     network's own housekeeping isn't counted (see check_traffic).
# After setup, a run takes under a minute. The container is stopped at the end,
# and the miner's log and the captured traffic are copied to
# .lxd-test-cache/last-check/.
#
# By default the miner mines for the project owner's address, at a developer
# fee of 1000/1000: every GPU batch is hashed for the developer address built
# into the miner, which TreeMiner kept from Woody Miner (see Developer Fee in
# docs/engineering.md), so nothing is credited to the owner, whoever runs the
# test. An address and --totalDevFee N, given as for run-treeminer.sh, change
# them: at a fee of N, N of every 1000 batches are hashed for the developer
# address, and the rest for the test's address. The stats report names the
# test's address, with the container's machine id.
#
# The build's tests and the startup check need the GPU's memory, which a miner
# running on this computer holds. Before each of them the test stops if a miner
# is running, and says so; the setup steps before them go ahead.
#
# Usage: ./bin/dev/test-startup-in-lxd.sh [0xAddress] [--totalDevFee N]
#                                         [--fresh | --delete]

# -E passes main's ERR trap on to every function, so any failure exits with 1.
set -Eeuo pipefail

# What the miner mines for when the command line doesn't say: the project
# owner's address, at a developer fee of 1000/1000.
readonly DEFAULT_ADDRESS=0x08a022Ed161d00653e52d730Aa85b1861cD763D6
readonly DEFAULT_DEV_FEE=1000
readonly USAGE="Usage: ./bin/dev/test-startup-in-lxd.sh [0xAddress] [--totalDevFee N]
                                        [--fresh | --delete]
Sets the helper up in an LXD container with this computer's NVIDIA GPU, as the
README's User install does, then checks that the miner starts up normally.
  0xAddress        the address to mine for, checksummed, as for the run
                   script (default: $DEFAULT_ADDRESS)
  --totalDevFee N  the developer fee in thousandths, as for the run script
                   (default: $DEFAULT_DEV_FEE, so every batch is hashed for the
                   developer address built into the miner)
  --fresh          delete the test's container first, and set it up again
  --delete         delete the test's container, and stop; the download cache
                   stays
Exit status: 0 passed, 1 failed, 2 bad usage, 3 a miner on this computer
holds the GPU."

readonly CONTAINER=xenblocks-helper-startup-test
readonly IMAGE=ubuntu:24.04
# The image's own user, who follows the User install and runs the miner.
readonly USER_ID=1000
readonly USER_HOME=/home/ubuntu
readonly PROJECT=/home/ubuntu/xenblocks-tree-miner-helper
# One file per finished setup step, so a setup that stopped resumes.
readonly STEPS_DONE=/var/lib/xenblocks-helper-test
# The startup check's files in the container: the miner's log and exit
# status, and the captured traffic.
readonly CHECK_DIR=/tmp/startup-check
readonly RUN_SECONDS=20
# Seconds to wait for the console to come up, and for the miner to stop.
readonly STARTUP_LIMIT=120
readonly STOP_LIMIT=30
readonly CONSOLE=http://127.0.0.1:42069
# The README's Step Four.
readonly CUDA_INSTALLER=cuda_12.8.1_570.124.06_linux.run
readonly CUDA_URL=https://developer.download.nvidia.com/compute/cuda/12.8.1/local_installers/cuda_12.8.1_570.124.06_linux.run
readonly CUDA_MD5=e281945bf4ea42788db29457ebc1e6ae
readonly CACHE_MOUNT=/mnt/lxd-test-cache
# The hosts in "What Leaves the Machine": the XenBlocks server, and the stats
# service.
readonly SERVER=xenblocks.io
readonly STATS=woodyminer.com

# Runs a command in the container as root.
as_root() {
    lxc exec -T "$CONTAINER" -- "$@"
}

# Runs a bash command line in the container as its user, from the user's home.
as_user() {
    lxc exec -T "$CONTAINER" --user "$USER_ID" --group "$USER_ID" --cwd "$USER_HOME" \
        --env HOME="$USER_HOME" --env USER=ubuntu --env LOGNAME=ubuntu --env LANG=C.UTF-8 \
        -- bash -c "$1"
}

container_exists() {
    lxc info "$CONTAINER" >/dev/null 2>&1
}

container_running() {
    [[ $(lxc info "$CONTAINER" 2>/dev/null | awk '$1 == "Status:" { print $2 }') == RUNNING ]]
}

# Waits up to $1 seconds for the rest of the arguments, a command, to succeed.
# False if it never does.
wait_for() {
    local limit=$1 waited=0
    shift
    until "$@" >/dev/null 2>&1; do
        if ((waited >= limit)); then
            return 1
        fi
        sleep 1
        waited=$((waited + 1))
    done
}

# Prints "PID n: command" for each miner running on this computer outside the
# test's container.
miners_outside() {
    local pid
    while read -r pid; do
        if ! grep -qs "lxc.payload.$CONTAINER" "/proc/$pid/cgroup"; then
            echo "  PID $pid: $(ps -o args= -p "$pid" | cut -c 1-100)"
        fi
    done < <(pgrep -x xenblocksMiner || true; pgrep -x xenblocks || true)
}

# True, after saying why, when a miner outside the container holds the GPU.
# $1 names the step that needs the GPU.
gpu_busy() {
    local miners
    miners=$(miners_outside)
    if [[ -z $miners ]]; then
        return 1
    fi
    echo "A miner is running on this computer:"
    echo "$miners"
    echo "The next step, $1, needs the GPU's memory, which the miner holds. Stop"
    echo "the miner with Ctrl+C in its terminal, then run this again; it picks up"
    echo "from here."
}

# Downloads the CUDA installer into the cache once, and keeps it only if its
# MD5 is NVIDIA's.
fetch_cuda_installer() {
    local cache=$1
    local file=$cache/$CUDA_INSTALLER
    if [[ -f $file ]]; then
        return 0
    fi
    mkdir -p "$cache"
    echo "Downloading the CUDA installer, about 5 GB, into $cache/"
    curl -fL --retry 3 --proto '=https' --proto-redir '=https' -o "$file.part" "$CUDA_URL"
    if [[ $(md5sum "$file.part" | cut -d ' ' -f 1) != "$CUDA_MD5" ]]; then
        echo "The CUDA installer's MD5 isn't NVIDIA's, so it isn't used." >&2
        rm -f "$file.part"
        return 1
    fi
    mv "$file.part" "$file"
}

# Starts the container, and waits until cloud-init is done and it can reach
# the internet and see the GPU.
start_container() {
    lxc start "$CONTAINER"
    as_root cloud-init status --wait >/dev/null 2>&1 || true
    if ! wait_for 120 as_root getent hosts github.com; then
        echo "The container has no working network after two minutes." >&2
        return 1
    fi
    if ! as_root nvidia-smi -L; then
        echo "The container can't see the GPU." >&2
        return 1
    fi
}

# Creates the container, and starts it. Every NVIDIA GPU is passed through as
# a CDI device, which brings the driver's libraries and nvidia-smi with it.
create_container() {
    echo "== Creating the container $CONTAINER from $IMAGE"
    lxc init "$IMAGE" "$CONTAINER"
    lxc config device add "$CONTAINER" gpu gpu gputype=physical id=nvidia.com/gpu=all
    start_container
    as_root mkdir -p "$STEPS_DONE"
}

# Runs a setup step, the rest of the arguments, unless the container has it
# done already. $1 names the step, and $2 says what it does.
setup_step() {
    local name=$1 what=$2
    shift 2
    if as_root test -e "$STEPS_DONE/$name"; then
        return 0
    fi
    echo "== Setup: $what"
    "$@"
    as_root touch "$STEPS_DONE/$name"
}

# The packages the README's Prerequisites name, those Homebrew's installer
# needs, and the check's packet capture and JSON tools. Snapd, unattended
# upgrades, and the timers of apt, the message of the day and Ubuntu Pro go,
# so that the miner's traffic is all the container sends during the check.
install_packages() {
    as_root bash -c 'set -e
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -q
        apt-get install -y -q --no-install-recommends \
            build-essential cmake git curl ca-certificates zip unzip tar pkg-config perl make \
            file procps sudo tcpdump tshark jq
        apt-get purge -y -q --auto-remove snapd unattended-upgrades
        for timer in apt-daily.timer apt-daily-upgrade.timer motd-news.timer ua-timer.timer; do
            systemctl disable --now "$timer" 2>/dev/null || true
        done'
}

# Homebrew at its default place, and Ninja from it (Step Three). Anything a
# failed try left there goes first. A test machine's installs would tell
# Homebrew's analytics nothing, so none are sent.
install_ninja() {
    # shellcheck disable=SC2016  # the container's shell expands $(...)
    as_user 'set -e
        export NONINTERACTIVE=1 HOMEBREW_NO_ANALYTICS=1
        sudo rm -rf /home/linuxbrew
        bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        /home/linuxbrew/.linuxbrew/bin/brew install ninja'
}

# Prints, NUL-separated, the paths of this folder's files that Git tracks or
# would add.
project_files() {
    local root=$1 path
    while IFS= read -r -d '' path; do
        if [[ -e $root/$path ]]; then
            printf '%s\0' "$path"
        fi
    done < <(git -C "$root" ls-files -z --cached --others --exclude-standard)
}

# Copies this folder's files into the container's copy of the project, in
# place of Step One's clone.
copy_project() {
    local root=$1
    echo "== Copying this folder's files into the container"
    as_user "mkdir -p '$PROJECT'"
    project_files "$root" |
        tar -C "$root" --null -T - -cf - |
        lxc exec -T "$CONTAINER" --user "$USER_ID" --group "$USER_ID" --cwd "$PROJECT" -- tar -xf -
}

# Step Two.
get_treeminer() {
    as_user "set -e
        cd '$PROJECT'
        rm -rf tree_miner
        git clone https://github.com/TreeCityWes/tree_miner.git"
}

# Step Four, from the cached installer, which the container reads in place.
# Without sudo the installer's writes to system folders fail, as the README
# says, so the toolkit counts as installed when its nvcc reports release 12.8,
# the check docs/engineering.md gives.
install_cuda() {
    local cache=$1
    fetch_cuda_installer "$cache"
    if ! lxc config device get "$CONTAINER" lxd-test-cache source >/dev/null 2>&1; then
        lxc config device add "$CONTAINER" lxd-test-cache disk \
            source="$cache" path="$CACHE_MOUNT" readonly=true
    fi
    as_user "set -e
        cd '$PROJECT'
        rm -rf cuda-12.8
        status=0
        sh '$CACHE_MOUNT/$CUDA_INSTALLER' --silent --toolkit --no-man-page --nox11 \\
            --toolkitpath=\"\$PWD/cuda-12.8\" || status=\$?
        echo \"The CUDA installer's exit status: \$status\"
        version=\$(./cuda-12.8/bin/nvcc --version 2>/dev/null) || version=
        if [[ \$version != *'release 12.8'* ]]; then
            echo \"The CUDA 12.8 toolkit isn't in cuda-12.8/. The installer's log:\" >&2
            tail -n 20 /tmp/cuda-installer.log >&2 || true
            exit 1
        fi"
    lxc config device remove "$CONTAINER" lxd-test-cache
}

# Step Five.
install_vcpkg() {
    as_user "set -e
        cd '$PROJECT'
        rm -rf vcpkg
        git clone https://github.com/microsoft/vcpkg.git vcpkg
        ./vcpkg/bootstrap-vcpkg.sh -disableMetrics"
}

# Step Six without its tests, which can run while a miner holds the GPU.
compile_miner() {
    as_user "cd '$PROJECT' && ./bin/end-user/build-treeminer.sh --skip-tests"
}

# Step Six as the README has it. Nothing is left to compile, so it runs the
# tests.
build_and_test() {
    as_user "cd '$PROJECT' && ./bin/end-user/build-treeminer.sh"
}

# Runs a check, the rest of the arguments, as a condition, and records it in
# the results array of main, which calls every check: PASS or FAIL, then $1,
# what it checks.
expect() {
    local what=$1
    shift
    if "$@"; then
        results+=("PASS  $what")
    else
        results+=("FAIL  $what")
    fi
}

# Records a check that failed outright.
fail() {
    results+=("FAIL  $1")
}

# True when $1, a number, is above zero.
above_zero() {
    awk -v n="$1" 'BEGIN { exit !(n > 0) }'
}

# Ends any miner and capture a stopped check left in the container, empties
# the check's folder, and empties the DNS cache, so every lookup the miner
# makes goes out where the capture sees it.
prepare_check() {
    as_root bash -c "pkill -x xenblocksMiner; pkill -x tcpdump
        rm -rf '$CHECK_DIR' && mkdir -m 1777 '$CHECK_DIR' && resolvectl flush-caches"
}

# Captures, until stopped, every packet the container sends or receives
# except its own loopback traffic, keeping DNS lookups even on loopback.
start_capture() {
    as_root bash -c "setsid tcpdump -i any -nn -U -w '$CHECK_DIR/traffic.pcap' \
        'not (net 127.0.0.0/8 or host ::1) or port 53' \
        >'$CHECK_DIR/tcpdump.txt' 2>&1 </dev/null &"
    if ! wait_for 10 as_root grep -q 'listening on' "$CHECK_DIR/tcpdump.txt"; then
        echo "The packet capture didn't start:" >&2
        as_root cat "$CHECK_DIR/tcpdump.txt" >&2
        return 1
    fi
}

capture_stopped() {
    ! as_root pgrep -x tcpdump
}

# Starts the miner in the background as the README does, for address $1 at
# developer fee $2. Its output goes to miner.log, and its exit status to
# miner.status once it ends.
start_miner() {
    local address=$1 fee=$2 run
    # shellcheck disable=SC2016  # $? belongs to the inner shell
    printf -v run 'cd %q && ./bin/end-user/run-treeminer.sh %q --totalDevFee %q >%q 2>&1; echo $? >%q' \
        "$PROJECT" "$address" "$fee" "$CHECK_DIR/miner.log" "$CHECK_DIR/miner.status"
    as_user "setsid bash -c $(printf %q "$run") </dev/null >/dev/null 2>&1 &"
}

# Waits for the console to come up. False if the miner ends first, or takes
# longer than STARTUP_LIMIT.
wait_for_console() {
    local waited=0
    until as_root grep -qs 'Dashboard ready' "$CHECK_DIR/miner.log"; do
        if as_root test -e "$CHECK_DIR/miner.status" || ((waited >= STARTUP_LIMIT)); then
            return 1
        fi
        sleep 1
        waited=$((waited + 1))
    done
}

# Stops the miner as Ctrl+C would, and prints its exit status, or "none" if it
# hadn't stopped after STOP_LIMIT seconds, when it is killed.
stop_miner() {
    as_root pkill -INT -x xenblocksMiner || true
    if wait_for "$STOP_LIMIT" as_root test -s "$CHECK_DIR/miner.status"; then
        as_root cat "$CHECK_DIR/miner.status"
    else
        as_root pkill -KILL -x xenblocksMiner || true
        echo none
    fi
}

# Prints the miner's log as lines of text: the status line's carriage returns
# become line breaks, and colors are dropped.
miner_log() {
    as_root cat "$CHECK_DIR/miner.log" | tr '\r' '\n' | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g'
}

# Prints the given fields of each captured packet that matches a display
# filter, one packet per line, the fields separated by |. ICMP and ICMPv6
# error messages and redirects are left out: each carries a copy of the packet
# it answers, which would otherwise count as sent again.
packets() {
    local filter=$1 field args=()
    shift
    for field in "$@"; do
        args+=(-e "$field")
    done
    as_root tshark -r "$CHECK_DIR/traffic.pcap" -n \
        -Y "($filter) && !(icmp.type in {3, 4, 5, 11, 12}) && !(icmpv6.type in {1, 2, 3, 4, 137})" \
        -T fields -E separator='|' "${args[@]}" 2>/dev/null
}

# Records what log $1 shows, for address $2 at developer fee $3.
check_log() {
    local log=$1 address=$2 fee=$3 rate unexpected
    expect "log: the developer fee is $fee/1000" \
        grep -qxF "Total developer fee set to: $fee" <<<"$log"
    expect "log: logged in as $address" \
        grep -qF "Logged in as $address. Devfee set at $fee/1000." <<<"$log"
    expect "log: the GPU passed its Argon2 self-test" \
        grep -qE '^GPU #[0-9]+ Argon2 CPU/CUDA self-test passed\.$' <<<"$log"
    expect "log: the console came up on 127.0.0.1 only" \
        grep -qF 'Dashboard ready — open http://127.0.0.1:42069 (this machine only)' <<<"$log"
    rate=$({ grep -oE '^[0-9]+\.[0-9] kH/s' <<<"$log" || true; } |
        awk '{ rate = $1 } END { print rate + 0 }')
    expect "log: hashing at $rate kH/s" above_zero "$rate"
    unexpected=$(grep -E 'ERROR|FATAL|WARN' <<<"$log" |
        grep -vE '[[:space:]]WARN[[:space:]]+DIFFICULTY[[:space:]]' || true)
    expect "log: no ERROR, FATAL or WARN line apart from difficulty readings" test -z "$unexpected"
    if [[ -n $unexpected ]]; then
        local lines
        mapfile -t lines <<<"$unexpected"
        echo "Unexpected log lines:"
        printf '    %s\n' "${lines[@]}"
    fi
}

# Records what the console's /stats showed. $2 is the difficulty the
# XenBlocks server gave.
check_console() {
    local stats=$1 server_difficulty=$2 summary rate difficulty state fatal
    if [[ -z $stats ]]; then
        fail "console: /stats answered"
        return 0
    fi
    summary=$(as_root jq -r '"\(.recentHashrate | floor) \(.difficulty) \(.serverState) \(.fatalDurabilityFailure)"' \
        <<<"$stats") || summary="? ? ? ?"
    read -r rate difficulty state fatal <<<"$summary"
    expect "console: /stats shows $rate H/s" above_zero "$rate"
    expect "console: the server is $state" test "$state" = up
    expect "console: no durability failure" test "$fatal" = false
    expect "console: difficulty $difficulty, as the server gave ($server_difficulty)" \
        test "$difficulty" = "$server_difficulty"
}

# Records whether everything the container sent matches "What Leaves the
# Machine", and that the miner asked the server for the difficulty and looked
# up the stats service. The network's own housekeeping isn't counted: ARP,
# IPv6 neighbor discovery, the errors the network sends back, and the
# resolver's tries with the container's search domains on the end.
check_traffic() {
    local queries answers syns requests responses hellos udp pings
    if ! queries=$(packets 'dns.flags.response == 0' dns.qry.name) ||
        ! answers=$(packets 'dns.flags.response == 1' dns.qry.name dns.a dns.aaaa) ||
        ! syns=$(packets 'tcp.flags.syn == 1 && tcp.flags.ack == 0' ip.dst ipv6.dst tcp.dstport) ||
        ! requests=$(packets http.request tcp.dstport http.host http.request.method http.request.uri) ||
        ! responses=$(packets http.response http.response_for.uri http.response.code) ||
        ! hellos=$(packets 'tls.handshake.type == 1' tcp.dstport tls.handshake.extensions_server_name) ||
        ! udp=$(packets 'udp && !dns && !dhcp && !dhcpv6 && !(ip.dst == 224.0.0.0/4) && !(ipv6.dst == ff00::/8)' \
            ip.dst ipv6.dst udp.dstport) ||
        ! pings=$(packets 'icmp.type == 8 || icmpv6.type == 128' ip.dst ipv6.dst); then
        fail "network: read the captured traffic"
        return 0
    fi

    local unexpected=() looked_up name base domain searches=()
    looked_up=$(sort -u <<<"$queries")
    expect "network: looked up $SERVER" grep -qxF "$SERVER" <<<"$looked_up"
    expect "network: looked up $STATS, for the stats report" grep -qxF "$STATS" <<<"$looked_up"
    # When a name has no IPv6 address, the resolver also tries it with the
    # container's search domains appended, such as xenblocks.io.lxd, which
    # LXD's own DNS server answers. Those count as the same lookup.
    # shellcheck disable=SC2016  # $1 and $i are awk's
    mapfile -t searches < <(as_root awk '$1 == "search" { for (i = 2; i <= NF; i++) print $i }' \
        /etc/resolv.conf || true)
    while read -r name; do
        base=$name
        for domain in "${searches[@]}"; do
            base=${base%."$domain"}
        done
        if [[ -n $name && $base != "$SERVER" && $base != "$STATS" ]]; then
            unexpected+=("DNS lookup of $name")
        fi
    done <<<"$looked_up"

    # Which name each address in a DNS answer belongs to.
    local -A owner=()
    local qname a4 a6 ip ips
    while IFS='|' read -r qname a4 a6; do
        IFS=, read -r -a ips <<<"$a4,$a6"
        for ip in "${ips[@]}"; do
            if [[ -n $ip ]]; then
                owner[$ip]=$qname
            fi
        done
    done <<<"$answers"

    local dst4 dst6 port dst to
    while IFS='|' read -r dst4 dst6 port; do
        dst=${dst4:-$dst6}
        if [[ -z $dst ]]; then
            continue
        fi
        to=${owner[$dst]:-unnamed}:$port
        if [[ $to != "$SERVER:80" && $to != "$STATS:443" && $port != 53 ]]; then
            unexpected+=("TCP connection to $dst port $port (${owner[$dst]:-no DNS name})")
        fi
    done <<<"$syns"

    local host method uri asks=0
    while IFS='|' read -r port host method uri; do
        if [[ -z $method ]]; then
            continue
        fi
        if [[ $port == 80 && $host == "$SERVER" ]] &&
            [[ "$method $uri" == "GET /difficulty" || "$method $uri" == "POST /verify" ||
                "$method $uri" == "GET /get_block?key="* ]]; then
            if [[ $uri == /difficulty ]]; then
                asks=$((asks + 1))
            fi
        else
            unexpected+=("HTTP $method http://$host:$port$uri")
        fi
    done <<<"$requests"

    local code answered=0
    while IFS='|' read -r uri code; do
        if [[ $uri == "http://$SERVER/difficulty" && $code == 200 ]]; then
            answered=$((answered + 1))
        fi
    done <<<"$responses"
    expect "network: $asks requests for http://$SERVER/difficulty, $answered answered 200" \
        above_zero "$answered"

    local sni
    while IFS='|' read -r port sni; do
        if [[ -n $port && ($port != 443 || $sni != "$STATS") ]]; then
            unexpected+=("TLS to port $port for ${sni:-no server name}")
        fi
    done <<<"$hellos"

    while IFS='|' read -r dst4 dst6 port; do
        if [[ -n $port ]]; then
            unexpected+=("UDP to ${dst4:-$dst6} port $port")
        fi
    done <<<"$udp"

    # Pings too: a program can send them without root.
    while IFS='|' read -r dst4 dst6; do
        if [[ -n $dst4$dst6 ]]; then
            unexpected+=("Ping to ${dst4:-$dst6}")
        fi
    done <<<"$pings"

    expect "network: no other connection, UDP packet or ping" test "${#unexpected[@]}" -eq 0
    if ((${#unexpected[@]} > 0)); then
        echo "Unexpected traffic:"
        printf '    %s\n' "${unexpected[@]}" | sort -u
    fi
}

# The startup check: runs the miner for address $2 at developer fee $3, and
# records what the log, the console and the traffic show. Copies the log and
# the capture to $1.
startup_check() {
    local keep=$1 address=$2 fee=$3 stats='' status log server_difficulty
    echo "== Startup check: mining for $RUN_SECONDS seconds after the console is up,"
    echo "   for $address at a developer fee of $fee/1000"
    prepare_check
    start_capture
    start_miner "$address" "$fee"
    if wait_for_console; then
        sleep "$RUN_SECONDS"
        stats=$(as_root curl -fsS -m 5 "$CONSOLE/stats" 2>/dev/null) || stats=
    else
        fail "the console came up within $STARTUP_LIMIT seconds"
        # Such as a miner that refused its address and stopped.
        echo "The console didn't come up. The end of the miner's log:"
        { miner_log || true; } | tail -n 5 | sed 's/^/    /'
    fi
    status=$(stop_miner)
    as_root pkill -INT -x tcpdump || true
    wait_for 10 capture_stopped || true

    rm -rf "$keep"
    mkdir -p "$keep"
    as_root cat "$CHECK_DIR/miner.log" >"$keep/miner.log" || true
    as_root cat "$CHECK_DIR/traffic.pcap" >"$keep/traffic.pcap" || true

    log=$(miner_log) || log=
    check_log "$log" "$address" "$fee"
    expect "the miner stopped cleanly on Ctrl+C (exit status $status)" test "$status" = 0
    server_difficulty=$(packets 'http.response && http.response_for.uri contains "/difficulty"' \
        json.value.string | tail -n 1) || server_difficulty=
    check_console "$stats" "${server_difficulty:-unknown}"
    check_traffic
}

# On any exit: stops the container, which stops the miner and the capture if
# a check left them running, so nothing the test started keeps running.
cleanup() {
    if container_running; then
        echo "== Stopping the container"
        lxc stop "$CONTAINER" --timeout 60 || lxc stop "$CONTAINER" --force || true
    fi
}

main() {
    local mode=test address=$DEFAULT_ADDRESS fee=$DEFAULT_DEV_FEE
    while (($# > 0)); do
        case $1 in
            --fresh) mode=fresh ;;
            --delete) mode=delete ;;
            --totalDevFee)
                if (($# < 2)) || [[ ! $2 =~ ^[0-9]{1,4}$ ]] || ((10#$2 > 1000)); then
                    echo "--totalDevFee needs a whole number from 0 to 1000 (thousandths)" >&2
                    return 2
                fi
                fee=$((10#$2))
                shift
                ;;
            0x*)
                if [[ ! $1 =~ ^0x[0-9a-fA-F]{40}$ ]]; then
                    echo "not an address: $1 (it needs 0x and 40 hexadecimal digits)" >&2
                    return 2
                fi
                address=$1
                ;;
            -h | --help) echo "$USAGE"; return 0 ;;
            *) echo "unknown option: $1" >&2; echo "$USAGE" >&2; return 2 ;;
        esac
        shift
    done
    if ! command -v lxc >/dev/null; then
        echo "This test needs LXD's lxc command, and the NVIDIA driver on this computer." >&2
        return 2
    fi

    local root cache
    root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
    cache=$root/.lxd-test-cache

    if [[ $mode != test ]] && container_exists; then
        echo "== Deleting the container $CONTAINER"
        lxc delete --force "$CONTAINER"
    fi
    if [[ $mode == delete ]]; then
        return 0
    fi

    # From here on, the container is stopped on the way out, and any failure
    # exits with status 1. A busy GPU exits with 3 directly, past the trap.
    trap cleanup EXIT
    trap 'exit 1' ERR
    if ! container_exists; then
        create_container
    elif ! container_running; then
        echo "== Starting the container $CONTAINER"
        start_container
    fi
    setup_step packages "the packages the README's Prerequisites name" install_packages
    setup_step ninja "Homebrew and Ninja (Step Three)" install_ninja
    copy_project "$root"
    setup_step treeminer "TreeMiner's source (Step Two)" get_treeminer
    setup_step cuda "the CUDA 12.8 toolkit (Step Four)" install_cuda "$cache"
    setup_step vcpkg "vcpkg (Step Five)" install_vcpkg
    setup_step compile "compiling the miner (Step Six, without its tests)" compile_miner
    if gpu_busy "the build's tests"; then
        exit 3
    fi
    setup_step build "building and testing the miner (Step Six)" build_and_test
    if gpu_busy "the startup check"; then
        exit 3
    fi

    local results=() result failed=0
    startup_check "$cache/last-check" "$address" "$fee"
    echo
    echo "Startup check:"
    printf '  %s\n' "${results[@]}"
    echo "The miner's log and the captured traffic are in $cache/last-check/."
    for result in "${results[@]}"; do
        if [[ $result == FAIL* ]]; then
            failed=1
        fi
    done
    if ((failed)); then
        echo "The startup check failed."
        return 1
    fi
    echo "The startup check passed."
}

main "$@"
