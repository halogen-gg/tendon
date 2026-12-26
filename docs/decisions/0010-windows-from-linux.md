# 10. Windows games from Linux

Status: in 1.7.0. Date: 2026-12-26

## Problem

Blood on Linux can compile for Windows, and Clang's linker can link it. What is missing are the libraries that say which
function is in which part of Windows, and a little code that Microsoft links into every library. On Windows both come with
Visual Studio and the Windows SDK.

## Decision

We make them ourselves, each time a game is built, which takes 0.1 seconds. `tools/windows` holds

- one list of names for each Windows library, such as `kernel32.def`. The linker turns a list into a library to link with
- `start.c`, 47 lines: the function Windows calls when it loads a library, the table for thread-local values, and
  `printf` and `snprintf`, which Windows only has in a more general form

This is the only C outside of the tests. Blood can't express a table in a section with a given name, or a function with a
variable number of arguments. The step `inventory` allows C in this folder only.

The lists have every Windows function that Blood 0.0.23's standard library names, plus those that the compiler itself uses. On
Windows the gate checks that all of them exist.

Everything comes from libraries that are part of Windows. We tested it on Windows 11. The C functions are taken from `ucrtbase.dll`.

## On Windows too

A library linked with Microsoft's files needs `VCRUNTIME140.dll`, for `memcpy`, `longjmp` and a few more. It isn't part of Windows:
players get it with the Visual C++ Redistributable, or not at all. `ucrtbase.dll` has the same functions. So a build on Windows puts
one of our lists, `vcruntime.def`, before Microsoft's libraries. Everything else still comes from those.
If a package brings C or C++ code that needs something else from `VCRUNTIME140.dll`, as C++ exceptions do, the game needs that file again. Our file is called
`tendon_vcruntime.lib`, because the linker takes two libraries with one name for the same, and then C code didn't link.

Against 1.6.0, none of the 11 benchmarks changed measurably on Windows, and a running game no longer loads that file.

## Not chosen

- **Microsoft's files**, which tools such as xwin download. Everybody would have to accept Microsoft's terms, and we found no clear
  statement that they allow this use
- **MinGW-w64's libraries**. Not tried. They would be a download and another licence to pass on, for about 180 names

## Limits

- A package with C code that includes a header such as `stdio.h` can't be built this way, because there are no Windows headers. A game
  can't call C code from its callbacks anyway, on any system
- After an update of Blood, a function may be missing from the lists. Then linking fails and names it
- `__chkstk` comes from `ntdll.dll`, which has had it for a long time, but Microsoft doesn't document it

## Evidence

The step `from Linux` exports a game and the nodes project on Linux, for each Godot version, and runs them on Windows: 434 checks and
21,000 random calls each. Before that, the libraries for herd and starlings, built the same way, passed their 37 and 29 checks. Building
twice gives the same file.
