# Versions, limits and upgrading

## What works with what

| Tendon | Godot | Blood | Windows | Linux |
|---|---|---|---|---|
| 1.3 | 4.8-stable or 4.7.2-stable, single precision | 0.0.21 with [our patch](../patches/blood) | Windows 11, x86-64 | Ubuntu 24.04, x86-64 |
| 1.0 | 4.8-stable, single precision | 0.0.21 with [our patch](../patches/blood) | Windows 11, x86-64 | Ubuntu 24.04, x86-64 |

The CPU needs AVX2. Every release passes the same checks on both systems, and `docs/evidence` has the
results. Other Linux distributions may work, but nobody has checked. macOS, ARM, phones, the web and double
precision don't work.

An extension is built for one minor version of Godot and only loads in that. 4.8 is the default;
[`--godot 4.7`](getting-started.md#godot-47) picks the other one. `tools/tendon.py` refuses to build with another
compiler.

## Limits

- 99 of Godot's 1,449 overridable methods can be written in Blood. [SUPPORTED.md](../sdk/generated/SUPPORTED.md)
  lists them, and every method that is left out. Most of those replace a part of the engine or belong to editor
  plugins. Audio, translations, resource formats and logging are left out because Godot also calls them on other
  threads.
- A text effect in Blood works with `RichTextLabel.push_customfx`, but not as a BBCode tag. Godot asks only scripts
  for the name of the tag.
- A Blood class that [extends another one](getting-started.md#extending-your-own-class) can't extend a class from
  another extension.
- Blood code runs on the main thread, except for [jobs](getting-started.md#jobs), which can't use the engine. A
  resource written in Blood can't be loaded with `ResourceLoader.load_threaded_request`.
- Blood code runs in the editor only for classes that [ask for it](getting-started.md#in-the-editor). Editor plugins
  can't be written in Blood.
- An open editor can [load a new build](getting-started.md#building-while-the-editor-is-open), but a running game
  can't.
- Arrays and dictionaries are copied on every call. Packed arrays are quick to copy. A large `Array` or `Dictionary`
  costs time, unless you [ask for one entry](getting-started.md#text-lists-and-objects-as-properties).
- A game for Windows has to be exported on Windows. One for Linux can be exported on both, see
  [Export](getting-started.md#export).
- Exported libraries aren't signed, so Windows may warn about a downloaded game.
- Blood itself is an early version. Expect sharp edges in the language and its error messages.

[Decision 4](decisions/0004-nodes.md) has the details.

## What a version number promises

Tendon uses [semantic versioning](https://semver.org) for what a game is written against:

- the names and types in `godot`, except `godot.raw`
- the keys in `nodes.json`
- the commands of `tools/tendon.py`

`godot.raw`, `godot_runtime`, the content of `entry.blood` and everything in `probes` can change at any time.

A new minor version may move to a newer Godot or Blood. Those can change things too: Blood is in 0.0.x and
breaks code between versions. The changelog says what to change in a game.

Built libraries aren't compatible between versions. Build a game again with the version it uses. Scenes and
resources don't depend on Tendon's version.

## Upgrading

1. Close Godot, and commit your game.
2. Read the [changelog](../CHANGELOG.md) from your version on.
3. Get the new version of this repository.
4. If `toolchains.lock` changed, delete `blood-src`, `windows` and `linux` in `.toolchain`, then run the setup
   for your system again. `python tools/tendon.py doctor` says if anything is missing.
5. Build your game with `python tools/tendon.py build`. It writes `entry.blood` again.

To go back, check out the old version and do steps 4 and 5.
