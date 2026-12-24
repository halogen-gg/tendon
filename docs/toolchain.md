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

Blood 0.0.19 has no Windows release, so the first compiler comes from Linux as LLVM IR. From then on
everything happens natively on Windows.

You need Windows 11, PowerShell 7, Python 3.12 or newer, Git, and Visual Studio Build Tools with the
C++ workload and a Windows SDK. The script downloads LLVM for you (about 900 MB).

1. On Linux or in WSL, write the IR. This takes more than 8 GB of memory. WSL often gets less than
   that; raise `memory` and `swap` in `%UserProfile%\.wslconfig` if the step is killed.

   ```sh
   tools/setup-linux.sh --emit-win-ir
   ```

2. Copy `win-ir/blood` from the Linux toolchain directory to `.toolchain\win-ir\blood`.

3. On Windows, build the compiler and its standard library:

   ```powershell
   pwsh tools/setup-windows.ps1
   python tools/gate.py --quick
   ```

The script rebuilds the compiler with itself until two builds are byte-identical, so a wrong seed
can't slip through unnoticed.

## Patches

`patches/blood` holds our changes to Blood. The setup scripts check them against `toolchains.lock` and
apply them to a copy of the source. After changing one, update its hash, the Windows compiler hash and the Linux IR hash, and
run Blood's tests for that area as well as the gate. [Decision 3](decisions/0003-performance.md) has the
rules.

## Godot

`python tools/setup_godot.py` installs the pinned editor for the system it runs on. Add `--templates`
for the release export template (1.3 GB download). The gate, the benchmark and exporting need it.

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
release template. It takes about two minutes. Baselines are in `docs/benchmarks`.

## The gate

| Command | What it does |
|---|---|
| `python tools/gate.py --quick` | Every check on this machine |
| `python tools/gate.py --phase P1` | The same, plus passing evidence from both systems for these exact sources |
| `python tools/gate.py --phase P1 --record` | Also saves this machine's result in `docs/evidence/P1/` |

`--phase H0` runs only the compiler checks. Independent groups of steps run at the same time. Logs land in `build/gate/<system>/`.

Changing anything the gate builds makes the old evidence stale. Record it again on both systems.
