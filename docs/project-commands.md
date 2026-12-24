# XenBlocks Tree Miner Helper — Project Commands

Every command this setup uses, what it does, and what to type. Paths are
relative to the project's top folder, the one that holds `README.md` and
`bin/`; run the commands from there.

Companion to [`docs/engineering.md`](engineering.md), which covers how the
setup is built and why. This file covers how to drive it.

---

## Table of Contents

- [Passing Flags](#passing-flags)
- [Getting Help on Any Command](#getting-help-on-any-command)
- [Lifecycle Commands](#lifecycle-commands)
- [Build Commands](#build-commands)
- [Miner Flags](#miner-flags)
- [Checks and Diagnostics](#checks-and-diagnostics)
- [Hash Tools](#hash-tools)
- [Maintenance](#maintenance)
- [Developer Commands](#developer-commands)
- [Command Notes](#command-notes)
  - [Test Mode in a Scratch Folder](#test-mode-in-a-scratch-folder)
  - [Comparing CPU and GPU Hashes](#comparing-cpu-and-gpu-hashes)
  - [Checking for Unsent Finds](#checking-for-unsent-finds)
  - [Reading the Logs](#reading-the-logs)
- [See Also](#see-also)

---

## Passing Flags

`run-treeminer.sh` takes the wallet address first. After it, `--gpu-duty` is
the script's own option and never reaches the miner; every other flag goes to
the miner unchanged:

```bash
./bin/end-user/run-treeminer.sh 0xYourAddress --totalDevFee 50 --gpu-duty 90 --display terminal
```

If you pass `--totalDevFee`, `--journalPath` or `--dashboard-bind` yourself,
the script drops its own default for that flag. Both `--flag value` and
`--flag=value` work.

---

## Getting Help on Any Command

| Command | Prints |
| --- | --- |
| `./bin/end-user/run-treeminer.sh --help` | the script's usage line |
| `./bin/end-user/build-treeminer.sh --help` | the script's flags |
| `./bin/end-user/check-for-treeminer-updates.sh --help` | the script's usage |
| `./bin/dev/pre-merge-checks.sh --help` | the script's usage |
| `./bin/dev/test-startup-in-lxd.sh --help` | the script's flags and exit statuses |
| `tree_miner/build/bin/xenblocksMiner --help` | every miner flag, including the experimental and platform-mode ones not listed below |
| `tree_miner/build/bin/xenblocksMiner hash-help` | the hash tools and their flags |

None of them starts mining.

---

## Lifecycle Commands

| Command | Flags | Description | Example |
| --- | --- | --- | --- |
| `./bin/end-user/run-treeminer.sh` | the address (required, first); `--gpu-duty PERCENT`; then any [miner flag](#miner-flags); `--help`/`-h` | Mine. Moves into `run/` and runs the miner with `--execute`, adding `--totalDevFee 0`, `--journalPath run/treeminer-journal.db` and `--dashboard-bind 127.0.0.1` unless you pass your own. `--gpu-duty` below 100 pauses the miner for the rest of every 10 seconds; see [Limiting GPU Usage](engineering.md#limiting-gpu-usage). The console is at <http://127.0.0.1:42069>. | `./bin/end-user/run-treeminer.sh 0xYourAddress --totalDevFee 50 --gpu-duty 90` · `./bin/end-user/run-treeminer.sh 0xYourAddress` · `./bin/end-user/run-treeminer.sh 0xYourAddress --donotupload` |
| Ctrl+C | — | Stop. The miner winds down cleanly; finds the server hasn't confirmed stay in the journal and go out on the next run. | — |

---

## Build Commands

| Command | Flags | Description | Example |
| --- | --- | --- | --- |
| `./bin/end-user/build-treeminer.sh` | `--fresh`, `--skip-tests`, `--help`/`-h` | Configure with CMake, build with Ninja, then run TreeMiner's test suites, all in a brew-free environment. `--fresh` deletes `tree_miner/build/` first, which is needed after this folder moves; the libraries come back from `vcpkg-cache/`. `--skip-tests` builds only. Stop the miner first. | `./bin/end-user/build-treeminer.sh` · `./bin/end-user/build-treeminer.sh --fresh` · `./bin/end-user/build-treeminer.sh --skip-tests` |

---

## Miner Flags

The ones worth knowing, from `xenblocksMiner --help`. Pass them to
`run-treeminer.sh` after the address.

| Flag | What it does | Default | Set by `run-treeminer.sh` |
| --- | --- | --- | --- |
| `--minerAddr ADDRESS` | The wallet address to credit; EIP-55 mixed case only. | from `config.txt`; asked for on a first run | the first argument |
| `--totalDevFee N` | The developer fee, in thousandths of GPU batches, 0–1000: `10` is 1%, `50` is 5%. | from `config.txt`; asked for on a first run | `0` |
| `--ecoDevAddr ADDRESS` | An address to receive half the developer fee. | none | — |
| `--journalPath FILE` | The find journal. | `treeminer-journal.db` in the working folder | `run/treeminer-journal.db` |
| `--dashboard-bind IP` | The console's listen address. | `0.0.0.0`, every network | `127.0.0.1` |
| `--dashboard-port N` | The console's port. | `42069` | — |
| `--display MODE` | `logs` (scrolling lines), `terminal` (full-screen view) or `prompt` (ask at start; not with `--gpu-duty` below 100). | `logs` | — |
| `--donotupload` | Don't send stats to woodyminer.com. | stats sent every 60 seconds | — |
| `--device LIST` | Which GPUs to use, by index, for example `--device=0`. | all | — |
| `--batchSize N` | Caps the GPU batch size, to use less GPU memory. | sized automatically | — |
| `--cudaStreams N` | CUDA work streams per GPU, 1 or 2. | `1` | — |
| `--cpuWorkers N` | CPU mining workers beside the GPU. | `0` | — |
| `--cpuMaxDifficulty N` | CPU workers rest above this difficulty; `0` means no limit. | `100` | — |
| `--customName NAME` | A name for this rig, sent with the stats. | none | — |
| `--testFixedDiff N` | Test mode: a fixed difficulty, the zero address, nothing submitted. | off | — |
| `--lockMiningDiff N` | Mine every block at this difficulty; finds wait until the server's difficulty falls to it. | off | — |
| `--lockLiveLanes K` | With `--lockMiningDiff`: keep `K` CUDA streams per GPU on the live difficulty. | `0` | — |
| `--difficultyMarginMode MODE` | Difficulty headroom: `off`, `fixed` or `auto`. | `off` | — |
| `--saveConfig` | Write the address and developer fee to `config.txt`. | off | — |
| `--rpcLink URL` | The XenBlocks server. | `http://xenblocks.io` | — |
| `--execute` | Run the miner itself, not the restart supervisor. | supervisor | always |

Without `--minerAddr` and `--totalDevFee`, the miner reads both from
`config.txt`; on a first run, with no `config.txt`, it asks for them on the
terminal and saves them there. `run-treeminer.sh` always passes both, so it
never asks. Which difficulty flags to use is in the README's
[Choosing the Right Difficulty Level](../README.md#choosing-the-right-difficulty-level).

---

## Checks and Diagnostics

| Check | Command | Expect |
| --- | --- | --- |
| The XenBlocks server answers | `curl -m 10 http://xenblocks.io/difficulty` | a number, such as `{"difficulty":"10000"}`; a timeout means the server is down |
| The console is up | `curl -s http://127.0.0.1:42069/healthz` | `{"ok":true}` |
| Live stats | `curl -s http://127.0.0.1:42069/stats` | JSON with hashrate, difficulty, server state and journal counts |
| Finds waiting | see [Checking for Unsent Finds](#checking-for-unsent-finds) | `"queued_total":0` when none |
| The GPU | `nvidia-smi` | your GPU, with its temperature, power and memory use |
| GPU usage over time | `nvidia-smi dmon` | the `sm` column each second; with `--gpu-duty 90`, nine seconds busy and one near idle in every ten |
| GPU hashes are correct | see [Comparing CPU and GPU Hashes](#comparing-cpu-and-gpu-hashes) | two identical lines |
| GPU speed | `tree_miner/build/bin/xenblocksMiner hash-benchmark --salt 0123456789abcdef0123456789abcdef01234567 --backend cuda --seconds 15 --auto-batch-size --gpu-first-blocks --difficulty 10000 --json` | the `"hashrate":` value; an RTX 4050 Laptop GPU, for example, shows about 8,100 at difficulty 10,000 |
| The whole miner, offline | see [Test Mode in a Scratch Folder](#test-mode-in-a-scratch-folder) | a self-test pass, then hashing |

The speed and hash checks use the GPU, so stop the miner first, or expect
lower numbers from both.

---

## Hash Tools

Offline tools built into the miner. They contact no server, use no journal
and write no files.

| Command | Flags | Description | Example |
| --- | --- | --- | --- |
| `hash-one` | `--salt HEX`, `--key HEX`, `--backend cpu\|cuda`, `--difficulty N`, `--gpu-first-blocks`, `--json` | Hash one key and print the result. `--key` takes 64 hex characters. | see [Comparing CPU and GPU Hashes](#comparing-cpu-and-gpu-hashes) |
| `hash-batch` | `--salt HEX`, `--backend cpu\|cuda`, `--batch-size N` or `--auto-batch-size`, `--difficulty N`, `--gpu-first-blocks`, `--json` | Hash one batch of keys and report any finds. | `tree_miner/build/bin/xenblocksMiner hash-batch --salt 0123456789abcdef0123456789abcdef01234567 --backend cuda --auto-batch-size --gpu-first-blocks --difficulty 10000 --json` |
| `hash-benchmark` | `--salt HEX`, `--backend cpu\|cuda`, `--seconds N`, `--auto-batch-size`, `--difficulty N` or `--difficulty-sequence N,N,...`, `--gpu-first-blocks`, `--json` | Hash for a set time and report the hashrate. | the GPU-speed row under [Checks and Diagnostics](#checks-and-diagnostics) |

`tree_miner/build/bin/xenblocksMiner hash-help` lists every flag.

---

## Maintenance

| Task | Command | Note |
| --- | --- | --- |
| Check for TreeMiner updates | `./bin/end-user/check-for-treeminer-updates.sh` | Lists TreeMiner's new commits on GitHub. When there are any and no miner is running, asks whether to update and build: [Y/n]. See [Update](../README.md#update). |
| Update TreeMiner by hand | `git -C tree_miner pull && ./bin/end-user/build-treeminer.sh` | Stop the miner first. |
| Update vcpkg | `git -C vcpkg pull && ./vcpkg/bootstrap-vcpkg.sh -disableMetrics` | Only when a TreeMiner update needs newer libraries; the build then stops with a vcpkg baseline error. |
| Rebuild from scratch | `./bin/end-user/build-treeminer.sh --fresh` | Keeps `vcpkg-cache/`, so the libraries aren't compiled again. Needed once after moving or renaming this folder. |
| Uninstall | `cd .. && rm -rf xenblocks-tree-miner-helper && brew uninstall ninja` | Check for unsent finds first: this deletes the journal. If you did the [Developer](../README.md#developer) install, run `./bin/dev/test-startup-in-lxd.sh --delete` first. |

---

## Developer Commands

For changes to this project; mining needs neither of them. They need the
README's [Developer](../README.md#developer) install. How each is set up:
[Test and Checks Details](test-and-checks-details.md).

| Command | Flags | Description | Example |
| --- | --- | --- | --- |
| `./bin/dev/pre-merge-checks.sh` | `--help`/`-h` | Run ShellCheck, actionlint, zizmor and secretlint, the checks GitHub runs on every pull request and every push to `main`. The first run downloads their pinned programs into `.check-tools/`. Exits with status 1 if any check fails. See [Pre-Merge Checks](test-and-checks-details.md#pre-merge-checks). | `./bin/dev/pre-merge-checks.sh` |
| `./bin/dev/test-startup-in-lxd.sh` | `0xAddress`, `--totalDevFee N`, `--fresh`, `--delete`, `--help`/`-h` | Follow the User install in an LXD container with this computer's GPU, then run the miner for 20 seconds and check its log, its console and the network traffic it sends. It mines for `0xAddress` at `--totalDevFee N`, as the run script does; by default for the project owner's address at 1000, so every batch is hashed for the developer address built into the miner. `--fresh` deletes the container and sets it up again; `--delete` deletes it. Exit status: 0 passed, 1 failed, 2 bad usage, 3 a miner on this computer holds the GPU. See [The LXD Startup Test](test-and-checks-details.md#the-lxd-startup-test). | `./bin/dev/test-startup-in-lxd.sh` · `./bin/dev/test-startup-in-lxd.sh 0xYourAddress --totalDevFee 50` · `./bin/dev/test-startup-in-lxd.sh --fresh` · `./bin/dev/test-startup-in-lxd.sh --delete` |

---

## Command Notes

### Test Mode in a Scratch Folder

Test mode runs the whole miner (self-test, GPU hashing, journal, console) at
a fixed difficulty under the zero address, and submits nothing. Give it a
folder and journal of its own, so test finds never mix with real ones in
`run/`, and a console port of its own, in case the real miner is running:

```bash
miner="$PWD/tree_miner/build/bin/xenblocksMiner"
mkdir -p /tmp/treeminer-test && cd /tmp/treeminer-test
"$miner" --execute --testFixedDiff 1100 --donotupload \
    --journalPath /tmp/treeminer-test/journal.db \
    --dashboard-bind 127.0.0.1 --dashboard-port 42070 --display logs
```

Expect `GPU #0 Argon2 CPU/CUDA self-test passed.` early on, then steady
hashing. Stop it with Ctrl+C, then return and delete the folder:
`cd - && rm -rf /tmp/treeminer-test`.

### Comparing CPU and GPU Hashes

Hash the same input on the CPU and on the GPU. The two lines must match:

```bash
digest() {
    tree_miner/build/bin/xenblocksMiner hash-one --json --difficulty 20000 \
        --salt 0123456789abcdef0123456789abcdef01234567 \
        --key 00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff \
        "$@" | grep -oE '[A-Za-z0-9+/]{86}"' | tr -d '"'
}
digest --backend cpu
digest --backend cuda --gpu-first-blocks
```

Each line is the hash's 86-character digest. The CPU prints it inside a full
`$argon2id$...` string and the GPU prints it alone, so the snippet picks out
the digest from each. Try other difficulties too; every one must match.

### Checking for Unsent Finds

With the miner running:

```bash
curl -s http://127.0.0.1:42069/stats | grep -o '"queued_total":[0-9]*'
```

`"queued_total":0` means no find is waiting to be sent or confirmed. Parked
finds, which wait for a XUNI window or a change in difficulty, are counted
separately, under `journal` in the same JSON.

### Reading the Logs

```bash
tail -F run/log0.txt run/log1.txt
```

The miner adds key events, such as each find, to `log0.txt` until it reaches
1 MB, then empties `log1.txt` and continues there, and so on in turn. The
miner's terminal shows everything.

---

## See Also

- [`README.md`](../README.md): start here.
- [`docs/architecture.md`](architecture.md): how the pieces fit.
- [`docs/engineering.md`](engineering.md): how the setup is built and why.
