# 3. Aim to beat C on real work, and patch Blood if that's what it takes

Date: 2026-12-22

## Decision

- **The goal:** on a realistic workload, a Tendon extension is faster than the same extension in C.
- **Single calls** keep the existing target of at most twice the cost of C. Cheaper is better.
- **Crash protection stays.** A bug in a Blood method fails that call and Godot keeps running. We make
  the protection cheaper; we don't offer a mode without it. It may be left out only where the compiler
  proves the callback can't fail.
- **We may patch Blood.** Patches are small files in this repo, applied to the pinned source, and
  offered upstream.
- **It's a goal, not a gate.** Phases can pass without it. If we miss it, we publish the gap and the
  reason, and keep working on it.

## Where we start

A typed call costs 2.2 to 2.6 times the C version, without the loop around it
([baseline](../benchmarks/README.md)). In a quick experiment on Windows, removing all of our own checks
left a typed call with an argument at about 2.5 times. So most of the cost is not in our runtime. The
likely source is the wrapper Blood puts around every callback, but we haven't profiled it yet.

That wrapper isn't a bug. It is what stops a trap from unwinding through Godot. From reading
`compiler/llvm/unit/export.blood` in Blood 0.0.19, these parts look worth measuring:

- It calls `setjmp` every time, although traps are rare. A smaller save, limited to what our own
  recovery needs, may be enough.
- It looks up several thread-local values one by one.
- Blood already leaves the wrapper out when it can prove a function can't trap, but simple raw pointer
  reads don't seem to pass that proof. A better proof would cover generated getters and setters.

None of these is known to work yet.

## A fair comparison

- Blood, C and GDScript do the same work and check the same result.
- Blood targets CPUs with AVX2 (x86-64-v3). The C build must use the same level. The P0 baseline
  didn't, so it has to be measured again before any claim.
- Workload, sizes and flags are fixed before optimizing, and every result is published.
- C has no crash protection. We say so next to the numbers instead of adjusting them.

## What patching costs

- Both systems need a compiler we build ourselves. Linux and CI use the official download today.
- Emitting the Windows compiler needed WSL's memory limit raised to 14 GB. A patched build may too.
- Each patch needs a reason, a before and after measurement, Blood's own tests for that area, and a
  passing Tendon gate on both systems. The lock file records the patch and compiler hashes.
- A patch that doesn't measurably help is dropped.
