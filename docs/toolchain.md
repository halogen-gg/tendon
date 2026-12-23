# Toolchain

Every version and hash lives in [`toolchains.lock`](../toolchains.lock). The setup scripts install
into `.toolchain/`; set `TENDON_TOOLCHAIN` to use another directory.

## Linux

You need Ubuntu 24.04, Python 3.12 or newer, curl, and Clang 16 or newer (`sudo apt install clang lld`).

```sh
tools/setup-linux.sh
python3 tools/gate.py --quick
```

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

## The gate

| Command | What it does |
|---|---|
| `python tools/gate.py --quick` | Every check on this machine |
| `python tools/gate.py --phase H0` | The same, plus passing evidence from both systems for these exact sources |
| `python tools/gate.py --phase H0 --record` | Also saves this machine's result in `docs/evidence/H0/` |

Logs land in `build/gate/<system>/`.

Changing anything the gate builds makes the old evidence stale. Record it again on both systems.
