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

## Result of the first round

Date: 2026-12-23. Numbers are in [the benchmarks](../benchmarks/README.md).

The guard around each callback costs about 8 ns, on a call that takes 12 ns in C. We tried the three
ideas below on both systems, measuring each on its own:

| Idea | Gain on a typed call | Kept |
|---|---|---|
| Look up thread-local values less often | none | no |
| Save fewer registers than `setjmp` | none on Windows, 0.5 ns on Linux | no |
| LLVM's built-in version of `setjmp` | none on Windows, up to 1 ns on Linux | no |
| No guard where Blood proves nothing can trap | 8 to 10 ns | yes |

Saving registers is cheap. The cost comes from how a function that may return twice has to be compiled.

`patches/blood/0001-trap-free-callbacks.patch` teaches the proof about plain loads and stores, the
thread id, named constants, and calls through a function pointer that was checked against zero. The
last part matters: Blood traps when such a pointer is null, so an unchecked one keeps the guard.

**How to use it.** Blood's proof can't see into other functions, so a guard-free callback has to be
written as one flat body. It handles only the normal case, and passes anything else, such as a stale
handle, on to a guarded callback that reports it. `ptrcall_simple` in `probes/node` is the pattern the
generator will follow. The gate fails if its guard comes back.

**What's left.** Ordinary methods call helpers, so they stay guarded. Letting the proof see those
helpers is the next thing to try, but it changes how Blood splits a library into units. In an
early test, before the patch checked for null function pointers, writing our benchmark's `_process` as
one flat body brought it to about 5% behind C on Linux. We left that out of the results, because nobody
would write a game that way.

On Windows we also turned on `--lto thin`, which Blood already uses by default on Linux. It saves about
3 ns per call.

## Properties without a guard

Date: 2026-12-23

The generator now writes the pattern from `ptrcall_simple` for every property that lives in a node's struct.
Setting one went from 3.2 times the cost of C to 1.2 times, and reading one from 2.2 to 1.05 times.
GDScript reaches properties through the untyped entry point even on a typed variable, so both entry
points needed it.

Blood follows a null check only while each step has one way in. An `if` expression in the getter of a `bool`
was enough to bring the guard back, without any error. The gate now checks for that in a project with every
kind of property. Blood also gives up after 64 functions, so a very large project may get the guard back.
Its properties then still work, only slower.

Methods keep the guard, because game code can fail. We tried two more things on Windows and dropped both:

| Idea | A typed call before | After |
|---|---|---|
| Inline the checks into the guarded function | 30.2 ns | 32.6 ns |
| Leave only one call inside the guard | 29.0 ns | 29.8 ns |

An almost empty method therefore costs about 2.4 times as much as in C, above the target of 2. In P1.09 the
guard alone brought a method written by hand to 24.9 ns, twice C, so getting below 2 needs a cheaper guard.

## Where the rest of a method call goes

Date: 2026-12-24

The checks before a method returned an `Option`. Its fields were written one by one and read back in one larger
piece right after, and a processor has to wait for that. They now return a plain struct. Median ns per call, the
versions in turns, 5 runs each on Windows and 2 on Linux:

| | System | Before | After | C |
|---|---|---|---|---|
| Script calls a method | Windows | 28.8 | 26.4 | 12.3 |
| | Linux | 29.1, 29.5 | 27.2, 27.0 | 12.5 |
| The same, with an argument | Windows | 28.7 | 25.9 | 11.5 |
| | Linux | 28.3, 29.5 | 26.4, 26.3 | 11.7 |
| The same, on an untyped variable | Windows | 43.1 | 35.9 | 22.8 |
| | Linux | 43.8, 45.0 | 36.5, 36.4 | 23.0 |

A typed call is still above twice the time of C. Moving 10,000 nodes didn't change measurably on Windows. We didn't
compare that on Linux.

To see what is left, we took steps out of the finished Windows library, for measuring only. Of 26.5 ns, about 12 are
what the same call takes in C, with the loop around it. The rest:

| Step | ns |
|---|---|
| Our checks before the guard, compared with those in C | 4 |
| The guard, of which `setjmp` is 2 | 8 |
| The method, with the check that its node still exists | 2.5 |

Most of the guard is Blood saving the state of its memory. It saves less for functions that can't allocate or call
Godot. With a guarded function for simple methods only, a call took 24.2 ns instead of 27.3 in the same run. That needs
one more exported function per method, and helps only methods that do nothing but arithmetic. Not done.

## Method calls, once more

Date: 2026-12-25

We built versions that return early at one point after another, or without parts of the guard, for measuring only, and
ran them in turns on Linux. Of 27.2 ns for a typed call that does nothing, where C needs 12.5:

| Step | ns |
|---|---|
| Godot, calling a function that returns at once | 11.6 |
| Finding the node and checking its handle, class and thread | 2.9 |
| Marking it as running | 1.3 |
| The guard | 5.7 |
| The second function that the guard needs | 2.0 |
| Entering, choosing the method, running it, checking that the node still exists | 3.7 |

No step stands out, and each one protects something. Within the guard, `setjmp` and saving the state of Blood's memory
are 1 to 3 ns each. Leaving out any of the other parts alone changed nothing we could measure.

We tried two things that keep all checks, and dropped both:

| Idea | Linux | Windows |
|---|---|---|
| Load what only a failed call needs after the failure | 27.5 to 27.0 | |
| That, and the last check inline | 27.5 to 27.0 | 27.3 to 27.6 |

A method works on a copy of the node's state, so that a trap changes nothing. That costs little: 1.5 ns more with 128
bytes more state, 5.5 with 512, and 20 with 2,048.

So a call costs about 15 ns more than in C, or 0.15 ms for 10,000 calls. We leave it there. Going lower means changing
how Blood saves its state for a guard, or a guarded function for each method.

## Where the time to make and free a node goes

Date: 2026-12-25

1.4 needs 1.6 times as long as C to make a node and free it. To see why, we built versions with single steps left out, for
measuring only, and ran them in turns on Windows. About 115 of 315 ns are ours:

| Step | ns | Now |
|---|---|---|
| The guards, one for each half | 34 | one: freeing a simple node has none |
| A block of memory for the state, which the C version doesn't have | 27 | used again |
| Two times the lock that other threads need | 19 | as before |
| Finding out what this thread uses | 9 | not on the main thread |
| Properties that Godot keeps, for a class without any | 8 | skipped |
| Looking up the classes above, and the notification | up to 8 | partly |

The two guards are an estimate, from the version written by hand in Blood. Median ns per node, all three in turns:

| | System | 1.4.0 | After | C |
|---|---|---|---|---|
| Each node freed right away | Windows | 315 | 262 | 204 |
| | Linux | 207 | 180 | 126 |
| 500 made, then all freed | Windows | 342 | 294 | 241 |
| | Linux | 261 | 215 | 182 |
| 5,000 made, then all freed | Windows | 502 | 314 | 249 |
| | Linux | 266 | 234 | 189 |

- A class keeps up to 4 MiB of freed blocks, for the main thread only, so they need no lock. More are given back to
  Godot. A first version kept 1,024 blocks, and 5,000 nodes gained next to nothing: 385 ns in a run where C needed 248.
  With no limit it was 309. Making 64 blocks at once, so that they are next to each other, changed nothing, so each
  node still has its own.
- `tendon_free` handles simple nodes itself: the main thread's, without kept properties, buffers or a lock. All others go
  to the guarded function as before. Blood follows a check for null only inside one function, so the calls of the lock are
  in the generated code and not in a helper. The gate fails if the guard comes back.
- Making a node keeps its guard, because it runs the game's `new`.

## Where the time to move nodes goes

Date: 2026-12-25

Moving 10,000 nodes takes 1.3 to 2.1 times as long as in C. We added methods and classes that do only some of the steps to a
copy of the benchmark, and ran them in turns in one process, 5 times 20 trials on each system. All numbers are ns per node.
There are four times as many nodes in memory as in the benchmark, so they are a little higher than there.

One call per frame that moves every node:

| Step | Windows | Linux | C does it |
|---|---|---|---|
| Godot makes the list of children | 6.0 | 5.8 | no |
| We read the ids from it | 4.8 | 3.2 | no |
| We copy them to a list of `Node` | 8.5 | 1.4 | no |
| The cast: finding the object | 4.4 | 4.3 | no |
| The cast: asking Godot for its class | 9.5 | 6.3 | no |
| The arithmetic, with the places and speeds from a property and back | 6.9 | 3.8 | from its own memory: 2.8 and 3.0 |
| What is left, mostly `set_position` | 97 | 24 | about 87 and 19 |
| **All** | **137** | **49** | **90 and 22**, from the benchmark |

So most of the gap is not the cost of calls. It is finding the nodes: 33 ns on Windows and 21 on Linux. C keeps a list of its
objects from the start and never asks. A game in Blood can't do that today, because the state of a class has to be `Copy` and
can't hold a `Vec`.

`_process` on every node:

| Class | Windows | Linux |
|---|---|---|
| Does nothing | 41 | 30 |
| Reads its position | 54 | 36 |
| Moves, and keeps its position itself, as C does | 131 | 49 |
| Moves, and reads its position from Godot, as in the benchmark | 144 | 49 |

Here the callback itself is the largest part of the gap. In C, the benchmark with `_process` takes about 11 ns longer than the
one with a single call on Windows, and 5 (1.4.1) or 11 (1.4.2) on Linux. That includes Godot's work, so ours costs roughly
20 to 30 ns more.
[Method calls](#method-calls-once-more) have the same guard and checks.

- The second list can go without changing anything for games. Done, see below.
- `object_cast_to` might be a faster cast, but Godot deprecated it in 4.7 and says to use `is_class`, as we do.
- Without looking for the nodes, a single call would take about 104 ns on Windows and 28 on Linux. That is a subtraction,
  not a measurement, and still behind C.

## Lists of nodes are read once

Date: 2026-12-25

A method that returns a list of objects, such as `get_children`, read all ids into one list and copied them into another. It
now fills the second one directly. Ns per node, old and new in turns:

| | Windows | Linux |
|---|---|---|
| `get_children` for 10,000 nodes | 20.5 to 12.9 | 10.4 to 9.0, from the steps above |
| One call per frame that moves every node, 9 runs each | 136 to 131 | 48.7 to 47.3 |

In the same runs, the arithmetic alone took 8.8 instead of 6.8 ns on Windows, though its code is the same. It isn't slower:
run on its own, or before the others, it takes the same time with both versions (9.1 and 9.4, 8.7 and 8.4). Windows takes
large blocks back when they are freed, and the next list then pays for new pages. Before, the additional list happened to
leave enough memory behind for what ran after it. We counted 135 page faults per frame before and 82 now when moving
every node, and 29 and 44 for the arithmetic after it. The next section fixes this.

## Large blocks stay for the next list on Windows

Date: 2026-12-25

A list a class keeps is read into new memory in every frame and dropped again. Windows gives the pages of a large block
back at every free, so the next frame pays for new ones. On Linux, Blood tells the C library to keep them. For
Windows it had nothing.

`patches/blood/0002-keep-large-blocks.patch` lets each thread keep up to four freed blocks of 16 KiB to 1 MiB, and use them
again for a block of at least half their size. Ns per node for 10,000 nodes on Windows, median of 6 runs each, in turns:

| | 1.4.2 | Without the patch | With it |
|---|---|---|---|
| Only the arithmetic, one call per frame | 6.9 | 8.5 | 4.0 |
| One call per frame that moves every node | 135 | 132 | 122 |
| Godot calls `_process` on every node | 136 | 133 | 134 |

- **It costs memory:** 4 MiB at most for each thread that uses large lists, until the thread ends.
- **After a reload in the editor**, the old library stays loaded ([decision 7](0007-reload.md)), and now up to 4 MiB of such
  blocks with it. That only happens if classes that run in the editor use large lists.
- **Freeing a kept block twice traps**, as with small blocks. Blood's checked modes keep nothing.
- Blood can't test traps on Windows: `expect_trap` returns without doing anything there. We tested the check behind it
  directly, and saw it trap in a run by hand.

We also tried to store lists in place, without asking Godot. That helped small lists, but not this. See the next section.

## Packed arrays are read and stored in place

Date: 2026-12-25

`Crowd.places(me)` used to be `Object.get`, and `set_places` was `Object.set`. Godot then looked for the property by name and
called our getter. Now Blood finds the array itself, through the table that [lists of nodes](0008-lists.md) use, and writes
into the memory that is there. If a script holds the same array, Godot copies it first. Ns for a `Vector2` array, 1.5.0 and
now, in turns:

| Items | Read, Windows | Store, Windows | Read, Linux | Store, Linux |
|---|---|---|---|---|
| 4 | 134 to 32 | 202 to 62 | 107 to 35 | 117 to 45 |
| 100 | 157 to 53 | 217 to 72 | 127 to 51 | 128 to 54 |
| 1,000 | 285 to 175 | 363 to 160 | 238 to 141 | 271 to 140 |
| 10,000 | 1,421 to 1,316 | 2,579 to 1,526 | 1,447 to 1,421 | 2,474 to 1,526 |

- **The table grows.** With 1,024 chains for any number of lists, reading from 50,000 nodes in turn took 838 ns instead of the
  396 in 1.5.0. With at least as many chains as lists it takes 202, and 354 in 1.5.0 in the same run.
- **It costs something:** a node with two such properties takes up to 18% longer to make and up to 13% longer to free. Other
  classes don't change.
- **What Godot refuses is still refused.** If this thread may not use the object, or not yet, the old way through Godot is taken.
- Text, `Array`, `Dictionary` and `PackedStringArray` still go through Godot.
- In a trial, `_process` on every node was 3.5% slower on Linux, though its machine code was the same. An unused function
  added to the old version moved it by up to 2.8%. In the final build the two are equal.

## Linux libraries built on Windows

Date: 2026-12-25

The same sources, built for Linux on Windows and on Linux, and run on Linux in turns: calls take 27.7 ns with both, and
making and freeing a node 175 and 180 ns. So exporting for Linux from Windows costs no speed here. We didn't compare
whole games.

## No bulk calls

Date: 2026-12-23

We planned functions that send many changes to Godot at once, such as setting the position of a whole list
of nodes. We measured first and left them out. Godot has no such call for nodes, so a bulk function could only
save our part of each call. A whole typed call that does little in Godot takes about 12 ns on Windows, out of
149 ns to move a node. What did cost time was reading lists of nodes and casting them, and that is fixed for
all code.

Vector math is in Blood, because asking Godot for it would cost a call each time. It gives the same bits as
Godot, checked with 2,000 random vectors. Functions with a sine or arc tangent are close, not identical.

## Where we started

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

- Both systems need a compiler we build ourselves. On Linux, the official one builds it.
- Building it in WSL needs more than 8 GB of memory. With less, Windows can do the heavy half.
- Each patch needs a reason, a before and after measurement, Blood's own tests for that area, and a
  passing Tendon gate on both systems. The lock file records the patch and compiler hashes.
- A patch that doesn't measurably help is dropped.
