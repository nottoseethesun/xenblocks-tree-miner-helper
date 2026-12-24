![Inside a shallow ice cave on Titan, a large humanoid robot kneels over a much smaller, half-finished robot. The large robot, Emma Two, is built of heavy, storm-scoured metal plate, with broad shoulders and thick, jointed fingers. She bends close, steadying the little robot's back with one hand and fitting its left arm into the shoulder socket with the other. The small robot sits upright on a flat rock, about as tall as her forearm. Its chest panel is open, showing fine wiring, and one of its two round eyes has begun to glow amber. Salvaged plates, coils, and tools lie in neat rows beside them. A work lamp casts warm light over both figures. Beyond the cave mouth, a blue-gray storm drives snow sideways across a dark, frozen plain. This is an imagined scene based on the short story "First Law" by Isaac Asimov, first published in Fantastic Universe, October 1956, and collected in The Rest of the Robots (Doubleday, 1964) and The Complete Robot (Doubleday, 1982).](assets/images/readme-banner_1168x784.png)

<sub>Inside a shallow ice cave on Titan, a large humanoid robot kneels over a
much smaller, half-finished robot. The large robot, Emma Two, is built of
heavy, storm-scoured metal plate, with broad shoulders and thick, jointed
fingers. She bends close, steadying the little robot's back with one hand and
fitting its left arm into the shoulder socket with the other. The small robot
sits upright on a flat rock, about as tall as her forearm. Its chest panel is
open, showing fine wiring, and one of its two round eyes has begun to glow
amber. Salvaged plates, coils, and tools lie in neat rows beside them. A work
lamp casts warm light over both figures. Beyond the cave mouth, a blue-gray
storm drives snow sideways across a dark, frozen plain. This is an imagined
scene based on the short story "First Law" by Isaac Asimov, first published in
Fantastic Universe, October 1956, and collected in The Rest of the Robots
(Doubleday, 1964) and The Complete Robot (Doubleday, 1982).</sub>

# XenBlocks Tree Miner Helper — Local GPU Setup

## Overview

XenBlocks Tree Miner Helper is a self-contained setup for building and running
[TreeMiner](https://github.com/TreeCityWes/tree_miner), a GPU miner for
[XenBlocks](https://xenblocks.io) on X1 Network, on an NVIDIA GPU under Linux.

XenBlocks is a proof-of-work protocol. The miner computes Argon2id hashes on
the GPU at a memory cost the XenBlocks server sets for the whole network, the
_difficulty_. A hash that contains `XEN11` is a block, credited to your wallet
address once the server accepts it. TreeMiner saves every find to a journal on
disk before sending it, so finds made while the server is down are kept and
sent when it comes back.

This repository holds three scripts, in `bin/end-user/`, which build the
miner, run it and keep it up to date; two more, in `bin/dev/`, which check
changes to this project; and their docs. The [User](#user) install puts
everything else the miner needs into this folder: the CUDA toolkit, vcpkg and
the libraries it builds, and TreeMiner's source. Git ignores all of it. Only
Ninja comes from Homebrew. The user install needs no `apt` or `sudo`, leaves
the NVIDIA driver alone, and changes no shell configuration; see
[Minimal System Footprint](docs/architecture.md#minimal-system-footprint).

## Table of Contents

- [Overview](#overview)
- [Prerequisites](#prerequisites)
- [Install](#install)
  - [User](#user)
  - [Developer](#developer)
- [Start Mining](#start-mining)
  - [Before the First Run](#before-the-first-run)
  - [What to Expect](#what-to-expect)
  - [Stopping](#stopping)
- [Optimize Mining](#optimize-mining)
  - [Choosing the Right Difficulty Level](#choosing-the-right-difficulty-level)
  - [Limiting GPU Usage](#limiting-gpu-usage)
- [Monitoring](#monitoring)
  - [The Console](#the-console)
  - [Published Stats Pages](#published-stats-pages)
- [Update](#update)
- [Uninstall](#uninstall)
- [Configure](#configure)
  - [Console Settings](#console-settings)
- [Test](#test)
- [Security and Privacy](#security-and-privacy)
- [Architecture and Engineering References](#architecture-and-engineering-references)
- [Road Map](#road-map)
- [License](#license)

---

## Prerequisites

These are for the [User](#user) install, which is all you need to mine.

- An NVIDIA GPU with a driver that supports CUDA 12.8 or newer. `nvidia-smi`
  shows the highest CUDA version a driver supports.
- 64-bit Linux with the system C++ compiler (`g++`), CMake 3.18 or newer, and
  the tools vcpkg expects: `git`, `curl`, `zip`, `unzip`, `tar` and
  `pkg-config`. OpenSSL's build also uses `perl` and `make`.
- [Homebrew](https://brew.sh/) at its default Linux location,
  `/home/linuxbrew/.linuxbrew`, for Ninja.
- About 11 GB of disk: 8.7 GB for the CUDA toolkit and 2 GB for vcpkg, plus
  about 5 GB more for the CUDA installer while it runs.
- An EVM wallet address, the kind that starts with `0x`, to credit. Only the
  public address: the miner never needs a private key or seed phrase.

---

## Install

The [User](#user) install builds the miner, and is all you need to mine. The
[Developer](#developer) install adds what this project's own checks need, for
changing the project; a user never needs it.

### User

**Step One** — Get this project, and run every later step from its folder:

```bash
git clone https://github.com/nottoseethesun/xenblocks-tree-miner-helper.git
cd xenblocks-tree-miner-helper
```

**Step Two** — Get TreeMiner's source:

```bash
git clone https://github.com/TreeCityWes/tree_miner.git
```

**Step Three** — Install Ninja:

```bash
brew install ninja
```

**Step Four** — Install the CUDA 12.8 toolkit into `cuda-12.8/`. Homebrew
has no CUDA, so this uses NVIDIA's installer, for the toolkit only and without
`sudo`. Check the download against NVIDIA's MD5 before running it:

```bash
curl -LO https://developer.download.nvidia.com/compute/cuda/12.8.1/local_installers/cuda_12.8.1_570.124.06_linux.run
md5sum cuda_12.8.1_570.124.06_linux.run   # must print e281945bf4ea42788db29457ebc1e6ae
sh cuda_12.8.1_570.124.06_linux.run --silent --toolkit --no-man-page --nox11 \
    --toolkitpath="$PWD/cuda-12.8"
rm cuda_12.8.1_570.124.06_linux.run
```

The installer also adds three Nsight launchers to your app menu, in
`~/.local/share/applications/`: `nsight.desktop`, `nsight-compute.desktop`
and `nsight-systems.desktop`. Delete them if you don't want them. Its attempts
to write system folders fail harmlessly without `sudo`; see
[CUDA 12.8 Toolkit](docs/engineering.md#cuda-128-toolkit).

**Step Five** — Install vcpkg, the C++ library manager, as a full clone:

```bash
git clone https://github.com/microsoft/vcpkg.git vcpkg
./vcpkg/bootstrap-vcpkg.sh -disableMetrics
```

**Step Six** — Build the miner and run its tests:

```bash
./bin/end-user/build-treeminer.sh
```

The first build also compiles TreeMiner's C++ libraries, which takes a few
minutes; later builds reuse them from `vcpkg-cache/`. The miner lands in
`tree_miner/build/bin/xenblocksMiner`. Why a script instead of the plain
`cmake` commands in TreeMiner's docs:
[A Brew-Free Build Environment](docs/engineering.md#a-brew-free-build-environment).

### Developer

For changing this project. The checks need only this project's folder, from
the user install's Step One: the rest of the user install is for mining, and
the startup test sets up its own copy in a container. That test needs
[LXD](https://canonical.com/lxd), which runs the container, and LXD, unlike
the user install, needs `sudo`.

LXD comes installed only on Ubuntu Server's cloud images. Elsewhere, Ubuntu
Desktop and Debian included, install it as below; LXD's
[install guide](https://canonical.com/lxd/docs/latest/installing/) covers
other systems, and what they need first, such as `snapd`. Debian's own `lxd`
package won't do: it is LXD 5.0, from before LXD could pass a GPU through to
a container by CDI. Where LXD is already installed and set up, skip to Step
Four. The steps follow LXD's
[first steps](https://canonical.com/lxd/docs/latest/tutorial/first_steps/).

**Step One** — Install LXD:

```bash
sudo snap install lxd
```

**Step Two** — Let your user run LXD, and start a shell in its group:

```bash
sudo usermod -aG lxd "$USER"
newgrp lxd
```

**Step Three** — Set LXD up with its defaults:

```bash
lxd init --minimal
```

**Step Four** — Run the checks; [Test](#test) says what each one covers:

```bash
./bin/dev/pre-merge-checks.sh
./bin/dev/test-startup-in-lxd.sh
```

The pre-merge checks run on x86-64 Linux and install nothing: their first run
downloads ShellCheck, actionlint, zizmor and secretlint into `.check-tools/`,
each checked against its SHA-256. The startup test's first run downloads the
5.1 GB CUDA installer into `.lxd-test-cache/` and sets up its container, which
takes a while and about 20 GB of disk; after that, a run takes under a minute.
LXD passes the GPU through with its own CDI support, which needs only the
NVIDIA driver.

---

## Start Mining

First check for a newer TreeMiner. The script lists what's new and offers to
update; see [Update](#update):

```bash
./bin/end-user/check-for-treeminer-updates.sh
```

Then start mining:

```bash
./bin/end-user/run-treeminer.sh 0xYourAddress --totalDevFee 50 --gpu-duty 90
```

> **Note:** `--totalDevFee` counts in thousandths, not percent, so `50` means
> 5% to the developer: 50 of every 1,000 GPU batches are mined for the
> developer address built into the miner. `10` would be 1%, and leaving the
> flag out keeps every batch for you. The miner confirms the setting at
> startup: `Devfee set at 50/1000.`

Then open the console at <http://127.0.0.1:42069>; see
[Monitoring](#monitoring).

- `--totalDevFee 50` is the 5% developer fee from the note above; where it
  goes is in [Developer Fee](docs/engineering.md#developer-fee).
- `--gpu-duty 90` keeps the GPU about 90% busy; see
  [Limiting GPU Usage](#limiting-gpu-usage). Leave it out for full speed.

Other miner flags go after the address too, for example `--display terminal`
for a full-screen terminal view. Every flag is in
[Miner Flags](docs/project-commands.md#miner-flags).

### Before the First Run

1. **Check that the XenBlocks server answers.**
   `curl -m 10 http://xenblocks.io/difficulty` should print a number, such as
   `{"difficulty":"10000"}`. The miner keeps the last difficulty it was given
   in `run/difficulty.cache` and starts from it after a restart, but the very
   first run has none yet. If the server doesn't answer then, the miner works
   at a fallback difficulty of 42,069 until it does, which costs extra work
   per hash whenever the live difficulty is lower.
2. **Use your address exactly as your wallet shows it, in mixed case.** The
   miner accepts only the EIP-55 checksummed form, and rejects the same
   address in all lowercase. Copy and paste it rather than typing it.
3. **Know that stats are shared.** The miner also sends a stats report every
   60 seconds to woodyminer.com, the stats service of Woody Miner, which
   TreeMiner is forked from. It carries your address, a machine id, your
   hashrate and GPU details. Add `--donotupload` to turn it off.

### What to Expect

Each hash uses as many KiB of memory as the difficulty, so a GPU's hashrate
falls in proportion as the difficulty rises. On average:

```text
XNM blocks per hour ≈ hashrate (H/s) × 3,600 ÷ 13.1 million
```

For example, an NVIDIA GeForce RTX 4050 Laptop GPU hashes at about 8,100 H/s
at difficulty 10,000, which works out to about 2.2 blocks an hour. To measure
your own GPU, see
[Checks and Diagnostics](docs/project-commands.md#checks-and-diagnostics).
How the server sets the difficulty, and what it means for your odds, is in
[Difficulty Mechanics](docs/architecture.md#difficulty-mechanics). If the GPU
also drives your display and the desktop stutters while mining, see
[Desktop Responsiveness](docs/engineering.md#desktop-responsiveness).

### Stopping

Press Ctrl+C in the miner's terminal. The miner stops cleanly. Finds the
server has not yet confirmed stay in `run/treeminer-journal.db` and go out on
the next run.

---

## Optimize Mining

### Choosing the Right Difficulty Level

Mine at the difficulty the server gives. That is TreeMiner's default, so add
no difficulty flags.

Two numbers go by the name difficulty. The server sets one for the whole
network: the lowest memory cost a find can be hashed at and still count. In
December 2026 it is 10,000. The other is the memory cost your miner hashes at,
which follows the server's number unless a flag sets it. Three facts make
following the server the best choice:

- **Every hash has the same odds of being a block,** whatever memory cost it
  is made at.
- **A higher memory cost makes each hash slower.** A cost 10% higher means
  about 9% fewer hashes, so about 9% fewer blocks.
- **A find counts only if its memory cost is at or above the server's
  difficulty when the find reaches the server.** Below it, the find waits,
  earning nothing. Above it, the find counts, but took longer to make. How the
  server can tell is in
  [When a Find Still Counts](docs/architecture.md#when-a-find-still-counts).

For example, an NVIDIA GeForce RTX 4050 Laptop GPU at full speed, with the
server at 10,000:

| Memory cost | Hashrate | XNM blocks an hour | Do the finds count? |
| --- | --- | --- | --- |
| 9,000 | about 9,000 H/s | about 2.5 | No: the server's floor is 10,000 |
| 10,000, the server's | about 8,100 H/s | about 2.2 | Yes, all of them |
| 11,000 | about 7,400 H/s | about 2.0 | Yes, and they would still count if the difficulty rose to 11,000 |

TreeMiner has two flags for hashing at another memory cost, both described in
[Headroom and Locking](docs/architecture.md#headroom-and-locking):

- `--lockMiningDiff N` hashes at `N`. Below the server's number it hashes
  faster, but its finds count only once the difficulty falls to `N`, so a lock
  below the floor of 10,000 never pays.
- `--difficultyMarginMode auto` hashes above the server's number while finds
  wait to be sent, so they still count if the difficulty climbs meanwhile. It
  costs nothing while the server is healthy.

Neither helps under the server's current rules. The difficulty sits at its
floor of 10,000, and it climbs only once the whole network finds more than 84
blocks a minute, about ten times its pace in December 2026, and then by at
most 1,000 every 50 minutes. Even then, TreeMiner keeps any find the
difficulty overtakes and sends it once the difficulty comes back down.

Look again only if `curl -s http://xenblocks.io/difficulty` starts showing
numbers above 10,000. If it does and the server has outages,
`--difficultyMarginMode auto` is the one to consider. Judge any change over
days, not hours: chance alone swings hourly results widely; see
[Luck](docs/architecture.md#luck). How the server sets the difficulty is in
[Difficulty Mechanics](docs/architecture.md#difficulty-mechanics).

### Limiting GPU Usage

TreeMiner has no usage limit of its own, so `run-treeminer.sh` adds one:
`--gpu-duty PERCENT` runs the miner for that share of every 10 seconds and
pauses it for the rest. `--gpu-duty 90` mines for 9 seconds and rests for 1,
which keeps the GPU about 90% busy and a little cooler, at about 10% less
hashing. `nvidia-smi dmon` shows the GPU's use every second.

The console and the miner's server traffic freeze during each pause. That does
no harm at 90%, but at low percentages the pauses last several seconds, and a
request to the server may time out and be tried again. Why the pauses are this
long, and why this setup doesn't use a power cap:
[Limiting GPU Usage](docs/engineering.md#limiting-gpu-usage).

---

## Monitoring

### The Console

While the miner runs, its console is at <http://127.0.0.1:42069>. It shows
the hashrate, the difficulty, the finds so far, the queue of finds waiting to
be sent, the XenBlocks server's state and each GPU's telemetry, all live. The
miner prints the console's address when it starts, and writes it to
`run/dashboard.url`.

The miner serves the console itself, so there is no separate server to manage:

- **Start it** by starting the miner, as under [Start Mining](#start-mining).
- **Stop it** by stopping the miner with Ctrl+C.
- **Check it** with `curl -s http://127.0.0.1:42069/healthz`, which prints
  `{"ok":true}` while the console is up.
- **Read it as JSON** at <http://127.0.0.1:42069/stats>. Every route is listed
  under [The Console](docs/architecture.md#the-console).

With `--gpu-duty` below 100, the console pauses along with the miner for part
of every 10 seconds. To change the console's address or port, see
[Console Settings](#console-settings) under Configure.

The miner's terminal is another view: `--display terminal` swaps its
scrolling log for a full-screen one, and `tail -F run/log0.txt run/log1.txt`
follows the log of key events, such as each find.

### Published Stats Pages

| Page | Run by | What it shows |
| --- | --- | --- |
| [HashHead](https://www.hashhead.io/) | TreeMiner's developer | TreeMiner's home page, with a TreeMiner console panel and a search box for the XenBlocks leaderboard. |
| [Woody Miner stats](https://woodyminer.com/stat/) | Woody Miner, which TreeMiner is forked from | The stats reports miners upload every 60 seconds. TreeMiner's docs point here to check a rig's status; your miner's reports go here unless you mine with `--donotupload`. |
| [XenBlocks Explorer](https://explorer.xenblocks.io/) | XenBlocks | The network's leaderboard and block search. |

---

## Update

Check for a newer TreeMiner with:

```bash
./bin/end-user/check-for-treeminer-updates.sh
```

It asks GitHub for TreeMiner's new commits and lists them. If there are any, it
asks `Update TreeMiner and build it now? [Y/n]`. Enter or `y` moves
`tree_miner/` to GitHub's version and runs
`./bin/end-user/build-treeminer.sh`; `n` changes nothing. If the miner was
built before the source's latest commit, as after an update whose build
failed, it offers the build alone.

Checking is safe while the miner runs, but the script asks only when no miner
is running: the build replaces the miner, and its tests need GPU memory a
running miner holds. To update, stop the miner with Ctrl+C, run the script,
then start the miner again.

To update by hand instead, stop the miner, then:

```bash
git -C tree_miner pull
./bin/end-user/build-treeminer.sh
```

If the build then stops with a vcpkg error about its baseline, the new
TreeMiner wants newer libraries than this copy of vcpkg knows about. Update
vcpkg and build again:

```bash
git -C vcpkg pull
./vcpkg/bootstrap-vcpkg.sh -disableMetrics
./bin/end-user/build-treeminer.sh
```

An update never touches `run/`, so the journal, the saved difficulty and any
settings carry over. If a build ever looks wrong, or this folder has been moved
or renamed, `./bin/end-user/build-treeminer.sh --fresh` starts again from an
empty build folder.

---

## Uninstall

**Step One** — With the miner running, check that no finds are waiting to be
sent: see
[Checking for Unsent Finds](docs/project-commands.md#checking-for-unsent-finds).
Deleting `run/` deletes any that are.

**Step Two** — Stop the miner with Ctrl+C.

**Step Three** — If you did the [Developer](#developer) install, delete the
startup test's container, which LXD keeps outside this folder:

```bash
./bin/dev/test-startup-in-lxd.sh --delete
```

LXD stays installed. If nothing else uses it, `sudo snap remove lxd` removes
it, with every container it holds.

**Step Four** — Delete this folder, and Ninja if nothing else uses it:

```bash
cd ..
rm -rf xenblocks-tree-miner-helper
brew uninstall ninja
```

The user install changes nothing else on the system, apart from what the
CUDA installer leaves behind: its log, `/tmp/cuda-installer.log`, and the
Nsight launchers described under [User](#user), if you kept them.

---

## Configure

`run-treeminer.sh` adds these settings unless you pass your own after the
address:

| Setting | Value | Why |
| --- | --- | --- |
| `--totalDevFee` | `0` | As in TreeMiner's README. The fee is in thousandths of GPU batches: `10` gives the developers 1%, and `50` gives them 5%. |
| `--journalPath` | `run/treeminer-journal.db` | One known place for the journal. |
| `--dashboard-bind` | `127.0.0.1` | Only the machine running the miner can open the console. The miner's own default, `0.0.0.0`, opens it to your network. |

It always runs the miner from `run/`, with `--execute`. Its own option,
`--gpu-duty`, defaults to 100, full speed; see
[Limiting GPU Usage](#limiting-gpu-usage). Everything else is the miner's own
default, including the stats upload described under
[Before the First Run](#before-the-first-run). The miner can also read
settings from `run/config.txt`; see
[The run Folder](docs/architecture.md#the-run-folder).

### Console Settings

Under `run-treeminer.sh` the console listens on `127.0.0.1:42069`. Two miner
flags change that; pass them after the address:

| Flag | Default | Effect |
| --- | --- | --- |
| `--dashboard-port N` | `42069` | The port the console listens on. Pick another if a different program already uses 42069. |
| `--dashboard-bind IP` | `127.0.0.1` from the script; `0.0.0.0` in the miner itself | The network address it listens on. `0.0.0.0` opens the console, which has no login, to every network the machine is on. |

To watch the console from another computer without opening it to the network,
tunnel over SSH from that computer, then open <http://127.0.0.1:42069> there:

```bash
ssh -L 42069:127.0.0.1:42069 <miner host>
```

---

## Test

`./bin/end-user/build-treeminer.sh` runs TreeMiner's test suites after every
build. To check the GPU without mining (that its hashes match the CPU's, and
how fast it is), see
[Checks and Diagnostics](docs/project-commands.md#checks-and-diagnostics).

Two more checks, in `bin/dev/`, are for changes to this project, and need
the [Developer](#developer) install:

- `./bin/dev/pre-merge-checks.sh` runs ShellCheck on the shell scripts,
  actionlint and zizmor on the GitHub workflows, and secretlint's secret scan
  on every text file. GitHub runs it on every pull request and every push to
  `main`, and a pull request can merge only once it passes.
- `./bin/dev/test-startup-in-lxd.sh` follows the [User](#user) install on a
  fresh Ubuntu 24.04 in an LXD container with this computer's GPU. Then it
  starts the miner, and checks its log, its console and the network traffic
  it sends. After the first run, which installs everything, it takes under a
  minute. By default the miner runs at a 100% developer fee, so every find is
  credited to the developer address built into the miner
  ([Developer Fee](docs/engineering.md#developer-fee)). To test your own
  address and fee, give them as you would to the run script:

  ```bash
  ./bin/dev/test-startup-in-lxd.sh 0xYourAddress --totalDevFee 50
  ```

Details: [Validating a Build](docs/engineering.md#validating-a-build).

---

## Security and Privacy

- **Public address only.** The miner needs your wallet's public address and
  nothing else. Never give it, or anyone, a private key or seed phrase.
- **Console on the local machine only.** The console has no login, so
  `run-treeminer.sh` keeps it on `127.0.0.1`.
- **What leaves the machine.** Difficulty checks and finds go to the XenBlocks
  server, over plain HTTP as its API requires. The server credits a find to
  whichever account sends it first, so anyone who can read that traffic could
  claim a find by sending it ahead of you. A stats report goes to
  woodyminer.com every 60 seconds unless you pass `--donotupload`. Details:
  [What Leaves the Machine](docs/architecture.md#what-leaves-the-machine).
- **TreeMiner's service installer is not part of this setup.** The installer
  in `tree_miner/treeminer/deploy/` needs `sudo` and disables unrelated
  services, and its unit file runs the developer's own paths and wallet
  address. See the [Road Map](#road-map).

---

## Architecture and Engineering References

**For how the pieces fit** — the minimal-footprint principle, the toolchain
that builds the miner, the running miner with its journal and console, the
servers it talks to, and how the difficulty works — see
**[`docs/architecture.md`](docs/architecture.md)**.

**For engineering details** — how each component is installed and why, the
decisions behind the build, how to validate a build, and troubleshooting —
see **[`docs/engineering.md`](docs/engineering.md)**.

**For every command** — the three scripts, the miner's flags, the checks, the
hash tools and the developer commands — see
**[`docs/project-commands.md`](docs/project-commands.md)**.

TreeMiner's own documentation is in `tree_miner/`: its
[README](tree_miner/README.md), its design authority
[`PLAN.md`](tree_miner/treeminer/PLAN.md), and its
[CUDA tuning guide](tree_miner/treeminer/docs/CUDA_TUNING.md).

---

## Road Map

Ideas only; none of them is done.

| Item | Description |
| --- | --- |
| Restart after a crash | `run-treeminer.sh` runs the miner with `--execute`, as TreeMiner's README does, so nothing restarts it after a crash. Without `--execute` the program supervises itself and restarts the miner after an abnormal exit. A systemd user service could do the same and also start the miner at login, without `sudo`. TreeMiner's own `deploy/install-treeminer-service.sh` is not a fit: it needs `sudo`, disables other services (ComfyUI and Ollama among them), and its `treeminer.service` names the developer's user, paths and wallet address. |
| Desktop responsiveness | Measure whether a smaller `--batchSize` keeps the desktop smooth while mining, and what it costs in hashrate. |

---

## License

Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE) for the
full text.

The software the install steps fetch keeps its own license, and none of it is
part of this repository:

- TreeMiner: MIT, in `tree_miner/LICENSE`.
- vcpkg: MIT, in `vcpkg/LICENSE.txt`.
- The CUDA toolkit: NVIDIA's license, in `cuda-12.8/EULA.txt`.
