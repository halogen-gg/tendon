# More than one Godot version

Games can be built for Godot 4.8 or 4.7.2. 4.8 is the default.

## Built for one version, not for both

Godot could load a library made for 4.7 in 4.8. We refuse that, as before. The bindings hold a hash for each method, and
a changed method would only show at its first call, in the middle of a game. Building twice is cheap.

## Only the bindings of 4.8 are in the repository

They are 145,000 lines, and nearly the same for 4.7. So `tendon.py --godot 4.7` makes them when it builds: it asks the
pinned editor for its API files, checks them against `toolchains.lock` and runs the generator. It works in a copy of the
workspace in `build/godot-4.7`, so the sources of a game stay as they are for 4.8. Making them takes about a second.

The generator and the runtime needed no change for 4.7. The C interface has the same functions and structs in both, and
the overridable methods we support are the same. 4.8 has 386 methods more, and nine have another hash.

## What is tested

The gate runs everything that depends on the engine with both: struct layouts, the C harness, the test classes with
random calls, 20 restarts, and the three games, in the editor's Godot and exported. Benchmarks are for 4.8 only.

Testing this showed that a refused library crashed Godot when it closed. The library was unloaded, but Blood's
thread hook from [decision 2](0002-gdextension.md) was still there. Now the library stays loaded before anything is
checked.

## Adding a version

1. Add `[godot_4_9]` to `toolchains.lock`, with the hashes of the files and of the three API files.
2. Run `python tools/setup_godot.py --templates --godot 4.9` and `python tools/gate.py --only "4.9: *"`.
3. If the C interface changed, the struct layout or bindings step says so. That is work on the runtime.
4. Add the version to the hosted workflow and to `docs/support.md`.
