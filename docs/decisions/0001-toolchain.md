# 1. Pin Blood 0.0.19 and build it ourselves on Windows

Date: 2026-12-22

## Decision

- Use Blood 0.0.19 at commit `2d107f1` on both systems.
- On Linux, use the official archive. (Since [decision 3](0003-performance.md) it only builds our
  patched compiler.) On Windows, bootstrap the same commit, since there is no
  official build.
- Use LLVM 21.1.8 on Windows, the version upstream's own Windows CI uses.
- Emit the Windows seed from the compiler's own packages only, as upstream CI does. The documented
  `blood load .` checks the whole source tree and needs much more memory.
- Python is for running checks. It never ships and never does the generator's work.

## Things we learned about Blood 0.0.19

- Code under a directory named `tests/` counts as test code, and `blood build` can't see its exports.
  Our compiler checks live in `probes/` for that reason.
- A struct that contains a `CFn` can't be a `mut` parameter of an `@export`. It has to cross as
  `std.ffi.MutPtr<T>`. Godot's initialization struct has this shape.
- A trap inside an exported function returns zero to C and sets `blood_cdylib_last_trap()`. The
  library keeps working afterwards.
