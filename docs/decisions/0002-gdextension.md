# 2. How a Blood library talks to Godot

Date: 2026-12-22

## Decision

- **No C in the extension.** The entry point, the callbacks and every call into Godot are Blood. C is
  used only by the layout check, the harness and the comparison extension in `probes/`.
- **Calls into Godot** go through `@indirect` operations on the addresses `get_proc_address` returns.
  All of them are looked up at startup, and the extension refuses to load if one is missing or the
  engine isn't 4.8.
- **State** lives in one block from Godot's allocator, passed around as `userdata`. Blood has no
  globals.
- **Instances are handles**, a slot number plus a generation. Godot never holds an address of ours, so
  a stale handle is refused without touching freed memory.
- **Main thread only.** A call from another thread is refused and reported.
- **The library stays loaded** until the process ends. See below.

## Things we learned

### Blood can't be unloaded on Windows

A Blood library registers a thread-exit hook with `FlsAlloc` the first time it allocates, and never
removes it. If the host then calls `FreeLibrary`, the process crashes when a thread exits. It needs no
Godot: load `abi_probe.dll`, call `tendon_probe_trap(1)`, free the library and return from `main`.

Blood's source says as much (`std/rt/win32.blood`, "CDYLIB LIFETIME INVARIANT") and suggests pinning
the module, so `Runtime.start` does that. On Linux we couldn't reproduce a crash, but the same kind of
hook exists there, so the library is pinned too. "Unloading" therefore means Godot has shut the
extension down and all its memory is released, not that the file is unmapped.

### Godot 4.8 crashes on a very short first import

`godot --headless --import` on a project with no `.godot` folder crashes on exit if an extension
registers a class. An extension that registers nothing is fine, and so is any later run. It happens on
Windows and Linux, and with our extension written in C, so Blood isn't involved.

Letting the editor run longer only makes it rarer. The gate waited 60 frames, then 300, and still aborted
once on a busy hosted runner. What does avoid it is creating `.godot/extension_list.cfg` before the first
import, with a line such as `res://tendon.gdextension` for each extension. Godot writes the same file
itself later. With the C extension on Linux, five at a time, quitting after 1 or 20 frames aborted 40 of 40
runs without the file, and none of 40 with it. `tools/tendon.py export` and the gate create it.

This is [godotengine/godot#111645](https://github.com/godotengine/godot/issues/111645): the editor
deletes its documentation while a call that adds the extension's classes to it is still waiting. It
is fixed for Godot 4.9 in [#126531](https://github.com/godotengine/godot/pull/126531).

### Smaller things

- An `@indirect` service needs its own nested `provide`.
- Code for one system has to sit behind `if std.os.target() is .Windows`. A named constant in that
  test stops the other branch from being removed.
- After a trap, a script sees Godot's "Nonexistent function" error, because the call error struct has
  no better code. In a typed call it sees 0 and no error at all. Better reporting is P1.07.
- Godot exits with 0 even if an extension fails to load. Check the output, not only the exit code.
