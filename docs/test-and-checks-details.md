# XenBlocks Tree Miner Helper — Test and Checks Details

The checks for changes to this project, and how each one is set up: the
pre-merge checks, the LXD startup test, and TreeMiner's own test suites.
Mining needs none of them. This project's checks need the README's
[Developer](../README.md#developer) install; this document says what that
install provides, and how each check uses it.

**For the install steps**, see the README's
[Developer](../README.md#developer) install. **For every command and flag**,
see [Developer Commands](project-commands.md#developer-commands).

---

## Table of Contents

- [Running Every Check](#running-every-check)
- [What Each Check Needs](#what-each-check-needs)
- [Setting Up LXD](#setting-up-lxd)
- [Pre-Merge Checks](#pre-merge-checks)
  - [What They Run](#what-they-run)
  - [The Pinned Tools](#the-pinned-tools)
  - [On GitHub](#on-github)
  - [Moving a Tool to a New Version](#moving-a-tool-to-a-new-version)
- [The LXD Startup Test](#the-lxd-startup-test)
  - [The Container](#the-container)
  - [Setup Steps](#setup-steps)
  - [The Startup Check](#the-startup-check)
  - [What Passes](#what-passes)
  - [Whose Address](#whose-address)
  - [Options and Exit Status](#options-and-exit-status)
  - [Reading the Results](#reading-the-results)
  - [Troubleshooting](#troubleshooting)
  - [Removing It](#removing-it)
- [TreeMiner's Test Suites](#treeminers-test-suites)
- [See Also](#see-also)

---

## Running Every Check

```bash
./bin/dev/pre-merge-checks.sh && ./bin/dev/test-startup-in-lxd.sh
```

The pre-merge checks take seconds. The startup test runs only if they pass,
and once its container is set up, it takes under a minute. Stop any miner on
this computer first: the startup test needs the GPU's memory.

---

## What Each Check Needs

| Check | Where it runs | What it needs |
| --- | --- | --- |
| [Pre-merge checks](#pre-merge-checks) | here, and on GitHub for every pull request and every push to `main` | Linux on x86_64, with Git, `curl`, `tar` and `sha256sum`; it downloads its own tools |
| [LXD startup test](#the-lxd-startup-test) | here only | LXD 5.21 or newer, the current user in the `lxd` group, the NVIDIA driver, a GPU no miner is using, and about 20 GB of disk |
| [TreeMiner's test suites](#treeminers-test-suites) | after every build: here, and once in the startup test's container | the User install, and a GPU no miner is using |

---

## Setting Up LXD

The README's [Developer](../README.md#developer) install sets LXD up with
LXD's own
[first steps](https://canonical.com/lxd/docs/latest/tutorial/first_steps/):
`sudo snap install lxd`, then `sudo usermod -aG lxd "$USER"` and
`newgrp lxd`, then `lxd init --minimal`. The facts behind those steps:

- **Where LXD comes installed.** Only on Ubuntu Server's cloud images.
  Elsewhere, Ubuntu Desktop and Debian included, it has to be installed.
  LXD's [install guide](https://canonical.com/lxd/docs/latest/installing/)
  covers other systems, and what they need first, such as `snapd`.
- **Which LXD.** Unless told otherwise, the snap installs LXD's newest
  long-term release, 5.21. The test passes the GPU through by CDI (the
  Container Device Interface), which LXD 6.2 introduced and LXD 5.21 has too
  (its `gpu_cdi` API extension). Debian's own `lxd` package is LXD 5.0, which
  doesn't have it. The test was developed on LXD 6.10.3, from the snap's
  `6/stable` channel.
- **The GPU.** LXD's own CDI support needs only the NVIDIA driver on this
  computer; the NVIDIA Container Toolkit isn't needed. LXD's older
  `nvidia.runtime` option isn't used: LXD 6.10 refuses it for containers.
- **The network.** The test uses LXD's default network, the `lxdbr0` bridge,
  which gives the container its address, NAT to the internet, and a DNS
  server that also answers for the `lxd` domain.
- **The image.** The container is made from `ubuntu:24.04`, an official
  Ubuntu image, which LXD downloads from its built-in `ubuntu` image server
  the first time.

---

## Pre-Merge Checks

`./bin/dev/pre-merge-checks.sh` runs four checks on the files Git tracks or
would add (`git ls-files --cached --others --exclude-standard`), so the
folders Git ignores, such as `tree_miner/`, `cuda-12.8/` and `vcpkg/`, are
left out. Every check runs even when one before it fails, and a summary ends
the output. The exit status is 0 when all pass; 1 when any fails, or when a
tool can't be downloaded with its pinned SHA-256; and 2 for an unknown option
or a computer other than Linux on x86_64.

### What They Run

| Check | Version | Runs on | How |
| --- | --- | --- | --- |
| ShellCheck | 0.12.0 | every `*.sh` file | `--norc --severity=style`: all of its checks, at every severity, and no `.shellcheckrc` |
| actionlint | 1.7.12 | every workflow, `.github/workflows/*.yml` and `*.yaml` | `-shellcheck` with the pinned ShellCheck, which checks the workflows' `run:` steps, and `-pyflakes=`, so no pyflakes the computer happens to have is used |
| zizmor | 1.33.1 | every workflow | `--offline --no-progress --min-severity high`: security problems of high severity, without asking GitHub anything |
| secretlint | 11.7.1 | every text file (`git grep -I`) | `--secretlintrc .secretlintrc.json`: the recommended rules, `@secretlint/secretlint-rule-preset-recommend`, for secrets such as access tokens, API keys and private keys |

The workflow checks and the secret scan are
[lp-ranger](https://github.com/nottoseethesun/lp-ranger)'s, at its settings.
lp-ranger checks shell code only in its workflows' `run:` steps, through
actionlint; here ShellCheck also runs on the scripts themselves.

### The Pinned Tools

Each tool is its project's own release program for Linux on x86_64, pinned in
`bin/dev/pre-merge-checks.sh` by version, download URL, the download's
SHA-256, and the program's SHA-256:

| Tool | From |
| --- | --- |
| ShellCheck | the `koalaman/shellcheck` release's `linux.x86_64.tar.gz` |
| actionlint | the `rhysd/actionlint` release's `linux_amd64.tar.gz` |
| zizmor | the `zizmorcore/zizmor` release's `x86_64-unknown-linux-gnu.tar.gz` |
| secretlint | the `secretlint/secretlint` release's `linux-x64` program, a single file |

- The first run downloads each one into `.check-tools/NAME-VERSION/`, which
  Git ignores. `curl` fetches it over HTTPS only, redirects included, with up
  to three retries, into a scratch folder beside its place.
- A download is kept only if it has its pinned SHA-256 and the program in it
  has its own; only then does the program move into its place.
- Every run checks each program's SHA-256 again before running it, and
  downloads it afresh if it has changed.
- A new version gets a folder of its own. Older versions' folders stay until
  deleted by hand.

### On GitHub

`.github/workflows/pre-merge-checks.yml` runs the same script:

- on every pull request into `main`, on every push to `main`, and by hand,
  from Actions → Pre-merge checks → Run workflow;
- as one job, "Pre-merge checks", on `ubuntu-24.04`, with a 10-minute limit;
- with no permissions beyond reading the repository's contents;
- after checking out the repository with `actions/checkout`, pinned by commit
  (`d23441a`, v6.1.0, the pin lp-ranger uses), with `persist-credentials:
  false`, so the job's token isn't left in `.git/config`.

A newer push to a pull request cancels its older run, while runs on `main`
always finish. The script adds its result table to the run's summary page.

A repository ruleset, "Pre-merge checks required on main" (Settings → Rules →
Rulesets), makes the job a required check: a pull request can merge into
`main` only once "Pre-merge checks", reported by GitHub Actions, has passed on
it. The branch needn't be up to date with `main` first. The repository's
admins can override the rule on a pull request. A branch made before the
workflow existed has no run, so its pull request waits on the check until the
branch is updated from `main`.

### Moving a Tool to a New Version

1. From the tool's GitHub release, take the Linux x86_64 download's URL and
   its SHA-256, which the release lists.
2. Download it, and take the program's SHA-256 with `sha256sum`: from the
   program in the archive, or, for secretlint, the download itself.
3. In `bin/dev/pre-merge-checks.sh`, change the tool's pin: the version, the
   URL, the two SHA-256s, and the program's path in the download, if it
   moved.
4. Run `./bin/dev/pre-merge-checks.sh`, and update the version here and in the
   engineering reference's [Dependency Inventory](engineering.md#dependency-inventory).

---

## The LXD Startup Test

`./bin/dev/test-startup-in-lxd.sh` checks that the README's
[User](../README.md#user) install works on a fresh machine, and that the miner
then starts up normally. It sets the helper up in an LXD container running
Ubuntu 24.04, with this computer's NVIDIA GPU passed through, then runs the
miner and checks its log, its console and its network traffic.

### The Container

- It is named `xenblocks-helper-startup-test`, and made from `ubuntu:24.04`.
- Every NVIDIA GPU is passed through as a CDI device
  (`gputype=physical id=nvidia.com/gpu=all`), which brings the driver's
  libraries and `nvidia-smi` with it.
- The image's own user, `ubuntu` (uid 1000), follows the install and runs the
  miner, in `/home/ubuntu/xenblocks-tree-miner-helper`. Ubuntu's images give
  it `sudo` without a password, which Homebrew's installer uses.
- Each time the test starts the container, it waits for cloud-init to
  finish, for DNS to answer within two minutes, and for `nvidia-smi -L` to
  list the GPU.
- At the end of every run, whatever the result, the test stops the container
  and keeps it for the next run.

### Setup Steps

The test follows the README's Prerequisites and User install, as the `ubuntu`
user unless noted. Each finished step leaves a marker in
`/var/lib/xenblocks-helper-test/` in the container, so a setup that stops part
way resumes where it stopped, and `--fresh` deletes the container and starts
again. In order:

| Step | What it does | The README's |
| --- | --- | --- |
| `packages` | As root, installs the packages the Prerequisites name, those Homebrew's installer needs, and the check's own tools: `build-essential cmake git curl ca-certificates zip unzip tar pkg-config perl make file procps sudo tcpdump tshark jq`. Removes snapd and unattended-upgrades, and turns off the timers of apt, the message of the day and Ubuntu Pro, so that during the check the miner's traffic is all the container sends. | Prerequisites |
| `ninja` | Installs Homebrew at `/home/linuxbrew/.linuxbrew`, without its analytics, and Ninja from it. Anything a failed try left there goes first. | Step Three |
| every run | Copies in this folder's files, those Git tracks or would add, so the test covers changes not yet committed or pushed. | Step One's clone |
| `treeminer` | Clones TreeMiner's source afresh. | Step Two |
| `cuda` | Downloads NVIDIA's CUDA 12.8.1 installer into `.lxd-test-cache/` on this computer, once, and keeps it only if its MD5 is NVIDIA's. Mounts that folder read-only in the container, runs the installer from it, then unmounts it. Without `sudo` the installer's writes to system folders fail, as the README says, so the toolkit counts as installed when `nvcc --version` reports release 12.8. | Step Four |
| `vcpkg` | Clones vcpkg and bootstraps it, without metrics. | Step Five |
| `compile` | Runs `./bin/end-user/build-treeminer.sh --skip-tests`, which compiles everything while a miner on this computer may still hold the GPU. | Step Six, without its tests |
| `build` | Runs `./bin/end-user/build-treeminer.sh`, which, with nothing left to compile, runs TreeMiner's tests. It needs the GPU. | Step Six |

The first run takes a while: the CUDA installer is 5.1 GB, and the container
ends up at about 14 GB. After setup, a run takes under a minute.

### The Startup Check

Every run, after setup, the test:

1. Ends any miner or capture a stopped run left, empties
   `/tmp/startup-check/`, and empties the container's DNS cache, so every
   lookup the miner makes goes out where the capture sees it.
2. Starts `tcpdump` on every interface, keeping every packet except the
   container's own loopback traffic, and DNS lookups even on loopback.
3. Starts the miner as the README does, with
   `./bin/end-user/run-treeminer.sh ADDRESS --totalDevFee FEE`, its output
   going to `miner.log`.
4. Waits up to 120 seconds for the console's `Dashboard ready` line. If the
   miner ends first, as when it refuses an address, the test shows the end
   of its log.
5. Lets it mine for 20 seconds, then reads the console's `/stats`.
6. Stops it as Ctrl+C would (SIGINT), killing it if it hasn't stopped within
   30 seconds, and stops the capture.
7. Copies the log and the capture to `.lxd-test-cache/last-check/` on this
   computer, and checks them.

### What Passes

- **The log** shows the test's address and developer fee, the GPU passing its
  self-test, the console on `127.0.0.1` only, and a hashrate above zero, with
  no `ERROR`, `FATAL` or `WARN` line apart from the miner's difficulty
  readings. The miner logs its first difficulty reading as a `WARN`.
- **The console's `/stats`** shows a hashrate above zero, the server `up`, no
  durability failure, and the difficulty the server gave in its last
  `/difficulty` answer.
- **The miner exits cleanly**, with status 0, on Ctrl+C.
- **The traffic** the container sent fits
  [What Leaves the Machine](architecture.md#what-leaves-the-machine): DNS
  lookups of `xenblocks.io` and `woodyminer.com`, plain-HTTP requests to
  `xenblocks.io` for `/difficulty`, `/verify` and `/get_block`, HTTPS to
  `woodyminer.com`, and nothing else: no other connection, UDP packet or
  ping. A `/difficulty` request must be answered with status 200, and the
  stats service's name must be looked up.

The traffic check reads the capture with `tshark`, in the container:

- Each connection's address is matched to a name through the DNS answers in
  the capture, so a connection to an address no lookup returned shows as
  having no DNS name.
- A connection may go only to `xenblocks.io` on port 80 or `woodyminer.com`
  on port 443, or to port 53 for DNS.
- An HTTP request may only be `GET /difficulty`, `POST /verify` or
  `GET /get_block?key=…`, to `xenblocks.io` on port 80.
- A TLS connection may only be to port 443, for the server name
  `woodyminer.com`.
- UDP other than DNS, DHCP and multicast is unexpected, and so is any ping,
  which a program can send without root.

The check passes over the network's own housekeeping: ARP, DHCP, multicast,
IPv6 neighbor discovery, the errors the network sends back, and the resolver
trying a name again with the container's search domain on the end, as
`xenblocks.io.lxd`. An ICMP error carries a copy of the packet it answers,
which would otherwise count as sent twice. When the container has no IPv6
route out, the miner's first try at `woodyminer.com`, over IPv6, gets an
"unreachable" error back, and it connects over IPv4 instead, 200 ms later.

### Whose Address

By default the miner mines for the project owner's address, at a developer
fee of 1000/1000. At that fee every GPU batch is hashed for the developer
address built into the miner, the one TreeMiner kept from Woody Miner (see
[Developer Fee](engineering.md#developer-fee)), and a find is credited to the
address it was hashed for. So whoever runs the test, nothing is credited to
the owner.

To test another address or fee, give them as for the run script:

```bash
./bin/dev/test-startup-in-lxd.sh 0xYourAddress --totalDevFee 50
```

At a fee of N, N of every 1000 batches are hashed for the developer address,
and the rest for the test's address. The address must be checksummed: the
miner refuses any other, and the test then shows the end of its log. The
stats report names the test's address, with the container's machine id.

### Options and Exit Status

| Option | What it does |
| --- | --- |
| `0xAddress` | Mine for this address, which must be checksummed. By default, the project owner's. |
| `--totalDevFee N` | The developer fee, in thousandths from 0 to 1000, as for the run script. By default, 1000. |
| `--fresh` | Delete the container first, and set it up again. |
| `--delete` | Delete the container, and stop. `.lxd-test-cache/` stays. |
| `--help`, `-h` | Show the usage. |

| Exit status | Meaning |
| --- | --- |
| 0 | The startup check passed. |
| 1 | The check failed, or a setup step did. |
| 2 | Bad usage, such as a malformed address or fee, or no `lxc` command. |
| 3 | A miner on this computer holds the GPU. |

The build's tests and the startup check need the GPU's memory. When a miner
is running on this computer, outside the container, the test stops before
each of them, names the miner's process, and exits with status 3. The setup
steps before them go ahead. Stop the miner and run the test again, and it
picks up from there.

### Reading the Results

The last run's files are in `.lxd-test-cache/last-check/`: `miner.log`, the
miner's output as its terminal would show it, and `traffic.pcap`, everything
the capture kept. Wireshark opens the capture, and so does `tcpdump`, without
`sudo`:

```bash
tcpdump -nn -r .lxd-test-cache/last-check/traffic.pcap
```

For example, every connection attempt in the capture:

```bash
tcpdump -nn -r .lxd-test-cache/last-check/traffic.pcap tcp | grep 'Flags \[S\],'
```

### Troubleshooting

| Message | Cause | What to do |
| --- | --- | --- |
| `A miner is running on this computer` (exit status 3) | A miner holds the GPU's memory. | Stop the miner with Ctrl+C, and run the test again. |
| `This test needs LXD's lxc command, and the NVIDIA driver on this computer.` (exit status 2) | LXD isn't installed. | Do the README's [Developer](../README.md#developer) install. |
| `The container has no working network after two minutes.` | The container can't reach the internet, or DNS doesn't answer. | Check this computer's network, and LXD's bridge with `lxc network show lxdbr0`. |
| `The container can't see the GPU.` | The GPU didn't pass through. | Check that `nvidia-smi` works on this computer, and that LXD is 5.21 or newer. |
| A setup step fails on a download, such as `curl: (92) HTTP/2 ... PROTOCOL_ERROR` | A network error that passes. | Run the test again: it resumes at that step, and the Homebrew step starts clean. |
| `The CUDA installer's MD5 isn't NVIDIA's, so it isn't used.` | A damaged download. | Run the test again: the bad download is gone, and it downloads afresh. |
| `The console didn't come up.` | The miner stopped, or took over 120 seconds. | Read the end of its log, shown below that line, or `.lxd-test-cache/last-check/miner.log`. |
| `Unexpected log lines:` | An `ERROR`, `FATAL` or `WARN` line other than a difficulty reading. | Read the lines it lists, in the log. |
| `Unexpected traffic:` | Something the check doesn't expect left the container. | Read what it lists, and the capture. If the miner's normal traffic has changed, update [What Leaves the Machine](architecture.md#what-leaves-the-machine) and the check together. |

### Removing It

```bash
./bin/dev/test-startup-in-lxd.sh --delete
rm -rf .lxd-test-cache
```

`--delete` deletes the container and keeps `.lxd-test-cache/`, with the
5.1 GB CUDA installer, so a later setup needn't download it again; deleting
the folder gets the space back. LXD itself stays installed. If nothing else
uses it, `sudo snap remove lxd` removes it, with every container it holds.

---

## TreeMiner's Test Suites

`./bin/end-user/build-treeminer.sh` runs TreeMiner's own test suites with
`ctest` after every build, in the same clean environment as the build;
`--skip-tests` builds only. CMake builds the tests by default
(`TREEMINER_BUILD_TESTS`), and they need nothing installed beyond what the
build needs: every library in TreeMiner's `vcpkg.json` is one the miner
itself uses. Some of them run on the GPU, so stop the miner before a build.

As of TreeMiner `d445807` (v1.4.1 and 4 commits) there are 42, which take
about 15 seconds; v1.4.1 had 32. By group:

| Group | Tests |
| --- | --- |
| `hashapi` | 6: `cpu_cuda_selftest`, `device_finalize`, `first_block_vectors`, `indexed_ref_table`, `oneshot_launch`, `warps_per_block_golden` |
| `cpu` | 1: `sidecar_worker` |
| `treeminer_mining_identity_tests` | 1 |
| `journal` | 13, on the journal of finds |
| `journal.fallback_sink` | 13, on the plain-text file finds go to when the journal refuses them |
| `submit` | 6: `response_classifier`, `circuit_breaker`, `drain_scheduler`, `submission_manager`, `margin_policy`, `rolling_rate` |
| `platform` | 1: `command_envelope` |
| `chaos` | 1: `difficulty_outage` |

The LXD startup test runs them once, in its `build` setup step.

---

## See Also

- The README's [Developer](../README.md#developer) install and
  [Test](../README.md#test) section.
- [Validating a Build](engineering.md#validating-a-build): every check of a
  build, those for mining included.
- [Checks and Diagnostics](project-commands.md#checks-and-diagnostics):
  checking the GPU without mining, that its hashes match the CPU's, and how
  fast it is.
- [Developer Commands](project-commands.md#developer-commands): the commands
  and their flags.
- [What Leaves the Machine](architecture.md#what-leaves-the-machine): the
  traffic the startup test allows.
- [Security Model](architecture.md#security-model): where the secret scan
  fits.
