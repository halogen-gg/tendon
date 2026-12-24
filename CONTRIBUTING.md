# Contributing

Bug reports and pull requests are welcome. For something large, open an issue first, so nobody works on it
for nothing.

## Setup

[docs/toolchain.md](docs/toolchain.md) installs the pinned compiler and Godot. Then:

```sh
python tools/gate.py --quick
```

This is every check on your machine. It takes a few minutes, and the logs land in `build/gate/`.

## What to know

- The generator, the runtime, the SDK and the examples are written in Blood. C and GDScript are only used in
  tests, and Python and shell only to run things.
- Don't edit `sdk/generated` or an `entry.blood`. Change the generator and run it again; the gate compares.
- A bug fix comes with a check that failed before.
- Something that should be faster comes with numbers from `python tools/bench.py`, before and after.
- The hosted check runs on Linux only. Windows is checked by hand before a release, so say in the pull
  request which systems you tried.
- A new compiler or Godot version is a change of its own. Hashes are in `toolchains.lock`.

The [decisions](docs/decisions) explain why things are the way they are.

## Security

Extensions run with the full rights of the game. A bug that lets a script or a file corrupt memory is worth
reporting. Use "Report a vulnerability" on the Security page of the repository, not a public issue.
