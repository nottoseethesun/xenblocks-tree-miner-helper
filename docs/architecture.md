# XenBlocks Tree Miner Helper — System Architecture

XenBlocks Tree Miner Helper has two halves: a **build toolchain**, kept in this
folder, that turns TreeMiner's source into one self-contained program, and the
**running miner**, which hashes on the GPU, saves what it finds to a journal on
disk, serves a console on the local machine, and reports finds to the
XenBlocks server.

Two companion references sit alongside this one:

- [`docs/engineering.md`](engineering.md): how each component is installed
  and why, the decisions behind the build, and how to validate a build.
- [`docs/project-commands.md`](project-commands.md): every command and its
  flags.

TreeMiner's internals, such as the journal's states, the circuit breaker and
the CUDA kernels, are documented in `tree_miner/` itself. This file covers how
the pieces fit together in this setup.

---

## Table of Contents

- [Minimal System Footprint](#minimal-system-footprint)
- [The Two Halves](#the-two-halves)
  - [Build Time: The Toolchain](#build-time-the-toolchain)
  - [Run Time: The Miner](#run-time-the-miner)
- [Folder Layout](#folder-layout)
- [Data Flow](#data-flow)
  - [Difficulty Updates](#difficulty-updates)
  - [A Find, From GPU to Server](#a-find-from-gpu-to-server)
  - [What Leaves the Machine](#what-leaves-the-machine)
- [Difficulty Mechanics](#difficulty-mechanics)
  - [Blocks Are Patterns in Random Hashes](#blocks-are-patterns-in-random-hashes)
  - [What Difficulty Changes](#what-difficulty-changes)
  - [How the Server Sets It](#how-the-server-sets-it)
  - [Your Share of the Network](#your-share-of-the-network)
  - [What a Block Pays](#what-a-block-pays)
  - [Luck](#luck)
  - [When a Find Still Counts](#when-a-find-still-counts)
  - [Headroom and Locking](#headroom-and-locking)
- [The run Folder](#the-run-folder)
- [The Console](#the-console)
- [Process Model](#process-model)
- [Security Model](#security-model)
- [Technology Choices](#technology-choices)

---

## Minimal System Footprint

One principle shapes the whole setup: change the operating system as little
as possible. Wherever there is a choice, it installs what it needs as the
current user, inside this folder, rather than system-wide. Every system-level
install is a chance to conflict with the operating system's own packages, to
break on an operating-system upgrade, or to be hard to remove cleanly. An
install the user owns avoids all three, needs no `sudo`, and goes away with
the folder.

| Need | What the setup does | The system-level route it avoids |
| --- | --- | --- |
| CUDA compiler | installs NVIDIA's toolkit, without its driver, into `cuda-12.8/` | `apt` packages, or the installer's default `/usr/local/cuda`, which needs `sudo` |
| C++ libraries | builds them with vcpkg in `vcpkg/` | development packages in `/usr/include` and `/usr/lib` |
| Linking | links those libraries statically, so the program depends only on the C library and the NVIDIA driver | shared libraries, such as `libssl.so`, that an operating-system upgrade can change underneath it |
| Ninja | installs it with Homebrew, a package manager kept apart from the system's own | `apt install ninja-build` |
| Building | runs with only the system's tools on `PATH`, so nothing from Homebrew leaks into the program | — |
| Limiting the GPU | pauses and resumes the miner from user space with `--gpu-duty` | a power cap set with `sudo nvidia-smi` |
| Running | runs as an ordinary program of the user, writing only to `run/`, with its console on `127.0.0.1` | a system service, like the one TreeMiner's own `deploy/` installer sets up with `sudo` |

What the setup takes from the system, it uses as it is: the NVIDIA driver,
the compiler, CMake and the basic command-line tools. It never upgrades,
replaces or reconfigures them. Its only traces outside this folder are Ninja
in Homebrew, plus what the CUDA installer leaves in user space: three app-menu
launchers in `~/.local/share/applications/` and a log in `/tmp`.

The cost is space: the CUDA toolkit lives in this folder, about 8.7 GB,
rather than being shared by the whole system.

All of this is the user install. The README's
[Developer](../README.md#developer) install, needed only to change this
project, adds LXD for the startup test: a system service, installed with
`sudo`, whose container lives outside this folder.

---

## The Two Halves

### Build Time: The Toolchain

`build-treeminer.sh` runs CMake in a clean environment with only the system's
programs on `PATH`, and calls Ninja from Homebrew by its full path:

```text
build-treeminer.sh              clean environment: PATH=/usr/local/bin:/usr/bin:/bin
└── cmake (system)              generator: Ninja (Homebrew)
    ├── vcpkg (vcpkg/)          builds the C++ libraries once, as static archives,
    │                           and keeps them in vcpkg-cache/
    ├── g++ (system)            compiles the C++ code
    └── nvcc 12.8 (cuda-12.8/)  compiles the GPU code, for the local GPU only
            │
            ▼
    tree_miner/build/bin/xenblocksMiner     one self-contained program
```

CTest then runs TreeMiner's test suites against the build.

The program carries the CUDA runtime, the C++ standard library and every
vcpkg library inside it. At run time it needs only the system C library and
the NVIDIA driver, so `cuda-12.8/` and `vcpkg/` matter only for building.

### Run Time: The Miner

```text
run-treeminer.sh 0xYourAddress [--gpu-duty PERCENT]
└── xenblocksMiner --execute ...        working folder: run/
    ├── GPU                             CUDA kernels; NVML for telemetry
    ├── journal                         run/treeminer-journal.db (SQLite)
    ├── console                         http://127.0.0.1:42069
    ├── XenBlocks server                http://xenblocks.io
    │   ├── GET  /difficulty            every 10 seconds
    │   ├── POST /verify                each find
    │   └── GET  /get_block?key=...     confirms the server stored a find
    └── stats service                   https://woodyminer.com/api/stat/upload
                                        every 60 seconds, unless --donotupload
```

The script adds its defaults, moves into `run/`, and replaces itself with the
miner (`exec`), so Ctrl+C reaches the miner directly. With `--gpu-duty` below
100, it stays as the miner's parent instead and pauses it for part of every 10
seconds; see [Process Model](#process-model). Inside the miner, separate
threads hash on the GPU, poll the difficulty, send finds from the journal to
the server, upload stats and serve the console.

---

## Folder Layout

```text
xenblocks-tree-miner-helper/
├── README.md               ← start here
├── docs/                   ← architecture, engineering, project commands,
│                             tests and checks
├── bin/
│   ├── end-user/           ← for mining
│   │   ├── build-treeminer.sh              ← builds and tests the miner
│   │   ├── run-treeminer.sh                ← starts the miner from run/
│   │   └── check-for-treeminer-updates.sh  ← checks GitHub for updates
│   └── dev/                ← for changes to this project
│       ├── pre-merge-checks.sh             ← lint and secret scan
│       └── test-startup-in-lxd.sh          ← install and startup test in LXD
├── assets/images/          ← the README's banner and social preview image
├── .github/workflows/      ← runs the pre-merge checks on GitHub
├── .secretlintrc.json      ← the secret scan's rules
├── LICENSE                 ← Apache License 2.0
├── .gitignore              ← keeps everything below out of Git
├── cuda-12.8/              ← NVIDIA CUDA 12.8.1 toolkit only (about 8.7 GB)
├── vcpkg/                  ← C++ library manager, full git clone (about 2 GB)
├── vcpkg-cache/            ← built libraries, reused by rebuilds (about 60 MB)
├── tree_miner/             ← TreeMiner source, a git clone
│   ├── treeminer/          ← the miner's code, tests and CMake project
│   └── build/              ← build output, ignored by git (about 60 MB)
│       └── bin/
│           └── xenblocksMiner   ← the miner
├── run/                    ← the miner's state, created on the first run
├── .check-tools/           ← the pre-merge checks' pinned programs
└── .lxd-test-cache/        ← the LXD test's CUDA installer and last results
```

The files and folders from `README.md` to `.gitignore` make up this
repository. The folders below them are installed or created by the setup, or
by the developer scripts in `bin/dev/`, and `.gitignore` keeps them out of
Git. Everything under `tree_miner/` is TreeMiner's own; the setup never
modifies it, so `git -C tree_miner status` stays clean.

---

## Data Flow

### Difficulty Updates

The miner asks the server for the difficulty every 10 seconds and rebuilds its
GPU batches when it changes. What the difficulty is, and how the server sets
it, is in [Difficulty Mechanics](#difficulty-mechanics).

At startup the miner takes the difficulty from `run/difficulty.cache`, the
last value the server gave, then asks the server at once. With no cache, as on
the very first run, it starts at 42,069 and stays there until the server
answers. Whenever the live difficulty is lower, that fallback costs extra work
per hash for as long as the server stays silent: about four times as much at
a live difficulty of 10,000.

### A Find, From GPU to Server

1. **Found.** A GPU batch produces a hash containing a block pattern: `XEN11`
   (an XNM block, and a super block if its hash also has 50 or more capital
   letters) or `XUNI` and a digit (a XUNI block, valid only from :55 to :05
   around each hour).
2. **Journaled.** Before anything is sent, the find is written to the SQLite
   journal (WAL mode, `synchronous=FULL`) with the exact parameters it was
   hashed with. The log records it like this:
   `found id=1 source=GPU kind=XEN11 mined_m=1100 journaled`.
3. **Submitted.** A dedicated thread sends finds from the journal to
   `POST /verify`, through a circuit breaker and a scheduler that paces the
   requests and backs off after errors.
4. **Confirmed.** A 200 from `/verify` marks the find accepted but
   unconfirmed. It counts as done only once `GET /get_block` returns the
   stored record. If the server says it has no such record, the find is sent
   again.
5. **Waiting.** While the server is down, the circuit breaker stays open and
   finds wait in the journal. Sending resumes when the server answers, even
   after a restart, since the journal is on disk. Finds the server would turn
   away for now, such as a XUNI outside its window or a find the difficulty
   has overtaken ([When a Find Still Counts](#when-a-find-still-counts)), are
   parked and become eligible again by themselves when conditions change.

### What Leaves the Machine

| Request | When | What it carries |
| --- | --- | --- |
| `GET http://xenblocks.io/difficulty` | every 10 seconds | nothing |
| `POST http://xenblocks.io/verify` | each find | the hash, its key, your address, attempts, hashrate and a machine id |
| `GET http://xenblocks.io/get_block?key=...` | after the server accepts a find | the find's key |
| `POST https://woodyminer.com/api/stat/upload` | every 60 seconds, unless `--donotupload` | your address, a machine id, the optional `--customName`, difficulty, uptime, block counts, hashrate and power, and each GPU's name, memory, utilization, power and hashrate |

Nothing else goes out. TreeMiner's GPU-info reporter (`uploadGpuInfos`)
assembles a report but sends nothing, the MQTT platform mode stays off unless
started with `--platform-mode`, and the older proof-of-work sender
(`PowSubmitter`) is never called. The console only answers requests. The LXD
startup test checks a freshly installed miner's traffic against this table;
see [The LXD Startup Test](test-and-checks-details.md#the-lxd-startup-test).

The XenBlocks API is plain HTTP, so its requests can be read anywhere along
the network path. They carry no secrets, but a find is worth taking on the
way. The server credits a find to the account named in the first request that
brings it, and never checks that account against the address in the find's
salt, so anyone who can read the traffic could send your find first under
their own address.

---

## Difficulty Mechanics

Difficulty sets how much work each hash costs, not how likely a hash is to
win. The XenBlocks server raises and lowers it to hold the whole network near
a fixed pace of blocks per minute, but never below a floor of 10,000. Above
the floor, the difficulty is a gauge of the network's total mining power, and
each miner earns roughly its share of that power. At the floor, where it has
been since at least October 2026, a miner's blocks depend only on its own
hashrate. Nothing in the rules depends on the date: the difficulty follows the
network alone.

The server-side rules below come from XenBlocks' open-source server code,
`jacklevin74/xenminer` at commit `32a97c7` (November 2026). Its commit
`bc80853`, "Sync node0 live", made the repository match the code the live
server runs. TreeMiner's research notes,
`tree_miner/docs/01-xenminer-reference.md`, trace the earlier commit `779aa37`
line by line; where the two differ, this section says so. The block rules
match TreeMiner's own code. The reward schedule comes from the server's
`make_cache.py`; XenBlocks' docs, summarized in
`tree_miner/docs/04-official-docs-ecosystem.md`, describe the same halvings as
yearly. The example measurements come from an NVIDIA GeForce RTX 4050 Laptop
GPU (6 GB), and the network's pace from the live server in December 2026.

### Blocks Are Patterns in Random Hashes

Each attempt hashes a random key with Argon2id, using your wallet address as
the salt. The salt doesn't tie a find to your address, though: the server
checks only that it looks like an address, and credits the account the
request names ([What Leaves the Machine](#what-leaves-the-machine)). Time cost
and parallelism are fixed at 1; only the memory cost changes. The 64-byte
result is written as 86 base64 characters, and a block is a pattern in them:

| Block | Rule | Odds |
| --- | --- | --- |
| XNM | `XEN11` anywhere in the hash | about 1 in 13.1 million hashes |
| Super block (X.BLK) | an XNM block whose hash also has 50 or more capital letters | about 1 in 850 XNM blocks |
| XUNI | `XUNI` followed by a digit | about 1 in 1.3 million hashes, but it counts only if it reaches the server between :55 and :05 around the hour, by the server's clock |

The odds follow from the characters being random. Each of the 82 places where
a five-character pattern can start spells `XEN11` with a chance of one in 64⁵,
about 1.07 billion. None of the odds depend on the difficulty. The server
credits super blocks later, in a periodic sweep of the blocks it has stored.

### What Difficulty Changes

The difficulty is the Argon2id memory cost `m`, in KiB: each hash must work
through `m` KiB of memory, so 10,000 means about 10 MB per hash. A GPU moves
memory at a roughly fixed rate, so its hashrate × difficulty stays nearly
constant, about 80 million on the example GPU, and fewer hashes fit in its
memory at once:

| Difficulty | Batch | Example hashrate | XNM blocks per hour | Average wait |
| --- | --- | --- | --- | --- |
| 1,100 | 3,246 | 72,460 H/s | about 20 | 3 minutes |
| 10,000 | 349 | 8,136 H/s | about 2.2 | 27 minutes |

A rule of thumb for any miner:

```text
XNM blocks per hour ≈ hashrate (H/s) × 3,600 ÷ 13.1 million
```

### How the Server Sets It

```text
every 60 s      measure the network's pace: blocks per minute over its last 300 blocks
every 3,000 s   compare that pace with the target of 70 blocks a minute
(50 minutes)      faster than 84 a minute     →  difficulty + 1,000
                  slower than 61 a minute
                  (56 from :55 to :05)        →  difficulty − 2,000
                  otherwise                   →  no change
                the difficulty never goes below 10,000
```

Miners read the result from `GET /difficulty`; TreeMiner asks every 10
seconds ([Difficulty Updates](#difficulty-updates)). The steps are lopsided:
every 50 minutes the difficulty can climb at most 1,000 but can fall 2,000.
The research notes trace commit `779aa37`, from March 2026, which compared
every 300 seconds and let the difficulty fall as low as 100; the live server
moved to the rules above sometime before November 2026.

The pace is measured from when blocks reach the server, so a burst of queued
finds arriving at once reads as a fast network. If the server compares while
the burst lasts, the difficulty goes up a step. TreeMiner's research notes give
this as one reason to pace the sending of queued finds.

### Your Share of the Network

Above the floor, the server holds the pace near 70 blocks a minute, so the
whole network finds about 4,200 XNM blocks an hour at any difficulty. The
difficulty settles wherever the network's total hashing just keeps that pace,
so it rises and falls with the network's total mining power. Mining power here
is hashrate × difficulty, the memory a miner works through each second, which
stays about the same for a given GPU at any difficulty. A miner's expected
blocks are its share of that power:

```text
your blocks per hour ≈ 4,200 × your mining power ÷ the network's mining power
```

At the floor, the server can't lower the difficulty to speed the network up,
so the pace falls short of the target instead, and a miner's blocks no longer
depend on anyone else's. In December 2026 the network found 8 to 9 blocks a
minute, about 500 an hour, at the floor of 10,000. The example GPU's 2.2
blocks an hour there come from its own hashrate alone and are about 1 in 230
of the network's blocks, so the network was doing the work of roughly 230 such
GPUs. The difficulty leaves the floor only once the network finds more than
84 blocks a minute, about ten times as many.

For a given GPU a lower difficulty is always better: it means less
competition, not easier blocks.

### What a Block Pays

A block's reward depends on its number, not on the difficulty or the date. An
XNM block paid 10 XNM in the first epoch, and the reward halves each epoch. The
server's `make_cache.py` starts epoch 2 after block 29,818,420 and epoch 3 at
block 63,158,400, so an XNM block pays 2.5 XNM in December 2026, and no later
epoch is coded yet. XenBlocks' docs call the halvings yearly because an epoch
takes about a year at 70 blocks a minute; a slower network takes longer to
fill one. A super block also pays 1 X.BLK, and a XUNI block pays 1 XUNI;
neither halves.

### Luck

Finds arrive at random and independently of each other, so short-run results
swing widely around the averages. For a miner averaging 2.2 blocks an hour,
like the example GPU at difficulty 10,000:

| Period | Average | What chance alone does |
| --- | --- | --- |
| an hour | 2.2 blocks | no block in about 1 hour in 9; five or more in about 1 hour in 13 |
| a day | 54 blocks | most days land between about 40 and 68 |

A good or bad streak says nothing about the miner or the difficulty. Only
longer averages compare fairly with the rules of thumb above.

### When a Find Still Counts

On `POST /verify` the server applies one difficulty rule: the memory cost
written into the hash, the `m=` in `$argon2id$v=19$m=10000,t=1,p=1$...`, must
be at or above the current difficulty. Otherwise it answers 401, "Hash does
not contain 'm=…'". The server can trust the `m=`: it reruns Argon2id on the
find's key with the parameters written in the hash, and rejects the find if
the result differs. Argon2 feeds the memory cost into its very first step, so
a hash made at any other memory cost never matches. A find carries no time,
so the server checks no timestamps and compares with the difficulty when the
find arrives. So:

- A find stays valid, however long it waits, until the difficulty climbs above
  the memory cost it was hashed at, and it becomes valid again if the
  difficulty falls back.
- A hash made at a higher memory cost than needed is always accepted; it only
  took longer to make.
- XUNI is the exception to "however long": the server applies the :55–:05
  window by its own clock when the find arrives.

TreeMiner's journal follows this rule. A find the difficulty has overtaken is
parked, not dropped, and goes back in line once the difficulty falls to its
memory cost. Finds already known to be below the difficulty are parked without
being sent.

### Headroom and Locking

Three TreeMiner settings mine at a memory cost other than the live difficulty:

| Setting | What it does | Trade-off |
| --- | --- | --- |
| `--difficultyMarginMode fixed` | Mines `--difficultyMargin` KiB (default 1,000) above the live difficulty. | Finds survive a climb while they wait, and every hash costs a little more. Each 1,000 KiB of headroom covers at least 50 minutes of the fastest climb. |
| `--difficultyMarginMode auto` | Adds no headroom while the server is healthy. While the server is unreachable or finds are queued, it ramps the headroom up in steps of `--difficultyMargin` KiB, to at most `--difficultyMarginMax` (default 5,000). | Pays for headroom only while finds may have to wait. |
| `--lockMiningDiff N` | Mines every hash at memory cost `N`, ignoring any margin. `--lockLiveLanes K` keeps `K` CUDA streams per GPU on the live difficulty; `--cudaStreams 2 --lockLiveLanes 1`, for example, hedges by keeping one of a GPU's two streams there. | While the network is above `N`, it hashes faster than miners on the live difficulty, but its finds park until the difficulty falls to `N`. While the network is below `N`, it hashes slower, and its finds count at once. A bet on where the difficulty will go, and a sure loss below the server's floor of 10,000. |

All three are off by default, and `run-treeminer.sh` sets none of them. While
the difficulty sits at its floor, none of them helps: it can't fall to a lower
lock, and it climbs only if the network grows about tenfold. The README's
[Choosing the Right Difficulty Level](../README.md#choosing-the-right-difficulty-level)
recommends the default.

---

## The run Folder

The miner reads and writes its state in its working folder, which
`run-treeminer.sh` always sets to `run/`:

| File | Written by | Holds |
| --- | --- | --- |
| `treeminer-journal.db` | the journal | every find and its state; `-wal` and `-shm` files sit beside it while the miner runs |
| `difficulty.cache` | the difficulty poller | the last difficulty the server gave, used at the next start |
| `log0.txt`, `log1.txt` | the file logger | key events, such as each find; two files of up to 1 MB, used in turn |
| `dashboard.url` | the console | the console's address |
| `config.txt` | you, or `--saveConfig` | optional settings, such as the address, the developer fee and the difficulty margin |

Keep `treeminer-journal.db` while it holds finds the server hasn't confirmed:
deleting it deletes them.

---

## The Console

TreeMiner's HashHead console is served by the miner itself, through the Crow
web server built into it. Every route is read-only:

| Route | Returns |
| --- | --- |
| `/` | the console page |
| `/healthz` | `{"ok":true}` while the miner runs |
| `/stats` | live JSON: hashrate, difficulty, server state, journal counts and finds waiting to be sent |
| `/api/v1/status` | the same snapshot as `/stats` |
| `/api/rig` | the data behind the console page |
| `/platform/status` | the platform mode's status |

Under `run-treeminer.sh` it listens on `127.0.0.1:42069`. It has no login, so
anyone who can reach the port can read it.

---

## Process Model

`--execute` makes the program run the miner itself. Without it, the program is
a supervisor: it starts a copy of itself with `--execute`, waits, and starts
it again whenever it ends abnormally, stopping once it exits cleanly.
`run-treeminer.sh` passes `--execute`, as TreeMiner's README does, so a crash
ends the run.

Ctrl+C (SIGINT) or SIGTERM sets a stop flag. The miner winds down its threads,
closes the journal and exits; finds still waiting stay in the journal for the
next run.

With `--gpu-duty` below 100, `run-treeminer.sh` doesn't replace itself.
It starts the miner in the background, pauses it with `SIGSTOP` for the rest of
every 10-second period, and resumes it with `SIGCONT`. On Ctrl+C or SIGTERM it
resumes the miner, passes the stop on as SIGTERM, waits for the miner to
finish, and returns its exit status, so the miner is never left paused. A
program in the background can't read the keyboard, so `--display prompt`
doesn't work in this mode.

Before mining, the miner runs a CPU/CUDA self-test: it hashes the same input
on both and refuses to mine if the results differ, so a miscompiled GPU kernel
can't produce finds the server would reject.

---

## Security Model

- **No secrets.** The miner holds only the public wallet address. There is no
  private key, seed phrase or wallet file anywhere in this setup.
- **Secret scan.** secretlint, with its recommended rules, scans every text
  file in the repository for secrets such as access tokens, API keys and
  private keys. It is one of the pre-merge checks, which run locally with
  `./bin/dev/pre-merge-checks.sh` and on GitHub for every pull request and
  every push to `main`, so a secret is caught before it merges; see
  [Pre-Merge Checks](test-and-checks-details.md#pre-merge-checks).
- **Console on the local machine.** The script binds the console to
  `127.0.0.1`. The miner's default, `0.0.0.0`, would open it to every network
  the machine is on. To view it from another computer, tunnel over SSH
  instead: `ssh -L 42069:127.0.0.1:42069 <miner host>`.
- **Outbound traffic** is listed under
  [What Leaves the Machine](#what-leaves-the-machine).
- **Build inputs.** The CUDA installer is checked against NVIDIA's published
  MD5 before it runs. vcpkg builds every library from source, at the versions
  TreeMiner pins. The setup never modifies TreeMiner's source.
- **No stray libraries.** The program links only the system C library family
  and the NVIDIA driver's NVML library, and has no RPATH, so it never looks in
  Homebrew or this folder for libraries.
- **No system changes.** Nothing runs with `sudo`; see
  [Minimal System Footprint](#minimal-system-footprint).

---

## Technology Choices

- **CUDA 12.8, toolkit only.** TreeMiner's build instructions use it, and it
  runs on any driver that supports CUDA 12.8. The driver itself stays the
  system's.
- **Static linking.** TreeMiner's `x64-linux-static` vcpkg triplet and its
  static C++ runtime make one program with no library dependencies of its
  own.
- **System compilers, Homebrew Ninja.** GCC and CMake come from the system;
  Ninja, which many systems lack, comes from Homebrew.
- **vcpkg in manifest mode.** TreeMiner's `vcpkg.json` names the libraries
  and its `vcpkg-configuration.json` pins their versions. A binary cache in
  `vcpkg-cache/` makes rebuilds fast.
- **SQLite for the journal**, in WAL mode with full sync, so a find survives a
  crash or a power cut once it is journaled.
- **A web server built in.** The console is served by Crow inside the miner,
  so there is nothing else to run.
- **A GPU limit in user space.** `--gpu-duty` pauses and resumes the miner
  rather than capping the GPU's power, which would need `sudo`.
