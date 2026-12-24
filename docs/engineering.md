# XenBlocks Tree Miner Helper — Engineering Reference

How XenBlocks Tree Miner Helper is built and why: how each component is
installed, the decisions behind the build, how to validate a build, and what
to do when something goes wrong.

**For how the pieces fit** at build time and at run time, see
[`docs/architecture.md`](architecture.md). **For every command and flag**, see
[`docs/project-commands.md`](project-commands.md).

---

## Table of Contents

- [Terminology](#terminology)
- [Quick Start](#quick-start)
- [Project Commands](#project-commands) → [`docs/project-commands.md`](project-commands.md)
- [Installation Details](#installation-details)
  - [Ninja](#ninja)
  - [CUDA 12.8 Toolkit](#cuda-128-toolkit)
  - [vcpkg](#vcpkg)
  - [TreeMiner Source](#treeminer-source)
- [Engineering Decisions](#engineering-decisions)
  - [A Brew-Free Build Environment](#a-brew-free-build-environment)
  - [CUDA 12.8, Toolkit Only](#cuda-128-toolkit-only)
  - [Static Libraries](#static-libraries)
  - [Native Code for the Local GPU](#native-code-for-the-local-gpu)
  - [One Working Folder](#one-working-folder)
  - [Console on the Local Machine Only](#console-on-the-local-machine-only)
  - [Developer Fee](#developer-fee)
  - [Running Without the Supervisor](#running-without-the-supervisor)
  - [Limiting GPU Usage](#limiting-gpu-usage)
  - [Stats Upload](#stats-upload)
- [Difficulty and the First Run](#difficulty-and-the-first-run)
- [Wallet Address Format](#wallet-address-format)
- [Validating a Build](#validating-a-build)
  - [Pre-Merge Checks](#pre-merge-checks)
  - [The LXD Startup Test](#the-lxd-startup-test)
- [Performance](#performance)
  - [Desktop Responsiveness](#desktop-responsiveness)
- [Troubleshooting](#troubleshooting)
- [Debugging](#debugging)
- [Dependency Management](#dependency-management)
  - [How Versions Are Pinned](#how-versions-are-pinned)
  - [Dependency Inventory](#dependency-inventory)

---

## Terminology

- **Difficulty**: the Argon2id memory cost `m`, in KiB, that every hash must
  use. The XenBlocks server sets it for the whole network.
- **Find**: a hash that contains a block pattern: `XEN11` (an XNM block, and
  a super block if the hash also has 50 or more capital letters) or `XUNI`
  and a digit (a XUNI block, valid only from :55 to :05 around each hour).
- **Journal**: TreeMiner's SQLite database of finds,
  `run/treeminer-journal.db`.
- **H/s, kH/s**: hashes per second, and thousands of hashes per second.
- **Compute capability**: an NVIDIA GPU generation's instruction-set version,
  such as 8.9 for the RTX 40 series, which CUDA builds target as `sm_89`.
- **Triplet**: vcpkg's name for a target platform plus how its libraries are
  linked.
- **Brew-free**: run with `PATH=/usr/local/bin:/usr/bin:/bin`, so no Homebrew
  program is found.
- **Duty cycle**: the share of each period the miner runs under `--gpu-duty`.

---

## Quick Start

1. Install: follow the README's [User](../README.md#user) install.
2. `./bin/end-user/check-for-treeminer-updates.sh` — check for a newer
   TreeMiner, and update to it if you choose; see
   [Update](../README.md#update).
3. `./bin/end-user/run-treeminer.sh 0xYourAddress --totalDevFee 50 --gpu-duty 90`
   — mine, with a 5% developer fee and the GPU about 90% busy.
4. Open <http://127.0.0.1:42069> — the console.
5. Ctrl+C — stop.
6. `./bin/end-user/build-treeminer.sh` — rebuild and test.

---

## Project Commands

Every command, with its flags and an example, is in
[`docs/project-commands.md`](project-commands.md).

| You want to | Go to |
| --- | --- |
| Start or stop mining | [Lifecycle Commands](project-commands.md#lifecycle-commands) |
| Rebuild or rerun the tests | [Build Commands](project-commands.md#build-commands) |
| Change how the miner runs | [Miner Flags](project-commands.md#miner-flags) |
| Check the server, the console or the GPU | [Checks and Diagnostics](project-commands.md#checks-and-diagnostics) |
| Update or uninstall | [Maintenance](project-commands.md#maintenance) |
| Check a change to this project | [Developer Commands](project-commands.md#developer-commands) |

---

## Installation Details

The steps themselves are in the README's [User](../README.md#user) install.
This section explains each component: where it goes, how it is installed, and
what to watch for. Paths are relative to this folder. Each choice follows the
principle in
[Minimal System Footprint](architecture.md#minimal-system-footprint).

| Component | Where | Size | How it is installed |
| --- | --- | --- | --- |
| Ninja | Homebrew | — | `brew install ninja` |
| CUDA 12.8.1 toolkit | `cuda-12.8/` | about 8.7 GB | NVIDIA's runfile, toolkit only |
| vcpkg | `vcpkg/` | about 2 GB | `git clone`, then its bootstrap script |
| Built libraries | `vcpkg-cache/` | about 60 MB | by vcpkg, during the first build |
| TreeMiner source | `tree_miner/` | — | `git clone` |
| Build output | `tree_miner/build/` | about 60 MB | `./bin/end-user/build-treeminer.sh` |

### Ninja

The build script calls Ninja by its full path at Homebrew's default Linux
location, `/home/linuxbrew/.linuxbrew/bin/ninja`, because the rest of the
build runs with Homebrew off `PATH`. With Homebrew installed anywhere else,
change that path at the top of `bin/end-user/build-treeminer.sh`.

### CUDA 12.8 Toolkit

Homebrew has no CUDA, so the toolkit comes from NVIDIA's runfile,
`cuda_12.8.1_570.124.06_linux.run`, from
<https://developer.download.nvidia.com/compute/cuda/12.8.1/local_installers/>.
NVIDIA publishes its MD5, `e281945bf4ea42788db29457ebc1e6ae`, at
<https://developer.download.nvidia.com/compute/cuda/12.8.1/docs/sidebar/md5sum.txt>.

- `--toolkit` installs the toolkit alone. The runfile's own driver is never
  installed; the system's driver keeps running the GPU.
- `--toolkitpath` puts it in `cuda-12.8/`, inside this folder, so no `sudo` is
  needed.
- `--nox11` keeps the installer from trying to open an xterm when it has no
  terminal; see [Troubleshooting](#troubleshooting).
- The installer unpacks into `/tmp` first. If `/tmp` is short on space, add
  `--tmpdir=` with a roomier folder.
- Afterwards, `cuda-12.8/bin/nvcc --version` reports 12.8.93.

**Side effects.** Without `sudo`, the installer's attempts to create
`/usr/local/cuda`, write install records under `/var/log` and add menu entries
under `/usr/share/applications` fail, so nothing changes there. It does add
three Nsight launchers to `~/.local/share/applications/` (`nsight.desktop`,
`nsight-compute.desktop` and `nsight-systems.desktop`), and leaves its log at
`/tmp/cuda-installer.log`. The 5.1 GB installer can be deleted once the
toolkit is in place.

### vcpkg

- **A full clone, not a shallow one.** TreeMiner pins its library versions to
  a vcpkg commit (`aae277acf4e7` as of TreeMiner v1.4.1), and that commit must
  be in the clone's history.
- **Metrics off**, through `-disableMetrics` at bootstrap and
  `VCPKG_DISABLE_METRICS=1` in every build.

### TreeMiner Source

A plain `git clone` of <https://github.com/TreeCityWes/tree_miner> into
`tree_miner/`. The setup never modifies it, so updates with `git pull` apply
cleanly.

---

## Engineering Decisions

### A Brew-Free Build Environment

Homebrew on Linux usually comes first on `PATH`, and its packages often
include binutils (`ld`, `as`, `ar`, `nm`, `ranlib`, `strip`, `objcopy`) as
well as OpenSSL, SQLite, zlib, curl and pkgconf. GCC finds `as` and `ld`
through `PATH`, so a plain build would assemble and link with Homebrew's
tools, and CMake or pkg-config could pick up Homebrew's libraries instead of
vcpkg's.

`build-treeminer.sh` therefore runs every step under `env -i`, passing only
`HOME`, `USER`, `LANG`, `TERM`, `PATH=/usr/local/bin:/usr/bin:/bin` and the
vcpkg variables. Ninja is the one Homebrew program it uses, by full path.

**Check:** `ldd tree_miner/build/bin/xenblocksMiner` lists only the system's
C library family (`libc`, `libm`, `libpthread`, `libdl`, `librt`) and the
driver's `libnvidia-ml.so.1`, and
`readelf -d tree_miner/build/bin/xenblocksMiner | grep -i path` prints
nothing, meaning the program has no RPATH.

### CUDA 12.8, Toolkit Only

- Homebrew has no CUDA, and `apt` would need `sudo`.
- 12.8 is the toolkit TreeMiner's build instructions use
  (`tree_miner/treeminer/doc/BUILD_INSTRUCTIONS.md`). It covers every NVIDIA
  generation from Maxwell to Blackwell; RTX 50-series cards need 12.8 or
  newer.
- Older toolkits carry a known risk: TreeMiner's change log
  (`tree_miner/treeminer/CHANGES-FROM-UPSTREAM.md`) records an nvcc 11.5
  miscompilation that produced invalid GPU first-block digests.
- The toolkit only, never the runfile's driver: the system's package manager
  owns the driver, and it stays as it is.

### Static Libraries

TreeMiner's own triplet, `x64-linux-static` (in
`tree_miner/treeminer/custom-triplets/`), builds every vcpkg library as a
static archive. Its CMake option `XENBLOCKS_STATIC_LIBSTDCXX`, on by default,
links the C++ runtime statically too. vcpkg's own build helpers use the
standard `x64-linux` triplet. The result is one program that needs neither
`cuda-12.8/` nor `vcpkg/` to run.

### Native Code for the Local GPU

TreeMiner's CMake asks `nvidia-smi` for the local GPU's compute capability and
compiles for that alone, for example `89` on an RTX 40-series card. That keeps
the build short and the program small. Build on each machine rather than
copying the program to another.

### One Working Folder

The miner keeps `config.txt`, `difficulty.cache`, its journal, its logs and
`dashboard.url` in whatever folder it starts in. Starting it from different
folders would scatter that state, and leave finds in a journal nothing reads.
`run-treeminer.sh` always moves into `run/` first, and passes the journal's
full path as well. Both scripts find this folder from their own location,
resolving any symbolic links, so they work from anywhere.

### Console on the Local Machine Only

The miner's default `--dashboard-bind` is `0.0.0.0`, meant for rented GPU
servers and home networks. hashhead.io's install page says `127.0.0.1`, but
the code says otherwise. The console has no login, so the script passes
`127.0.0.1`. To view it from another computer, tunnel over SSH rather than
binding wider: `ssh -L 42069:127.0.0.1:42069 <miner host>`.

### Developer Fee

`--totalDevFee` is in thousandths: of every 1,000 GPU batches, that many are
hashed for the developers instead of for you, so `10` is 1% and `50` is 5%.
TreeMiner's README runs with `0`, and so does `run-treeminer.sh` unless you
pass your own value; the README's quick start passes `--totalDevFee 50`.

Fee batches use the developer address built into the miner,
`0x24691E54aFafe2416a8252097C9Ca67557271475`, as the hash salt, so their
blocks are credited to that address. TreeMiner inherits it from Woody Miner,
and neither TreeMiner's code nor its notes say who controls it. Your own
address goes into those hashes' key prefix, so your contribution can be traced
to you. With `--ecoDevAddr` set, half of the fee batches go to that address
instead.

### Running Without the Supervisor

Without `--execute`, the program supervises itself: it starts a copy with
`--execute` and starts it again whenever it ends abnormally, up to 42,069
times. TreeMiner's README runs it with `--execute`, and so does the script,
which keeps to one process and makes Ctrl+C simple. The cost is that nothing
restarts the miner after a crash. TreeMiner's own deployment relies on
systemd's `Restart=always` instead; see the README's
[Road Map](../README.md#road-map).

### Limiting GPU Usage

TreeMiner has no usage limit, so `run-treeminer.sh` adds `--gpu-duty PERCENT`.
Below 100, the script stays as the miner's parent: it runs the miner in the
background, pauses it with `SIGSTOP` for the rest of every 10-second period,
and resumes it with `SIGCONT`. On a stop, it resumes the miner before passing
the stop on as `SIGTERM`, so the miner is never left paused, and it returns
the miner's exit status. At 100, the default, it replaces itself with the
miner as before.

The period is 10 seconds because GPU work the miner queued before a pause
keeps running for a fraction of a second. With 1-second periods the pauses
were too short for the GPU to rest at all. Example measurements on an NVIDIA
GeForce RTX 4050 Laptop GPU, in test mode at difficulty 10,000, sampled four
times a second:

| Setting | GPU busy | Power |
| --- | --- | --- |
| full speed | 99% | 68.7 W |
| `--gpu-duty 90`, with 1-second periods | 99% | 65.4 W |
| `--gpu-duty 90`, with 10-second periods | 90% | 64.3 W |

The pauses freeze the whole miner, including its console and its requests to
the server. One-second pauses at 90% do no harm. At low percentages the pauses
last several seconds, and a request to the server may time out and be tried
again. The only watchdog in TreeMiner belongs to the platform mode, which is
off unless started with `--platform-mode`.

**Why not a power cap?** On GPUs that allow it, `sudo nvidia-smi -pl WATTS`
caps the GPU's power in hardware, with no pauses (`nvidia-smi -q -d POWER`
shows the allowed range). It needs `sudo`, changes a system setting and resets
at reboot, so this setup leaves it out; see
[Minimal System Footprint](architecture.md#minimal-system-footprint).

### Stats Upload

Unless started with `--donotupload`, the miner posts a stats report every 60
seconds to `https://woodyminer.com/api/stat/upload`, the stats service of
Woody Miner, which TreeMiner is forked from. The report carries the miner
address, a machine id, the optional `--customName`, difficulty, uptime, block
counts, hashrate and power, and each GPU's name, memory, utilization, power
and hashrate. TreeMiner's README doesn't pass `--donotupload`, and neither
does `run-treeminer.sh`, so the upload is on unless you add the flag.

---

## Difficulty and the First Run

At startup the miner takes its difficulty from `run/difficulty.cache` and then
asks the server at once. With no cache it starts at 42,069 until the server
answers; see [Difficulty Updates](architecture.md#difficulty-updates). How the
server sets the difficulty, and what it means for a miner's odds, is in
[Difficulty Mechanics](architecture.md#difficulty-mechanics).

The XenBlocks API has outages in which it accepts connections but never
answers: `curl -m 10 http://xenblocks.io/difficulty` times out while the
explorer, `explorer.xenblocks.io`, still loads. Start a first run once the
API answers. Difficulty figures in older guides go stale quickly; TreeMiner's
`docs/UNIVERSAL_MINER_SETUP.md`, for example, quotes a difficulty of 1,100.

---

## Wallet Address Format

The miner accepts an address only if it equals its own EIP-55 checksum form,
the mixed-case form wallets display. It rejects an address written in all
lowercase, and anything that isn't a full 40-character address. Copy the
address from the wallet rather than typing it.

---

## Validating a Build

| Check | How | Pass |
| --- | --- | --- |
| TreeMiner's test suites | `./bin/end-user/build-treeminer.sh` runs them after every build | all pass (42 as of TreeMiner v1.4.1 + 4 commits, `d445807`; 32 at v1.4.1) |
| CPU and GPU agree | [Comparing CPU and GPU Hashes](project-commands.md#comparing-cpu-and-gpu-hashes) | identical digests at every difficulty tried |
| GPU speed | the GPU-speed row under [Checks and Diagnostics](project-commands.md#checks-and-diagnostics) | hashrate × difficulty steady across difficulties; see [Performance](#performance) |
| The whole miner, offline | [Test Mode in a Scratch Folder](project-commands.md#test-mode-in-a-scratch-folder) | `GPU #0 Argon2 CPU/CUDA self-test passed.`, steady hashing, and a clean stop on Ctrl+C |
| Address check | `./bin/end-user/run-treeminer.sh 0x1234` | the miner rejects the address and exits |
| Linkage | `ldd tree_miner/build/bin/xenblocksMiner` | system C libraries and `libnvidia-ml.so.1` only |
| Lint and secret scan | `./bin/dev/pre-merge-checks.sh`; see [Pre-Merge Checks](#pre-merge-checks) | `All checks passed.` |
| A fresh install, and a normal startup | `./bin/dev/test-startup-in-lxd.sh`; see [The LXD Startup Test](#the-lxd-startup-test) | `The startup check passed.` |

Test mode mines at a fixed difficulty under the zero address and submits
nothing, so a find made in a test run is never sent.

### Pre-Merge Checks

`./bin/dev/pre-merge-checks.sh` runs four checks. GitHub runs the same script
on every pull request and every push to `main`
(`.github/workflows/pre-merge-checks.yml`), and shows its summary on the run's
page. A repository ruleset makes it a required check: a pull request can merge
into `main` only once it passes. The repository's admins can override that on
a pull request.

| Check | Version | What it checks |
| --- | --- | --- |
| ShellCheck | 0.12.0 | every shell script, with all of its checks at every severity |
| actionlint | 1.7.12 | every GitHub workflow, with ShellCheck on their `run:` steps |
| zizmor | 1.33.1 | every GitHub workflow, for security problems of high severity |
| secretlint | 11.7.1 | every text file Git tracks or would add, for secrets such as access tokens, API keys and private keys, with its recommended rules (`.secretlintrc.json`) |

The workflow checks and the secret scan are
[lp-ranger](https://github.com/nottoseethesun/lp-ranger)'s, at its settings.
lp-ranger checks shell code only in its workflows' `run:` steps, through
actionlint; here ShellCheck also runs on the scripts themselves.

Each tool is its project's own release program for Linux on x86_64, pinned in
the script by version and SHA-256. The first run downloads them into
`.check-tools/`, which Git ignores, and keeps a download only if it and the
program in it have their pinned SHA-256; every run checks each program again
before running it. All four checks run even when one fails, and the exit
status is 1 if any did. To move a tool to a new version, change its pin: the
version, the download's URL and SHA-256 from the release, and the program's
SHA-256.

### The LXD Startup Test

`./bin/dev/test-startup-in-lxd.sh` checks that the README's
[User](../README.md#user) install works on a fresh machine, and that the miner
then starts up normally. The machine is an LXD container running Ubuntu 24.04,
with this computer's NVIDIA GPU passed through as a CDI device. The test needs
the README's [Developer](../README.md#developer) install: LXD 5.21 or newer,
with the current user in the `lxd` group, and the NVIDIA driver.

**Setup.** The test follows the README's Prerequisites and User install in
the container, as its `ubuntu` user. In place of Step One's clone, it copies
in this folder's files, those Git tracks or would add, so it tests changes not
yet pushed. The first run downloads the 5.1 GB CUDA installer into
`.lxd-test-cache/`, once, and compiles everything, which takes a while. A
setup that stops part way resumes where it stopped. `--fresh` deletes the
container and starts again, and `--delete` deletes it.

**The check.** The test then copies this folder's files in again, starts the
miner with `./bin/end-user/run-treeminer.sh`, lets it mine for 20 seconds
after its console comes up, and stops it with Ctrl+C (SIGINT). It passes when:

- the log shows the test's address and developer fee, the GPU passing its
  self-test, the console on `127.0.0.1` and a hashrate above zero, with no
  `ERROR`, `FATAL` or `WARN` line apart from the miner's difficulty readings;
- the console's `/stats` shows a hashrate above zero, the server up, no
  durability failure, and the difficulty the server gave;
- the miner exits cleanly;
- the traffic the container sent fits
  [What Leaves the Machine](architecture.md#what-leaves-the-machine): DNS
  lookups of `xenblocks.io` and `woodyminer.com`, plain-HTTP requests to
  `xenblocks.io` for `/difficulty`, `/verify` and `/get_block`, HTTPS to
  `woodyminer.com`, and nothing else: no other connection, UDP packet or
  ping. A `/difficulty` request must be answered, and the stats service's
  name must be looked up.

The check passes over the network's own housekeeping: ARP, DHCP, multicast,
IPv6 neighbor discovery, the errors the network sends back, and the resolver
trying a name again with the container's search domain on the end, as
`xenblocks.io.lxd`. When the container has no IPv6 route out, the miner's
first try at `woodyminer.com`, over IPv6, gets an "unreachable" error back,
and it then connects over IPv4.

After setup, a run takes under a minute. The miner's log and the captured
traffic are kept in `.lxd-test-cache/last-check/`, and the container is
stopped at the end.

**Whose address.** By default the miner mines for the project owner's address,
at a developer fee of 1000/1000. At that fee every GPU batch is hashed for the
developer address built into the miner, the one TreeMiner kept from Woody
Miner (see [Developer Fee](#developer-fee)), and a find is credited to the
address it was hashed for. So whoever runs the test, nothing is credited to
the owner. To test another address or fee, give them as for the run script:
`./bin/dev/test-startup-in-lxd.sh 0xYourAddress --totalDevFee 50`. At a fee of
N, N of every 1000 batches are hashed for the developer address, and the rest
for the test's address. The address must be checksummed: the miner refuses any
other, and the test then shows the end of its log. The stats report names the
test's address, with the container's machine id.

**The GPU.** The build's tests and the startup check need the GPU's memory.
When a miner is running on this computer, the test stops before each of them,
says so, and exits with status 3; stop the miner and run the test again, and
it picks up from there.

---

## Performance

Hashrate × difficulty stays about the same for a given GPU: the GPU moves
memory at a fixed rate, and each hash needs as many KiB as the difficulty.
Example measurements, from 15-second `hash-benchmark` runs on an NVIDIA
GeForce RTX 4050 Laptop GPU (6 GB):

| Difficulty | Batch | Hashrate | Power | Temperature |
| --- | --- | --- | --- | --- |
| 1,100 | 3,246 | 72,460 H/s | about 62 W | about 62 °C |
| 10,000 | 349 | 8,136 H/s | about 64 W | about 66 °C |

Power and temperature were read from `nvidia-smi` as each run ended.
TreeMiner's [CUDA tuning guide](../tree_miner/treeminer/docs/CUDA_TUNING.md)
covers the tuning flags and its benchmark method.

### Desktop Responsiveness

When the mining GPU also drives the display, the desktop can stutter.
`--cudaStreams 1` is already the default, so passing it changes nothing. The
setting to try is `--batchSize`: a smaller batch should make each GPU job
shorter and give the display more turns, at some cost in hashrate. This is
untested.

---

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `Could not find toolchain file: .../vcpkg/scripts/buildsystems/vcpkg.cmake` | CMake run by hand, pointing at a vcpkg that isn't there, such as the `~/vcpkg` other guides assume | use `./bin/end-user/build-treeminer.sh`, which passes the vcpkg in this folder |
| `unable to find build program corresponding to "Ninja"` | Ninja not installed | `brew install ninja` |
| `CMAKE_CUDA_COMPILER not set` | no CUDA toolkit | install it into `cuda-12.8/` ([User install](../README.md#user)); the script passes it to CMake |
| `CMAKE_CXX_COMPILER not set` | usually a knock-on from a missing Ninja: CMake can't test compilers without a build program | install Ninja |
| `missing .../cuda-12.8/bin/nvcc`, `missing .../vcpkg/vcpkg` or `missing /home/linuxbrew/.linuxbrew/bin/ninja` | `build-treeminer.sh` found a component missing | install that component ([User install](../README.md#user)) |
| CMake says the `CMakeCache.txt` directory is different from where it was created | this folder was moved or renamed since the last build | `./bin/end-user/build-treeminer.sh --fresh` |
| `cuda_12.8.1_570.124.06_linux.run: 461: exec: -title: not found` | with no terminal attached and `DISPLAY` set, the installer tries to reopen itself in an xterm | add `--nox11` |
| Nsight entries appear in the app menu | the CUDA installer adds launchers to `~/.local/share/applications/`, even for a toolkit-only install into a user folder | delete them if unwanted |
| a vcpkg error about its baseline | TreeMiner now pins newer libraries than the vcpkg clone knows | `git -C vcpkg pull`, bootstrap again, rebuild |
| `The argument (...) for miner address (EIP55) is invalid.` | the address isn't in EIP-55 mixed case | copy it from the wallet |
| `--gpu-duty must be a whole percentage from 1 to 100` | a value such as `0`, `150` or `ninety` | pass a whole number from 1 to 100; `90` and `90%` both work |
| `http://xenblocks.io/difficulty` times out | XenBlocks API outage | wait; the miner keeps finds in its journal |

---

## Debugging

- **Logs.** `run/log0.txt` and `run/log1.txt` record key events, such as each
  find; the terminal shows everything. `--display terminal` swaps the
  scrolling log for a full-screen view.
- **Live state.** `curl -s http://127.0.0.1:42069/stats` returns hashrate,
  difficulty, server state, journal counts and waiting finds as JSON.
- **The GPU.** `nvidia-smi` shows temperature, power and memory, and
  `nvidia-smi dmon` prints them every second.
- **Self-test failure.** If the startup CPU/CUDA self-test fails, the miner
  refuses to mine. Rebuild with `./bin/end-user/build-treeminer.sh --fresh`,
  then compare hashes as in
  [Comparing CPU and GPU Hashes](project-commands.md#comparing-cpu-and-gpu-hashes).
- **A safe rehearsal.** Test mode runs the whole miner offline; see
  [Test Mode in a Scratch Folder](project-commands.md#test-mode-in-a-scratch-folder).
- **Crashes.** TreeMiner's `docs/09-ops-stability.md` records the crash
  hunting on the developer's own rig.

---

## Dependency Management

### How Versions Are Pinned

TreeMiner's manifest, `tree_miner/treeminer/vcpkg.json`, names the libraries,
and its `vcpkg-configuration.json` pins their versions to a vcpkg commit
(`aae277acf4e7` as of TreeMiner v1.4.1). vcpkg builds them from source with
the system compiler and keeps the results in `vcpkg-cache/`, through
`VCPKG_DEFAULT_BINARY_CACHE`, so later builds restore them instead of
compiling them again. Building all of them the first time takes a few
minutes.

Versions change only when a TreeMiner update moves that pin; see
[Update](../README.md#update).

### Dependency Inventory

Toolchain:

| Tool | Version | Source |
| --- | --- | --- |
| CUDA toolkit (nvcc) | 12.8 (runfile 12.8.1) | NVIDIA, in `cuda-12.8/` |
| GCC | the system's | system |
| CMake | 3.18 or newer | system |
| Ninja | current | Homebrew |
| vcpkg | current | `vcpkg/`, a full git clone |

Libraries, all static, built by vcpkg at TreeMiner v1.4.1's pin:

| Library | Version | Used for |
| --- | --- | --- |
| argon2 | 20190702 | Argon2 on the CPU |
| boost-program-options | 1.91.0 | command-line flags, with the Boost parts it needs |
| cpr | 1.14.2 | HTTP client, on curl 8.21.0 |
| crow | 1.3.3 | the console's web server, on asio 1.32.0 |
| cryptopp | 2026-03-02 | hash functions |
| nlohmann-json | 3.12.0 | JSON |
| openssl | 3.6.3 | TLS, for HTTPS |
| paho-mqtt, paho-mqttpp3 | 1.3.16, 1.6.0 | MQTT, for platform mode |
| secp256k1 | 0.7.1 | elliptic-curve signatures; TreeMiner's own port, with the recovery module |
| sqlite3 | 3.53.4 | the find journal |
| zlib, libuuid | 1.3.2, 1.0.3 | support libraries |

Developer tools, for the [Pre-Merge Checks](#pre-merge-checks), each pinned
by version and SHA-256 in `bin/dev/pre-merge-checks.sh`, and the
[LXD Startup Test](#the-lxd-startup-test):

| Tool | Version | Source |
| --- | --- | --- |
| ShellCheck | 0.12.0 | its GitHub release, in `.check-tools/` |
| actionlint | 1.7.12 | its GitHub release, in `.check-tools/` |
| zizmor | 1.33.1 | its GitHub release, in `.check-tools/` |
| secretlint | 11.7.1 | its GitHub release, in `.check-tools/` |
| actions/checkout | 6.1.0, pinned by commit | GitHub, in `.github/workflows/pre-merge-checks.yml` |
| LXD | with CDI GPU passthrough | system, for the LXD startup test only |
