# 1. Pin Blood and build it ourselves

Date: 2026-12-22, moved from Blood 0.0.19 to 0.0.21 and then 0.0.22 on 2026-12-24, to 0.0.23 on 2026-12-25, and to 0.0.29 on 2027-01-01

## Decision

- Use Blood 0.0.29 at commit `e81cbcb` on both systems. We started on 0.0.19. 0.0.21 fixed ways
  to break memory safety in Blood's ownership checker, and it has an official Windows build. 0.0.23 fixes
  loops that computed wrong results in 0.0.21 and 0.0.22. The smoke probe has one of them.
- Use the official archives only to build our patched compiler, see [decision 3](0003-performance.md).
- Use LLVM 21.1.8 on Windows, the version upstream's own Windows CI uses.
- Build from the compiler's own packages only, as upstream CI does. The documented `blood load .` checks
  the whole source tree and needs much more memory.
- Python is for running checks. It never ships and never does the generator's work.

## Things we learned about Blood

- Since 0.0.23, Blood keeps what it built in a folder of the user, with a part for each workspace that nothing ever
  deletes. The gate builds in new temporary folders every time, so each run has a cache of its own that goes with it.
- Code under a directory named `tests/` counts as test code, and `blood build` can't see its exports.
  Our compiler checks live in `probes/` for that reason.
- A struct that contains a `CFn` can't be a `mut` parameter of an `@export`. It has to cross as
  `std.ffi.MutPtr<T>`. Godot's initialization struct has this shape.
- A trap inside an exported function returns zero to C and sets `blood_cdylib_last_trap()`. The
  library keeps working afterwards.
