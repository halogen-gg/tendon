# Changelog

[docs/support.md](docs/support.md) says what a version number promises and how to upgrade.

## Unreleased

- New: a property in nodes.json can be a `Variant`, [for any value](docs/getting-started.md#text-lists-and-objects-as-properties)
- New: properties, signals and methods can use `StringName` and `NodePath`, also in arrays and dictionaries, but not in jobs.
  In Blood both are a `str`

## 1.9.0

Works with the same Godot and Blood versions as 1.8.0. [Get the new version](docs/support.md#upgrading) and build your game again.
Nothing in it has to change.

- New: an array can [say what it holds](docs/getting-started.md#arrays-that-say-what-they-hold), as `Array[int]` or `Array[Evening]`: for
  properties, signals, jobs, and the arguments and results of methods. The inspector only offers what fits, and Blood gets a `Vec` of the type.
  [`examples/switchboard`](examples/switchboard) keeps its puzzles in one
- New: so can a dictionary, [as `Dictionary[String, int]`](docs/getting-started.md#dictionaries-that-say-what-they-hold). In Blood that's a
  `std.OrderedMap`. Both games with best scores keep them in one, and still read the files of 1.8.0
- New: `godot.Dictionary` has `keys` and `values`, and value types such as `Vector2i` can be compared with `==` and be keys of a map
- On Windows, Godot's calls to `_process` on thousands of nodes may be up to 2% [slower](docs/benchmarks/README.md). We first wrote about 4%

## 1.8.0

Works with the same Godot and Blood versions as 1.7.0. [Get the new version](docs/support.md#upgrading) and build your game again.
Nothing in it has to change.

- New: properties, lists, signals and methods can have [your own classes as types](docs/getting-started.md#your-own-classes-as-types), so the
  inspector only offers those. If you change a type to one, the Blood code stays as it is
- Fixed: resources and other reference-counted objects that a node used while it got the result of a [job](docs/getting-started.md#jobs)
  were only let go of when Blood code ran again. If the game quit before that, they were never freed
- Fixed: when the window of [`examples/starlings`](examples/starlings) was closed while the birds could be heard, their sound was never freed.
  If your game has a sound written in Blood, [do the same](docs/getting-started.md#callbacks-on-other-threads)
- The [limits](docs/support.md#limits) now say that Blood code can't call C code, and which types your classes can't use

## 1.7.0

Works with the same Godot and Blood versions as 1.6.0. [Get the new version](docs/support.md#upgrading) and build your game again.
Nothing in it has to change.

- Your classes can [use each other with typed functions](docs/getting-started.md#using-your-other-classes): `Flock.wind(flock)`,
  `Flock.set_wind(flock, wind)`, `Starling.make()` and `Flock.call_fill(flock, 600, 7)`. Ask for them with `"functions": true` at the top of
  nodes.json. Without it, nothing changes. The example games use them
- A job can have [up to 8 results](docs/getting-started.md#jobs), with `results` instead of `returns` in nodes.json
- On Linux, [`export --for windows`](docs/getting-started.md#export) makes a game for Windows. It needs no files from Microsoft
- Fixed: a game for Windows only ran where Microsoft's Visual C++ Redistributable was installed, and the docs didn't say so. Now it needs
  nothing but Windows. Build your game again to get this

## 1.6.0

Works with the same Godot and Blood versions as 1.5.0. [Get the new version](docs/support.md#upgrading) and build your game again.
Nothing in it has to change.

- New example game, [`examples/starlings`](examples/starlings): lead up to 2,000 birds home before dark. It uses jobs, lists of
  nodes, resources and its own sound together
- A job can [tell the node that it failed](docs/getting-started.md#jobs), so that nothing waits for its result forever:
  `"failed": true` in nodes.json, and a function `NAME_failed`
- Fixed: if a game quit while a sound written in Blood was playing, it always logged "Some Blood nodes were never freed", and
  sometimes a trap, because Godot can still use the sound after Tendon has stopped
- Blood code reads and stores a property that is a packed array of numbers, vectors or colors without going through Godot. Up
  to 100 items, that is about 3 times as fast or more on Windows, and 2 to 3 times on Linux. If a script on the node has
  `_get` or `_set`, it no longer sees these reads and changes. It still sees those from scripts and the inspector
- Finding a [list of nodes](docs/getting-started.md#lists-of-nodes) no longer gets slow in a game with tens of thousands of them
- Fixed: when several threads made nodes with such lists at the same time, a list could in theory get lost or stop the game.
  A development version stopped because of it. We couldn't make it happen in 1.5.0

## 1.5.0

Works with the same Godot and Blood versions as 1.4.2, but Blood has a second patch. Follow
[the steps to upgrade](docs/support.md#upgrading), including the setup, then build your game again. Nothing in it has to change.

- Methods that return a list of objects, such as `get_children`, are faster: 37% on Windows and 13% on Linux for 10,000
  nodes
- A class can remember [a list of nodes](docs/getting-started.md#lists-of-nodes), with the new key `lists` in nodes.json.
  Moving 10,000 nodes that way is about 20% faster on Windows and 30% on Linux than getting the children in every frame
- Large lists cost less on Windows, because Blood now [keeps their memory](docs/decisions/0003-performance.md#large-blocks-stay-for-the-next-list-on-windows)
  for the next one: up to 4 MiB per thread
- Fixed: when a method of your class failed in a call from typed GDScript, a number, `bool`, vector or color it returns
  could be the one from an earlier call. Now it is zero

## 1.4.2

**Please update from any older version: loops in your game can compute wrong results without an error.** It needs Blood
0.0.23: follow [the steps to upgrade](docs/support.md#upgrading), then build your game again. Nothing in it has to
change.

- Blood 0.0.21 and 0.0.22, which Tendon 1.0 to 1.4.1 use, get some loops over pairs wrong
  ([Blood #4872](https://github.com/anomalyco/blood/pull/4872)). That is a `while j < n` with `j = i + 1` inside a
  `while i < n`, in a third loop that makes `n` larger and doesn't set `i` back to 0

## 1.4.1

Works with the same Godot and Blood as 1.4.0. [Get the new version](docs/support.md#upgrading) and build your game again.
Nothing in it has to change.

- Making and freeing a node is 13 to 17% faster, and on Windows faster than in 1.3 too. With 5,000 nodes made first and
  freed later, it's 37% on Windows and 12% on Linux. For this, each class keeps up to 4 MiB of freed objects until the
  game ends

## 1.4.0

Needs Blood 0.0.22: follow [the steps to upgrade](docs/support.md#upgrading), then build your game again. Nothing in it
has to change.

- On Windows, `export --for linux` makes a game for Linux
- All 1,449 of Godot's overridable methods can be written in Blood, up from 64. New are sound, effects, translations,
  loggers, file formats, network peers, editor plugins, and everything that replaces a part of the engine
- Loaders, savers, importers, previews and translations work on every thread, with the engine. Those for sound and
  logging get the state of the object, with a lock, but not the engine
- `load_threaded_request` loads Blood resources and scenes with Blood nodes. Other threads can make Blood objects and
  use them until the main thread does
- A callback that fails gives Godot zero, `false` or nothing. For numbers and vectors it was whatever was in memory
- Making and freeing a node takes about 10% longer, because it now works on every thread. Calls take 0 to 4% longer
- Callbacks can take and return enums, `StringName`, `NodePath`, packed arrays and typed arrays

## 1.3.0

Build your game again with this version. Nothing in it has to change.

- Passing arrays between Godot and Blood is faster, most of all large packed arrays
- `property_len`, `property_item` and `property_entry` read a part of a list or dictionary without copying the rest
- Calling a Blood method from a script is faster, most of all on an untyped variable
- `build --reload` no longer fails on Windows when the editor is just reading `tendon.gdextension`

## 1.2.0

Build your game again with this version. Nothing in it has to change.

- A Blood class can extend another Blood class, and replace its callbacks and methods
- `build --reload`: an open editor loads the new build without a restart

## 1.1.0

Please update from 1.0.0: it can read memory that was already freed. Build your game again with this version. Nothing in
it has to change.

- Games can be built for Godot 4.7 too, with `--godot 4.7`. 4.8 stays the default
- 27 more overridable methods, 64 in all: pathfinding costs, style boxes, text editing, text effects, generated
  meshes, resources, physical bones, viewport input, and the box around a 3D object
- Jobs: functions in Blood that run on another thread and hand their result to the node
- Classes with `"tool": true` also run in the editor
- Fixed: the error of a method that failed was empty if a script had called it by name
- Fixed: a method that was given an object a script had already freed, alone or in an array or dictionary, could
  read memory that belonged to something else. That could leak or crash
- Fixed: Godot crashed while closing if it had refused an extension built for another version
- A method or callback called `copy` or `clone` is `copy_` or `clone_` in Blood, which keeps those names for itself.
  Before, a game with one didn't build

## 1.0.0

The first release. For Godot 4.8-stable and Blood 0.0.21, on x86-64 Windows 11 and Ubuntu 24.04.

- Nodes and resources in Blood, with properties, methods, signals and 37 of Godot's overridable methods
- Bindings for 1,069 classes and 15,740 methods, generated from Godot's own API files by a program written
  in Blood
- `tools/tendon.py` checks the setup, builds an extension and exports a game
- A failed callback is logged and undone, and a call on a freed object is an error. Neither ends the game
- Three small games: Sparks (2D), Lanterns (3D) and Switchboard (buttons, levels, a save file)
- Benchmarks against the same extension in C and in GDScript

[Known limits](docs/support.md#limits)
