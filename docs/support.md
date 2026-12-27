# Versions, limits and upgrading

## What works with what

| Tendon | Godot | Blood | Windows | Linux |
|---|---|---|---|---|
| 1.9 | 4.8-stable or 4.7.2-stable, single precision | 0.0.23 with [our patches](../patches/blood) | Windows 11, x86-64 | Ubuntu 24.04, x86-64 |
| 1.8 | 4.8-stable or 4.7.2-stable, single precision | 0.0.23 with [our patches](../patches/blood) | Windows 11, x86-64 | Ubuntu 24.04, x86-64 |
| 1.7 | 4.8-stable or 4.7.2-stable, single precision | 0.0.23 with [our patches](../patches/blood) | Windows 11, x86-64 | Ubuntu 24.04, x86-64 |
| 1.6 | 4.8-stable or 4.7.2-stable, single precision | 0.0.23 with [our patches](../patches/blood) | Windows 11, x86-64 | Ubuntu 24.04, x86-64 |
| 1.5 | 4.8-stable or 4.7.2-stable, single precision | 0.0.23 with [our patches](../patches/blood) | Windows 11, x86-64 | Ubuntu 24.04, x86-64 |
| 1.4 | 4.8-stable or 4.7.2-stable, single precision | 0.0.23 with [our patch](../patches/blood) | Windows 11, x86-64 | Ubuntu 24.04, x86-64 |
| 1.0 | 4.8-stable, single precision | 0.0.21 with [our patch](../patches/blood) | Windows 11, x86-64 | Ubuntu 24.04, x86-64 |

The CPU needs AVX2. Every release passes the same checks on both systems, and `docs/evidence` has the
results. Other Linux distributions may work, but nobody has checked. macOS, ARM, phones, the web and double
precision don't work.

An extension is built for one minor version of Godot and only loads in that. 4.8 is the default;
[`--godot 4.7`](getting-started.md#godot-47) picks the other one. `tools/tendon.py` refuses to build with another
compiler.

## Limits

- All of Godot's 1,449 overridable methods can be written in Blood. We call each one the way Godot does and check
  every value that goes in and out. Godot itself calls 185 of them in our tests. The others, such as
  a whole text server or physics engine, have never run inside Godot, so tell us how it goes.
- The methods and properties of your own classes can't have the types `StringName`, `NodePath`, `Callable`, `Signal` or
  a typed array inside another one, and a property can't be a `Variant`. Use `String` or `Array`. 16 of Godot's own methods are left out,
  mostly because they return a `Callable` or use a `Signal` or a raw pointer. `sdk/generated/manifest.json` lists them
  and says why.
- Blood code in a game can't call C or C++ code. Put that into an extension of its own, and use its classes by name.
- Once the main thread has used a Blood object, other threads can't use it any more. A call from one is refused with
  an error, except for [some callbacks](getting-started.md#callbacks-on-other-threads). Those for sound and logging
  get no engine.
- A text effect in Blood works with `RichTextLabel.push_customfx`, but not as a BBCode tag. Godot asks only scripts
  for the name of the tag.
- A Blood class that [extends another one](getting-started.md#extending-your-own-class) can't extend a class from
  another extension.
- [Jobs](getting-started.md#jobs) are started from the main thread only.
- A loader that loads other files should use the default cache mode. With `CACHE_MODE_IGNORE` inside
  `load_threaded_request`, Godot can lose a resource or return nothing. In our test only the first load of a file
  worked, with 2 to 32 threads. That happens with a loader in GDScript too, and is close to a
  [known bug](https://github.com/godotengine/godot/issues/120661).
- Remove a loader, saver, importer or translation from Godot before the game ends. Otherwise Godot still has a Blood object after the
  extension is gone, and usually crashes at exit.
- Stop a [sound written in Blood](getting-started.md#callbacks-on-other-threads) 0.2 seconds before the game quits. If it still
  plays, Godot never frees it and says so in the log. If it stopped only just before, Godot can crash at exit.
- Blood code runs in the editor only for [editor plugins](getting-started.md#editor-plugins) and classes that
  [ask for it](getting-started.md#in-the-editor).
- An open editor can [load a new build](getting-started.md#building-while-the-editor-is-open), but a running game
  can't.
- Arrays and dictionaries are copied on every call. Packed arrays are quick to copy. A large `Array` or `Dictionary`,
  also one that says what it holds, costs time, unless you [ask for one entry](getting-started.md#text-lists-and-objects-as-properties).
- Up to 1.6.0, a game for Windows needs `VCRUNTIME140.dll` on the player's computer, from Microsoft's Visual C++ Redistributable.
  Many computers have it already, but it isn't part of Windows. Games built with a later version don't need it.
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
