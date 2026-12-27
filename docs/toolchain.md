# Toolchain

Every version and hash lives in [`toolchains.lock`](../toolchains.lock). The setup scripts install
into `.toolchain/`; set `TENDON_TOOLCHAIN` to use another directory.

## Linux

You need Ubuntu 24.04, Python 3.12 or newer, Git, curl, and Clang 16 or newer (`sudo apt install clang lld`).

```sh
tools/setup-linux.sh
python3 tools/gate.py --quick
```

This downloads the official Blood, then uses it to build a copy with [our patches](../patches/blood).
That needs more than 8 GB of memory. With less, let Windows do the heavy part and link the result:

```sh
pwsh tools/setup-windows.ps1 -EmitLinuxIr                    # on Windows
tools/setup-linux.sh --ir .toolchain/linux-ir/blood          # on Linux
```

The LLVM IR of the compiler has to have the hash in `toolchains.lock`, whichever way you get it. Only
Blood's own cache keys are left out of that, because they depend on the Clang version. The
linked file differs between machines, because it contains startup files from the local GCC. Setup
writes both hashes to `BUILT` next to the compiler, and the gate compares them.

In WSL, keep the toolchain on the Linux disk, because `/mnt/c` is slow:

```sh
export TENDON_TOOLCHAIN=~/tendon-toolchain
```

## Windows

You need Windows 11, PowerShell 7, Python 3.12 or newer, Git, and Visual Studio Build Tools with the
C++ workload and a Windows SDK. The script downloads LLVM (about 900 MB) and the official Blood.

```powershell
pwsh tools/setup-windows.ps1
python tools/gate.py --quick
```

This builds Blood with [our patches](../patches/blood), which needs about 11 GB of memory. The compiler
is then built with itself until two builds are byte-identical.

## Patches

`patches/blood` holds our changes to Blood. The setup scripts check them against `toolchains.lock` and
apply them to a copy of the source. After changing one, update its hash, the Windows compiler hash and the Linux IR hash, and
run Blood's tests for that area as well as the gate. [Decision 3](decisions/0003-performance.md) has the
rules.

## Godot

`python tools/setup_godot.py` installs the pinned editor for the system it runs on. Add `--templates`
for the release export template (1.3 GB download). The gate, the benchmark and exporting need it.

`--godot 4.7` installs the other supported version next to it. The gate needs both, with templates. [Decision 5](decisions/0005-godot-versions.md)
says how to add one.

On Windows the gate also exports for Linux and starts the result in WSL. That needs `--for linux`, once for each
Godot version, and a WSL system called `Ubuntu-24.04`, or another one named in `TENDON_WSL`. The libraries to link
with come from Debian 12, unpacked into `.toolchain/linux-libraries`. They have an older glibc than Ubuntu 24.04, so
a game doesn't ask for a newer one than if it was built there.

On Linux the gate also exports for Windows. That needs `--for windows`, once for each Godot version. On Windows the gate lets
WSL do the same and runs the results. For that, the WSL system needs everything from [Linux](#linux) too. If its toolchain isn't in
`~/tendon-toolchain`, set `TENDON_WSL_SETUP` to the shell command that says where it is, such as
`export TENDON_TOOLCHAIN=~/elsewhere`. WSL needs about 6 GB of memory. [Decision 10](decisions/0010-windows-from-linux.md) says how
linking for Windows works.

## Bindings

`sdk/generated` and `probes/layout/generated` are written by the generator. Don't edit them; the gate
regenerates them and compares. After changing the generator:

```sh
godot --headless --dump-extension-api --dump-gdextension-interface-json --quit
tendon generate --api extension_api.json --interface gdextension_interface.json \
    --engine 4.8-stable --output sdk/generated --layout probes/layout/generated
```

Build `tendon` from a copy of `generator/` outside the workspace. Inside it, Blood also checks the
packages that use the bindings, and those may need names you haven't generated yet.

## Benchmarks

`python tools/bench.py` times the Blood extensions against the same ones in C and GDScript, in Godot's
release template. It takes about five minutes. Baselines are in `docs/benchmarks`.

It also builds the SDK of the last release and runs it in turns with yours, because the same program can be 5% slower on another day. The last
column says how much more or less time yours takes, and in brackets the range in which that lies with 95% certainty. If the range includes 0, there may be
no difference. About one in 20 misses it by chance, so don't make much of 1 or 2%. In the suite with 10,000 nodes, the two SDKs run 24 times and
the other versions 6 times. `--against v1.5.0` compares with another version that used the same compiler, `--against none` with none.

## The gate

| Command | What it does |
|---|---|
| `python tools/gate.py --quick` | Every check on this machine |
| `python tools/gate.py --only nodes "4.7: *"` | Only the groups with these steps, while working on something |
| `python tools/gate.py --phase P3` | The same, plus passing evidence from both systems for these exact sources |
| `python tools/fuzz.py GENERATOR --dumps DIR --first 1000 --seeds 1000` | Broken and strange input for the generator, from other seeds than the gate's 0 to 999. The same seed makes the same input |
| `godot --headless --path probes/nodes/project res://fuzz.tscn -- --seed=4` | 21,000 random calls to the test classes. The gate uses seeds 1 to 3 |
| `python tools/gate.py --phase P3 --record` | Also saves this machine's result in `docs/evidence/P3/` |

`--phase H0`, `P0`, `P1` and `P2` run what each earlier milestone needed. Independent groups of steps run at the same time. Logs land in `build/gate/<system>/`.

Changing anything the gate builds makes the old evidence stale. Record it again on both systems.

## Release

`python tools/release.py --version 1.9.0 --to build/release` packs the example games for the system it runs on,
with checksums, license texts and a note of the exact tools. The same commit gives the same files again.

## Uninstall

From a game: close Godot, then delete `tendon.gdextension` and the libraries in `bin/`. The first time you open
the project again, Godot reports that the extension is missing. After that it leaves placeholders where the
Blood nodes were, with their properties.

From your computer: delete the `.toolchain/` folder, or the one `TENDON_TOOLCHAIN` names. Blood also keeps a
cache, in `%LOCALAPPDATA%\blood` on Windows and in `~/.cache/blood` and `~/.blood` on Linux. Other Blood
projects share it, and Blood makes it again when it needs it. Setup changes nothing else.
