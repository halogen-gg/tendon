# Benchmarks

Written by `python tools/bench.py --record NAME`. Each file holds every trial, the exact versions and
the hash of the sources.

## 1.9.0: no clear change

`1.9.0` repeats both suites, with 1.8.0 built again and measured in the same sitting. Median (95th percentile), and the change since 1.8.0:

| | System | Blood SDK | C by hand | SDK / C | Since 1.8.0 (95% range) |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 298 (343) ns | 275 (352) ns | 1.09× | -0.3% (-1.3 to +2.4) |
|  | Linux | 181 (201) ns | 168 (179) ns | 1.08× | -1.1% (-2.1 to 0.0) |
| Read a property | Windows | 22.4 (27.7) ns | 21.8 (26.1) ns | 1.03× | +0.4% (-1.5 to +3.5) |
|  | Linux | 22.4 (24.1) ns | 22.2 (24.7) ns | 1.01× | +0.6% (-3.0 to +1.7) |
| Set a property | Windows | 17.8 (24.4) ns | 14.1 (15.2) ns | 1.26× | +1.3% (-2.0 to +5.0) |
|  | Linux | 16.5 (17.6) ns | 13.8 (18.3) ns | 1.19× | -1.2% (-3.1 to +0.7) |
| Make and free a node | Windows | 267 (350) ns | 206 (248) ns | 1.30× | -0.1% (-1.3 to +5.7) |
|  | Linux | 172 (185) ns | 122 (130) ns | 1.41× | +1.7% (-2.2 to +3.6) |
| Script calls a method | Windows | 27.0 (35.8) ns | 12.5 (21.5) ns | **2.15×** | -0.3% (-2.4 to +0.8) |
|  | Linux | 27.6 (29.3) ns | 12.6 (13.5) ns | **2.19×** | +0.7% (-0.8 to +1.1) |
| The same, with an argument | Windows | 26.1 (35.2) ns | 11.3 (16.2) ns | **2.30×** | 0.0% (-1.3 to +1.4) |
|  | Linux | 26.5 (27.7) ns | 11.7 (12.7) ns | **2.26×** | -1.4% (-3.4 to 0.0) |
| The same, on an untyped variable | Windows | 37.4 (50.4) ns | 22.9 (31.1) ns | 1.63× | 0.0% (-3.3 to +1.3) |
|  | Linux | 37.5 (39.7) ns | 23.4 (25.6) ns | 1.60× | +0.1% (-2.2 to +1.0) |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C | Since 1.8.0 (95% range) |
|---|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 140 ns | 100 ns | 293 ns | 1.40× | +4.0% (+3.1 to +12.0) |
|  | Linux | 44 ns | 28 ns | 144 ns | 1.61× | +0.2% (-2.5 to +2.1) |
| One call per frame moves every node | Windows | 122 ns | 88 ns | 197 ns | 1.39× | +1.2% (-4.2 to +2.5) |
|  | Linux | 46 ns | 22 ns | 112 ns | **2.07×** | +2.7% (0.0 to +6.2) |
| Only the arithmetic, one call per frame | Windows | 3.8 ns | 2.9 ns | 71 ns | 1.33× | +0.4% (-0.4 to +7.2) |
|  | Linux | 3.4 ns | 3.0 ns | 71 ns | 1.14× | -0.3% (-4.4 to +1.6) |

The range for Godot's calls to `_process` on every node doesn't include 0 on Windows. Four more runs of that suite gave +4.7, +3.0, +5.7
and +4.9%, so we first wrote here that they are probably about 4% slower. Two runs that compared 1.9.0 with itself gave -5.9 and -0.4%.

A closer look on 27 December 2026 doesn't confirm the 4%. We timed exported games of both versions in random order, with 20 to 40 rounds
instead of 6:

| Rounds | 1.9.0 since 1.8.0 | The same 1.8.0 twice |
|---|---|---|
| 20 | +2.1% (-1.4 to +4.3) | -0.6% (-3.4 to +1.4) |
| 40 | +1.8% (-1.5 to +3.6) | +1.2% (-3.8 to +6.7) |
| 24, with four copies of each | +1.3% | between -0.7 and -0.1% |
| 30, with two copies of each | -0.1% (-4.2 to +2.8) | -1.1% (-4.7 to +1.9) |

So it's 2% at most, and may be nothing. The function in our library that Godot calls for this runs the same instructions in both versions.
Only its address and the place of a few fields differ. The version after 1.9.0, where that function is the same again but at another
address, gave -0.2, +1.0 and -2.7%. There is nothing in the code to fix. We don't know why the five short runs agreed on more.

Nothing else shows a clear change. Moving every node with one call per frame gave between -4.7 and +17.2% in those four runs, but in the worst
one C by hand was slower too. Typed arrays and dictionaries aren't part of these suites; [decision 4](../decisions/0004-nodes.md#arrays-and-dictionaries)
has their cost.

The goal of beating C is still not met.

## 1.8.0: no change

`1.8.0` repeats both suites, with 1.7.0 built again and measured in the same sitting. The SDK was 8 to 23% slower than on the day of
1.7.0's own numbers below, C too, so only the numbers within one table can be compared. Median (95th percentile), and the change since 1.7.0:

| | System | Blood SDK | C by hand | SDK / C | Since 1.7.0 (95% range) |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 337 (386) ns | 310 (383) ns | 1.09× | -1.2% (-2.4 to +1.2) |
|  | Linux | 214 (247) ns | 195 (226) ns | 1.10× | +0.7% (-2.2 to +3.5) |
| Read a property | Windows | 24.8 (27.4) ns | 24.1 (27.7) ns | 1.03× | +0.4% (-1.1 to +3.2) |
|  | Linux | 26.4 (29.9) ns | 25.2 (27.5) ns | 1.05× | +1.1% (-0.4 to +4.8) |
| Set a property | Windows | 19.6 (23.0) ns | 16.2 (20.2) ns | 1.21× | +0.5% (-3.3 to +1.8) |
|  | Linux | 19.5 (23.3) ns | 16.4 (18.5) ns | 1.19× | +1.8% (-1.5 to +3.6) |
| Make and free a node | Windows | 294 (463) ns | 231 (278) ns | 1.27× | -0.4% (-3.6 to +1.8) |
|  | Linux | 197 (230) ns | 141 (172) ns | 1.40× | +1.6% (-0.9 to +3.9) |
| Script calls a method | Windows | 29.4 (32.4) ns | 13.6 (15.9) ns | **2.16×** | +0.6% (-1.0 to +1.6) |
|  | Linux | 31.6 (34.0) ns | 14.5 (16.4) ns | **2.18×** | +0.1% (-0.4 to +2.8) |
| The same, with an argument | Windows | 28.6 (32.7) ns | 12.5 (14.4) ns | **2.28×** | -0.6% (-1.2 to +1.7) |
|  | Linux | 30.7 (33.5) ns | 13.2 (15.0) ns | **2.32×** | +0.4% (-0.8 to +2.1) |
| The same, on an untyped variable | Windows | 40.9 (47.8) ns | 25.4 (28.8) ns | 1.61× | +0.2% (-2.7 to +1.8) |
|  | Linux | 43.7 (46.8) ns | 27.5 (29.7) ns | 1.59× | +0.5% (-1.3 to +3.2) |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C | Since 1.7.0 (95% range) |
|---|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 163 ns | 118 ns | 351 ns | 1.38× | +1.2% (-10.5 to +7.1) |
|  | Linux | 56 ns | 32 ns | 177 ns | 1.76× | -2.5% (-16.1 to +5.6) |
| One call per frame moves every node | Windows | 140 ns | 105 ns | 229 ns | 1.33× | -0.8% (-5.9 to +7.3) |
|  | Linux | 54 ns | 25 ns | 141 ns | **2.14×** | -0.6% (-3.9 to +0.9) |
| Only the arithmetic, one call per frame | Windows | 4.1 ns | 3.1 ns | 79 ns | 1.34× | -0.4% (-2.1 to +1.7) |
|  | Linux | 3.8 ns | 3.3 ns | 86 ns | 1.14× | +0.5% (-3.0 to +6.6) |

All 22 ranges include 0. That was expected: classes as types only add a check where a game stores or returns such an object, which these
suites don't do.

The goal of beating C is still not met.

## 1.7.0: as fast as before

`1.7.0` repeats both suites. For the first time each file also has 1.6.0, built again and measured in the same sitting, so the
change is no longer mixed with that of the machine. Median (95th percentile), and the change since 1.6.0:

| | System | Blood SDK | C by hand | SDK / C | Since 1.6.0 (95% range) |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 296 (311) ns | 278 (293) ns | 1.07× | +0.1% (-0.9 to +0.8) |
|  | Linux | 189 (202) ns | 174 (188) ns | 1.09× | +0.6% (-1.1 to +2.5) |
| Read a property | Windows | 22.3 (33.7) ns | 21.8 (23.1) ns | 1.02× | -0.2% (-0.7 to +1.2) |
|  | Linux | 23.1 (24.1) ns | 22.4 (34.1) ns | 1.03× | 0.0% (-0.3 to +0.7) |
| Set a property | Windows | 17.5 (18.2) ns | 14.3 (14.9) ns | 1.22× | -0.6% (-1.8 to +2.7) |
|  | Linux | 17.1 (17.9) ns | 14.4 (15.9) ns | 1.18× | -0.1% (-0.9 to +1.7) |
| Make and free a node | Windows | 264 (275) ns | 208 (220) ns | 1.27× | -0.6% (-2.9 to +2.0) |
|  | Linux | 174 (187) ns | 127 (139) ns | 1.37× | -0.5% (-3.1 to +0.6) |
| Script calls a method | Windows | 26.6 (27.3) ns | 12.4 (13.0) ns | **2.15×** | -0.5% (-1.2 to +1.0) |
|  | Linux | 28.2 (29.3) ns | 13.0 (13.8) ns | **2.17×** | -0.3% (-0.9 to +0.3) |
| The same, with an argument | Windows | 25.9 (26.7) ns | 11.4 (12.1) ns | **2.27×** | +0.1% (-1.0 to +2.1) |
|  | Linux | 27.3 (28.3) ns | 12.0 (12.8) ns | **2.27×** | -0.4% (-1.1 to 0.0) |
| The same, on an untyped variable | Windows | 37.0 (37.9) ns | 22.9 (23.9) ns | 1.62× | -0.4% (-1.2 to +1.3) |
|  | Linux | 38.3 (39.8) ns | 24.2 (25.1) ns | 1.58× | +0.3% (-1.7 to +1.3) |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C | Since 1.6.0 (95% range) |
|---|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 133 ns | 100 ns | 280 ns | 1.33× | +0.2% (-2.9 to +1.2) |
|  | Linux | 47 ns | 27 ns | 152 ns | 1.74× | +1.3% (-4.0 to +13.5) |
| One call per frame moves every node | Windows | 118 ns | 88 ns | 191 ns | 1.34× | +0.8% (-2.0 to +2.4) |
|  | Linux | 45 ns | 22 ns | 117 ns | **2.10×** | 0.0% (-4.8 to +2.9) |
| Only the arithmetic, one call per frame | Windows | 3.8 ns | 2.8 ns | 72 ns | 1.33× | -0.3% (-2.9 to +0.5) |
|  | Linux | 3.4 ns | 3.1 ns | 75 ns | 1.12× | +1.0% (-3.2 to +4.1) |

All 22 ranges include 0, so we see no change. That matters most on Windows, where copying memory and the jump after a trap now come
from [another library](../decisions/0010-windows-from-linux.md#on-windows-too). Functions for other classes and several results of
a job aren't part of these suites; [decision 9](../decisions/0009-functions.md) has the cost of the functions.

The goal of beating C is still not met.

## 1.6.0: lists of numbers in place, and jobs that can say they failed

`1.6.0` repeats both suites. Only the arithmetic and the one call per frame read lists of numbers, with 10,000 items, where
reading them in place saves little. What it saves for small ones is in
[decision 3](../decisions/0003-performance.md#packed-arrays-are-read-and-stored-in-place).
Median (95th percentile), and the change since 1.5.0:

| | System | Blood SDK | C by hand | SDK / C | Since 1.5.0 |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 300 (309) ns | 283 (291) ns | 1.06× | +1% |
|  | Linux | 186 (216) ns | 176 (198) ns | 1.06× | +3% |
| Read a property | Windows | 22.3 (23.4) ns | 21.8 (22.7) ns | 1.02× | +2% |
|  | Linux | 23.4 (27.5) ns | 22.0 (24.5) ns | 1.06× | +3% |
| Set a property | Windows | 17.5 (18.3) ns | 14.3 (14.6) ns | 1.23× | -1% |
|  | Linux | 17.1 (22.6) ns | 14.6 (21.4) ns | 1.17× | +4% |
| Make and free a node | Windows | 272 (277) ns | 209 (222) ns | 1.30× | +3% |
|  | Linux | 175 (204) ns | 130 (159) ns | 1.34× | +4% |
| Script calls a method | Windows | 26.9 (27.3) ns | 12.6 (13.0) ns | **2.13×** | 0% |
|  | Linux | 28.6 (29.8) ns | 12.8 (14.3) ns | **2.23×** | +5% |
| The same, with an argument | Windows | 26.1 (26.8) ns | 11.4 (11.8) ns | **2.29×** | 0% |
|  | Linux | 27.5 (28.8) ns | 11.9 (13.8) ns | **2.31×** | +4% |
| The same, on an untyped variable | Windows | 37.1 (38.0) ns | 22.9 (23.7) ns | 1.62× | 0% |
|  | Linux | 38.7 (40.9) ns | 24.2 (25.9) ns | 1.60× | +5% |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C | Since 1.5.0 |
|---|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 142 ns | 106 ns | 296 ns | 1.34× | +3% |
|  | Linux | 46 ns | 27 ns | 148 ns | 1.70× | -5% |
| One call per frame moves every node | Windows | 126 ns | 94 ns | 204 ns | 1.33× | +2% |
|  | Linux | 45 ns | 22 ns | 117 ns | **2.08×** | -6% |
| Only the arithmetic, one call per frame | Windows | 3.9 ns | 2.9 ns | 73 ns | 1.35× | -4% |
|  | Linux | 3.4 ns | 3.0 ns | 74 ns | 1.15× | -7% |

The single calls on Linux took 3 to 5% longer. C, which didn't change, took 1 to 7% longer too, except for reading a
property. We checked this later, and it is the machine and not Tendon: the two versions had been measured on different days.
Moving nodes on Linux was faster for every version, GDScript included.

For the check, we built both versions again and ran them in turns, 20 rounds in random order, with a second copy of 1.6.0 to see how
much two identical games differ. Median change, with its 95% interval:

| On Linux | 1.6.0 against 1.5.0 | 1.6.0 against its copy |
|---|---|---|
| Script calls a method | +0.3% (-0.1 to +0.9) | -0.8% (-1.0 to 0.0) |
| The same, with an argument | -0.1% (-0.7 to +0.2) | +0.3% (-0.2 to +1.4) |
| The same, on an untyped variable | +0.1% (-0.8 to +1.3) | -0.1% (-0.7 to +0.4) |

The other single calls changed by at most 1.2%, all within the noise. Godot makes a typed call through `tendon_ptrcall` and
`tendon_guarded_ptrcall`, and their machine code is the same in both versions. So "since" in these tables can be off by 5% or more either way. `tools/bench.py`
now [measures the last release too](../toolchain.md#benchmarks), in the same sitting.

The goal of beating C is still not met.

## 1.5.0: lists of nodes, and Blood keeps large blocks

`1.5.0` repeats both suites, with [a second patch for Blood](../decisions/0003-performance.md#large-blocks-stay-for-the-next-list-on-windows)
that only changes Windows. The benchmark still asks Godot for the nodes in every frame, as before. What a list saves is in
[decision 8](../decisions/0008-lists.md). Median (95th percentile), and the change since 1.4.2:

| | System | Blood SDK | C by hand | SDK / C | Since 1.4.2 |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 297 (418) ns | 276 (434) ns | 1.07× | +2% |
|  | Linux | 180 (191) ns | 167 (187) ns | 1.08× | -1% |
| Read a property | Windows | 22.0 (30.1) ns | 22.2 (27.3) ns | 0.99× | 0% |
|  | Linux | 22.6 (25.5) ns | 24.6 (27.9) ns | 0.92× | -1% |
| Set a property | Windows | 17.7 (23.3) ns | 14.3 (21.2) ns | 1.24× | +1% |
|  | Linux | 16.4 (17.2) ns | 14.1 (17.8) ns | 1.16× | -2% |
| Make and free a node | Windows | 265 (332) ns | 206 (237) ns | 1.28× | 0% |
|  | Linux | 168 (174) ns | 122 (132) ns | 1.38× | -3% |
| Script calls a method | Windows | 26.9 (43.0) ns | 12.7 (19.5) ns | **2.12×** | 0% |
|  | Linux | 27.4 (29.1) ns | 12.6 (13.5) ns | **2.17×** | -2% |
| The same, with an argument | Windows | 26.1 (30.1) ns | 11.5 (13.9) ns | **2.27×** | +2% |
|  | Linux | 26.5 (27.2) ns | 11.7 (12.1) ns | **2.26×** | -2% |
| The same, on an untyped variable | Windows | 37.2 (52.0) ns | 23.5 (32.8) ns | 1.58× | +2% |
|  | Linux | 37.0 (38.3) ns | 23.6 (24.4) ns | 1.57× | -1% |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C | Since 1.4.2 |
|---|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 138 ns | 104 ns | 298 ns | 1.33× | +2% |
|  | Linux | 48 ns | 30 ns | 152 ns | 1.63× | -10% |
| One call per frame moves every node | Windows | 123 ns | 92 ns | 208 ns | 1.34× | -8% |
|  | Linux | 48 ns | 23 ns | 120 ns | **2.05×** | +1% |
| Only the arithmetic, one call per frame | Windows | 4.0 ns | 2.9 ns | 72 ns | 1.41× | -40% |
|  | Linux | 3.6 ns | 3.0 ns | 73 ns | 1.22× | -1% |

The arithmetic on Windows gains most, because it reads two large lists in every frame. Before the patch it was 28% slower
than in 1.4.2.

On Linux, C by hand was 10% faster this time with `_process` on every node, so our 10% there say nothing about Tendon. The
Windows run of the single calls was less steady than the last one, for C as well: look at the 95th percentiles.

The goal of beating C is still not met.

## 1.4.2: Blood 0.0.23

`1.4.2` repeats both suites with the newer compiler. Tendon itself didn't change. Median (95th percentile), and the change
since 1.4.1:

| | System | Blood SDK | C by hand | SDK / C | Since 1.4.1 |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 292 (316) ns | 274 (298) ns | 1.07× | +1% |
|  | Linux | 182 (203) ns | 170 (192) ns | 1.07× | +1% |
| Read a property | Windows | 22.1 (23.2) ns | 22.1 (28.8) ns | 1.00× | 0% |
|  | Linux | 22.8 (23.9) ns | 22.9 (24.6) ns | 1.00× | +3% |
| Set a property | Windows | 17.6 (18.8) ns | 14.2 (15.2) ns | 1.24× | +1% |
|  | Linux | 16.8 (18.2) ns | 14.1 (14.8) ns | 1.20× | +3% |
| Make and free a node | Windows | 264 (287) ns | 204 (226) ns | 1.29× | -1% |
|  | Linux | 173 (190) ns | 125 (148) ns | 1.38× | +3% |
| Script calls a method | Windows | 26.9 (28.2) ns | 12.3 (13.5) ns | **2.18×** | 0% |
|  | Linux | 27.9 (29.2) ns | 12.7 (14.2) ns | **2.21×** | +2% |
| The same, with an argument | Windows | 25.7 (27.1) ns | 11.3 (12.5) ns | **2.26×** | -4% |
|  | Linux | 27.0 (28.5) ns | 12.1 (16.7) ns | **2.23×** | +2% |
| The same, on an untyped variable | Windows | 36.4 (37.0) ns | 22.5 (23.6) ns | 1.62× | -2% |
|  | Linux | 37.5 (39.8) ns | 23.5 (24.7) ns | 1.59× | +2% |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C | Since 1.4.1 |
|---|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 135 ns | 100 ns | 284 ns | 1.34× | +2% |
|  | Linux | 54 ns | 33 ns | 165 ns | 1.63× | +4% |
| One call per frame moves every node | Windows | 134 ns | 90 ns | 196 ns | 1.49× | +1% |
|  | Linux | 48 ns | 22 ns | 121 ns | **2.13×** | +2% |
| Only the arithmetic, one call per frame | Windows | 6.7 ns | 2.8 ns | 72 ns | **2.36×** | +1% |
|  | Linux | 3.7 ns | 3.0 ns | 73 ns | 1.24× | -1% |

These are single runs of each version on different occasions, so a few percent say nothing. On Linux C by hand was slower
this time too, by 24% with `_process` on every node, which makes our 1.63× there look better than it is: it was 1.94× in
1.4.1.

The goal of beating C is still not met.

## 1.4.1: faster nodes

`1.4.1` repeats both suites after the memory of freed nodes is used again. Median (95th percentile), and the change since
1.4:

| | System | Blood SDK | C by hand | SDK / C | Since 1.4 |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 291 (315) ns | 277 (292) ns | 1.05× | +1% |
|  | Linux | 179 (184) ns | 165 (175) ns | 1.08× | -2% |
| Read a property | Windows | 22.0 (23.6) ns | 21.6 (23.1) ns | 1.02× | +1% |
|  | Linux | 22.1 (22.6) ns | 21.7 (22.7) ns | 1.02× | -2% |
| Set a property | Windows | 17.4 (19.5) ns | 14.2 (15.5) ns | 1.22× | +1% |
|  | Linux | 16.4 (16.9) ns | 13.7 (14.1) ns | 1.20× | -3% |
| Make and free a node | Windows | 268 (290) ns | 204 (212) ns | 1.31× | -15% |
|  | Linux | 168 (173) ns | 121 (124) ns | 1.39× | -17% |
| Script calls a method | Windows | 27.0 (29.9) ns | 12.3 (12.7) ns | **2.20×** | -2% |
|  | Linux | 27.4 (27.8) ns | 12.5 (12.8) ns | **2.19×** | -2% |
| The same, with an argument | Windows | 26.9 (28.6) ns | 11.3 (12.7) ns | **2.37×** | +2% |
|  | Linux | 26.5 (27.2) ns | 11.7 (11.8) ns | **2.27×** | -2% |
| The same, on an untyped variable | Windows | 37.0 (39.0) ns | 22.5 (23.9) ns | 1.65× | -2% |
|  | Linux | 36.9 (37.5) ns | 22.9 (23.5) ns | 1.61× | -3% |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C | Since 1.4 |
|---|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 133 ns | 98 ns | 287 ns | 1.36× | +1% |
|  | Linux | 52 ns | 27 ns | 151 ns | 1.94× | +6% |
| One call per frame moves every node | Windows | 133 ns | 88 ns | 194 ns | 1.51× | -3% |
|  | Linux | 47 ns | 22 ns | 118 ns | **2.14×** | +1% |
| Only the arithmetic, one call per frame | Windows | 6.6 ns | 2.8 ns | 72 ns | **2.32×** | -2% |
|  | Linux | 3.7 ns | 3.0 ns | 75 ns | 1.24× | +1% |

Only making and freeing nodes was meant to change. To check the 6% for `_process` on Linux, we ran 1.4.0 and 1.4.1 there in
turns, 31 times each: 49.0 and 50.0 ns, or 2%. [Decision 3](../decisions/0003-performance.md) has the numbers for many nodes
at once.

The goal of beating C is still not met.

## 1.4: Blood on other threads

`1.4` repeats both suites, because Blood objects can now be made and used on other threads. It is also the first release
with Blood 0.0.22. Median (95th percentile), and the change since 1.3:

| | System | Blood SDK | C by hand | SDK / C | Since 1.3 |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 289 (323) ns | 272 (283) ns | 1.06× | -1% |
|  | Linux | 184 (195) ns | 175 (183) ns | 1.05× | +2% |
| Read a property | Windows | 21.9 (23.9) ns | 21.3 (22.3) ns | 1.03× | +1% |
|  | Linux | 22.6 (24.1) ns | 22.2 (23.3) ns | 1.01× | 0% |
| Set a property | Windows | 17.3 (19.7) ns | 13.9 (14.1) ns | 1.24× | -45% |
|  | Linux | 16.9 (17.7) ns | 14.2 (14.8) ns | 1.19× | 0% |
| Make and free a node | Windows | 317 (338) ns | 203 (211) ns | 1.56× | +10% |
|  | Linux | 203 (216) ns | 125 (137) ns | 1.62× | +10% |
| Script calls a method | Windows | 27.6 (32.6) ns | 12.3 (17.1) ns | **2.25×** | +3% |
|  | Linux | 27.8 (29.0) ns | 12.7 (13.5) ns | **2.20×** | +1% |
| The same, with an argument | Windows | 26.3 (29.7) ns | 11.3 (11.7) ns | **2.32×** | 0% |
|  | Linux | 27.1 (28.7) ns | 12.1 (12.8) ns | **2.24×** | +1% |
| The same, on an untyped variable | Windows | 37.6 (39.1) ns | 22.4 (27.7) ns | 1.68× | +4% |
|  | Linux | 37.9 (40.2) ns | 23.5 (24.6) ns | 1.61× | +1% |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C | Since 1.3 |
|---|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 132 ns | 100 ns | 283 ns | 1.32× | +1% |
|  | Linux | 49 ns | 29 ns | 150 ns | 1.70× | +7% |
| One call per frame moves every node | Windows | 137 ns | 86 ns | 191 ns | 1.59× | +6% |
|  | Linux | 47 ns | 23 ns | 114 ns | 2.03× | +3% |
| Only the arithmetic, one call per frame | Windows | 6.7 ns | 2.8 ns | 70 ns | 2.36× | -2% |
|  | Linux | 3.7 ns | 3.0 ns | 73 ns | 1.23× | +1% |

Making and freeing a node takes 10% longer than in 1.3. The list of objects now has a lock, and each object remembers its
thread. To see how much of it is ours, we built 1.3 and 1.4 with the same compiler and ran them in turns on Windows: 7%, or
22 ns. Calls and properties were within 3% there. Setting a property isn't faster on Windows: the 31 ns in 1.3 was the odd
run described below.

The goal of beating C is still not met.

## Blood 0.0.22

`blood-0.0.22` repeats both suites with the newer compiler. To compare, we ran Tendon 1.3 with each version twice, in
turns on the same machine. On Windows everything is within 3%. On Linux single calls are the same or up to 3% faster,
and moving nodes takes 2 to 5% longer: 48.5 and 47.3 ns before, 50.9 and 48.8 ns after, with one call per frame.

## 1.3: faster arrays and calls

`1.3` repeats both suites, because lists now cross faster and a method is entered faster. Median (95th percentile), and
the change since 1.2:

| | System | Blood SDK | C by hand | SDK / C | Since 1.2 |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 293 (304) ns | 283 (310) ns | 1.04× | -8% |
|  | Linux | 180 (186) ns | 166 (174) ns | 1.08× | -3% |
| Read a property | Windows | 21.8 (23.2) ns | 21.7 (23.6) ns | 1.00× | -3% |
|  | Linux | 22.5 (23.3) ns | 21.6 (22.3) ns | 1.04× | -1% |
| Set a property | Windows | 31.4 (32.2) ns | 14.5 (16.0) ns | **2.16×** | +82% |
|  | Linux | 16.9 (18.0) ns | 13.9 (14.3) ns | 1.22× | +1% |
| Make and free a node | Windows | 288 (301) ns | 211 (232) ns | 1.37× | -1% |
|  | Linux | 184 (189) ns | 121 (128) ns | 1.52× | -2% |
| Script calls a method | Windows | 26.9 (27.6) ns | 12.4 (14.0) ns | **2.16×** | -8% |
|  | Linux | 27.6 (28.6) ns | 12.6 (13.3) ns | **2.19×** | -12% |
| The same, with an argument | Windows | 26.3 (27.9) ns | 11.4 (12.7) ns | **2.30×** | -8% |
|  | Linux | 26.7 (27.5) ns | 11.7 (12.2) ns | **2.28×** | -13% |
| The same, on an untyped variable | Windows | 36.1 (36.9) ns | 23.4 (25.1) ns | 1.54× | -16% |
|  | Linux | 37.6 (48.5) ns | 23.4 (24.3) ns | 1.61× | -22% |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C | Since 1.2 |
|---|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 130 ns | 97 ns | 283 ns | 1.34× | -4% |
|  | Linux | 45 ns | 28 ns | 144 ns | 1.65× | -5% |
| One call per frame moves every node | Windows | 130 ns | 86 ns | 188 ns | 1.52× | -12% |
|  | Linux | 45 ns | 22 ns | 112 ns | 2.04× | -8% |
| Only the arithmetic, one call per frame | Windows | 6.9 ns | 2.8 ns | 70 ns | 2.42× | -15% |
|  | Linux | 3.6 ns | 3.0 ns | 72 ns | 1.22× | -30% |

Setting a property on Windows took 31 ns in all four sessions of this run, and we don't know why. It didn't come back:
three more full runs of the same source gave 17.7, 17.2 and 18.0 ns, against 17.2 in 1.2. A call to a method on a typed
variable is still above the target of twice the time of C.
[What is left of it](../decisions/0003-performance.md#where-the-rest-of-a-method-call-goes) is mostly the guard.
The goal of beating C is still not met.

## 1.2: classes that extend each other

`1.2` repeats both suites, because every call now has to work for classes that extend the one it belongs to. Median
(95th percentile), and the change since 1.1:

| | System | Blood SDK | C by hand | SDK / C | Since 1.1 |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 318 (350) ns | 275 (281) ns | 1.16× | +8% |
|  | Linux | 185 (212) ns | 168 (192) ns | 1.10× | 0% |
| Read a property | Windows | 22.4 (24.1) ns | 21.4 (22.1) ns | 1.04× | 0% |
|  | Linux | 22.8 (24.4) ns | 22.6 (26.2) ns | 1.01× | -1% |
| Set a property | Windows | 17.2 (19.6) ns | 14.2 (14.4) ns | 1.22× | 0% |
|  | Linux | 16.8 (18.0) ns | 14.2 (15.9) ns | 1.18× | 0% |
| Make and free a node | Windows | 292 (326) ns | 204 (208) ns | 1.43× | -2% |
|  | Linux | 187 (209) ns | 123 (154) ns | 1.52× | 0% |
| Script calls a method | Windows | 29.2 (30.3) ns | 12.4 (13.3) ns | **2.35×** | -1% |
|  | Linux | 31.4 (33.4) ns | 12.7 (14.1) ns | **2.47×** | +7% |
| The same, with an argument | Windows | 28.7 (30.8) ns | 11.4 (11.7) ns | **2.51×** | 0% |
|  | Linux | 30.7 (32.9) ns | 12.0 (13.2) ns | **2.56×** | +7% |
| The same, on an untyped variable | Windows | 43.3 (46.7) ns | 22.6 (22.9) ns | 1.92× | 0% |
|  | Linux | 48.2 (50.2) ns | 23.6 (25.4) ns | **2.05×** | +1% |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C |
|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 136 ns | 98 ns | 290 ns | 1.38× |
|  | Linux | 48 ns | 27 ns | 153 ns | 1.75× |
| One call per frame moves every node | Windows | 148 ns | 87 ns | 194 ns | 1.71× |
|  | Linux | 49 ns | 23 ns | 119 ns | 2.18× |
| Only the arithmetic, one call per frame | Windows | 8.1 ns | 2.9 ns | 70 ns | 2.84× |
|  | Linux | 5.2 ns | 3.0 ns | 75 ns | 1.74× |

On Linux a script's call to a method on a typed variable takes about 1.5 ns longer. Two more runs each of 1.1 and
1.2, in turns, gave 29.6 and 31.1 ns. Windows shows no change there. The slower `_ready` on Windows didn't come back: two more runs
gave 300 and 294 ns, against 293 in 1.1. A property or method that a class inherits costs the same as one of its own.
The goal of beating C is still not met.

## 1.1: jobs and checked objects

`1.1` repeats both suites, because calls by name now check every object they are given. Median (95th percentile), and
the change since 1.0:

| | System | Blood SDK | C by hand | SDK / C | Since 1.0 |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 293 (325) ns | 275 (310) ns | 1.07× | +1% |
|  | Linux | 185 (195) ns | 168 (177) ns | 1.10× | 0% |
| Read a property | Windows | 22.3 (24.6) ns | 22.2 (23.9) ns | 1.00× | 0% |
|  | Linux | 23.1 (23.9) ns | 22.2 (23.4) ns | 1.04× | -2% |
| Set a property | Windows | 17.3 (18.6) ns | 14.2 (16.0) ns | 1.22× | -1% |
|  | Linux | 16.9 (17.6) ns | 14.1 (15.0) ns | 1.20× | +1% |
| Make and free a node | Windows | 298 (328) ns | 204 (240) ns | 1.46× | +4% |
|  | Linux | 188 (196) ns | 124 (136) ns | 1.51× | +4% |
| Script calls a method | Windows | 29.4 (31.1) ns | 12.4 (13.7) ns | **2.37×** | 0% |
|  | Linux | 29.5 (30.7) ns | 12.7 (13.3) ns | **2.32×** | -2% |
| The same, with an argument | Windows | 28.6 (30.6) ns | 11.6 (13.9) ns | **2.48×** | 0% |
|  | Linux | 28.7 (29.6) ns | 11.8 (12.3) ns | **2.42×** | -1% |
| The same, on an untyped variable | Windows | 43.3 (46.1) ns | 22.6 (24.1) ns | 1.92× | 0% |
|  | Linux | 47.6 (48.6) ns | 23.7 (24.7) ns | **2.01×** | +6% |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C |
|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 141 ns | 107 ns | 311 ns | 1.32× |
|  | Linux | 49 ns | 27 ns | 147 ns | 1.82× |
| One call per frame moves every node | Windows | 152 ns | 91 ns | 200 ns | 1.67× |
|  | Linux | 49 ns | 22 ns | 116 ns | 2.23× |
| Only the arithmetic, one call per frame | Windows | 8.2 ns | 2.9 ns | 71 ns | 2.86× |
|  | Linux | 5.1 ns | 3.0 ns | 74 ns | 1.71× |

Single calls cost what they did in 1.0, within 6%. On Linux the call on an untyped variable is just over the
target of twice the time of C. On Windows the moving nodes took longer than in 1.0 in every language, C and GDScript
included, so compare within a table and not between them. Jobs have no benchmark yet. The goal of beating C is still not
met.

## 1.0: Blood 0.0.21

`1.0` repeats both suites with the compiler of the release. Median (95th percentile), and the change since
P2.06, which includes the faster calls by name and on the running node:

| | System | Blood SDK | C by hand | SDK / C | Since P2.06 |
|---|---|---|---|---|---|
| Godot calls `_ready` | Windows | 291 (326) ns | 278 (426) ns | 1.04× | -3% |
|  | Linux | 185 (213) ns | 166 (191) ns | 1.11× | -3% |
| Read a property | Windows | 22.4 (30.9) ns | 21.3 (28.9) ns | 1.05× | -1% |
|  | Linux | 23.7 (41.4) ns | 21.9 (24.5) ns | 1.08× | 0% |
| Set a property | Windows | 17.5 (23.9) ns | 14.1 (29.4) ns | 1.24× | -1% |
|  | Linux | 16.7 (18.7) ns | 13.8 (15.4) ns | 1.21× | -1% |
| Make and free a node | Windows | 287 (291) ns | 205 (232) ns | 1.40× | -2% |
|  | Linux | 181 (203) ns | 125 (149) ns | 1.45× | +2% |
| Script calls a method | Windows | 29.3 (42.1) ns | 12.3 (17.9) ns | **2.38×** | +1% |
|  | Linux | 30.2 (31.5) ns | 12.5 (14.2) ns | **2.41×** | +1% |
| The same, with an argument | Windows | 28.8 (48.1) ns | 11.4 (15.4) ns | **2.54×** | 0% |
|  | Linux | 28.9 (31.0) ns | 11.6 (13.0) ns | **2.49×** | +1% |
| The same, on an untyped variable | Windows | 43.2 (54.8) ns | 22.5 (37.1) ns | 1.93× | -14% |
|  | Linux | 45.0 (47.9) ns | 23.4 (25.2) ns | 1.92× | -15% |

| Moving 10,000 nodes, per node | System | Blood SDK | C by hand | GDScript | SDK / C |
|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 132 ns | 96 ns | 273 ns | 1.38× |
|  | Linux | 48 ns | 28 ns | 150 ns | 1.72× |
| One call per frame moves every node | Windows | 137 ns | 86 ns | 186 ns | 1.60× |
|  | Linux | 48 ns | 23 ns | 113 ns | 2.10× |
| Only the arithmetic, one call per frame | Windows | 8.3 ns | 2.8 ns | 70 ns | 2.93× |
|  | Linux | 5.2 ns | 3.0 ns | 72 ns | 1.75× |

A call on an untyped variable now meets the target of twice the time of C. A typed call still misses it, for
the reasons under P2.06, and the goal of beating C is not met.

## P2.06: single calls through the SDK

`P2.06` repeats both suites and adds the typed SDK to the one with single calls. The target for a single
call is at most twice the time of the same extension in C. Median (95th percentile):

| | System | Blood SDK | C by hand | SDK / C |
|---|---|---|---|---|
| Godot calls `_ready` | Windows | 298 (312) ns | 281 (427) ns | 1.06× |
|  | Linux | 190 (203) ns | 170 (188) ns | 1.12× |
| Read a property | Windows | 22.6 (23.2) ns | 21.6 (22.7) ns | 1.05× |
|  | Linux | 23.6 (25.4) ns | 22.3 (23.8) ns | 1.06× |
| Set a property | Windows | 17.7 (18.3) ns | 14.5 (25.0) ns | 1.22× |
|  | Linux | 16.9 (18.0) ns | 14.2 (15.4) ns | 1.19× |
| Make and free a node | Windows | 294 (309) ns | 211 (231) ns | 1.39× |
|  | Linux | 177 (213) ns | 125 (156) ns | 1.41× |
| Script calls a method | Windows | 29.1 (33.0) ns | 12.5 (13.0) ns | **2.33×** |
|  | Linux | 29.9 (31.7) ns | 12.7 (13.8) ns | **2.35×** |
| The same, with an argument | Windows | 28.7 (29.8) ns | 11.5 (11.9) ns | **2.50×** |
|  | Linux | 28.7 (30.3) ns | 11.9 (12.9) ns | **2.41×** |
| The same, on an untyped variable | Windows | 50.5 (52.4) ns | 23.1 (24.1) ns | **2.19×** |
|  | Linux | 52.8 (55.3) ns | 24.0 (25.7) ns | **2.20×** |

These include the GDScript loop around each call, about 5 ns. Without it the ratios are higher; the files
have both.

**Calling a method misses the target.** The method here does almost nothing, so this is the cost of getting in
and out: about 17 ns more than C. Roughly half of that is the guard that turns a bug into an error
message. C has no such guard. A method that does real work hides the difference, a script that calls a tiny
one thousands of times per frame doesn't.

**Properties used to miss it too.** On Windows, reading took 47 ns and setting 47 ns before this round. They
run no game code, so the generator now writes them as one function that Blood can prove safe without a guard.
Methods went from 35 to 29 ns by checking the node before the guard and once less after it.

**Memory.** 2,000 calls ask Godot's allocator for nothing, and 10,000 nodes made and freed take one block
each and give it back; the `shutdown` step of the gate checks both. Memory that Blood manages itself, for text
and lists, isn't counted. At its peak the whole game uses 83 MiB on Windows and 92 MiB on Linux, within 1 MiB
of the C version.

Moving 10,000 nodes, one call each or one call for all, compared with P2.04:

| | System | Blood SDK | C by hand | GDScript | SDK / C |
|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 138 ns | 98 ns | 289 ns | 1.41× |
|  | Linux | 54 ns | 27 ns | 149 ns | 2.03× |
| One call per frame moves every node | Windows | 142 ns | 86 ns | 193 ns | 1.65× |
|  | Linux | 48 ns | 22 ns | 116 ns | 2.19× |
| Only the arithmetic, one call per frame | Windows | 8.5 ns | 2.9 ns | 70 ns | 2.99× |
|  | Linux | 5.3 ns | 3.0 ns | 74 ns | 1.78× |

**The goal of beating C is not met.** One call for all nodes is no faster than one call each on Windows and 11%
faster on Linux. The time goes into Godot's own functions, which either way are called for every node.

## P2.04: the typed SDK

Until now the Blood in these tables was written by hand against Godot's raw interface. A game uses the typed
SDK, so `P2.04` adds the same work written that way (`probes/crowd`). Every version still ends with the same
bits. Median time to move one node once:

| | System | Blood SDK | Blood by hand | C by hand | GDScript | SDK / C |
|---|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 143 ns | 104 ns | 98 ns | 301 ns | 1.45× |
|  | Linux | 60 ns | 32 ns | 27 ns | 148 ns | 2.21× |
| One call per frame moves every node | Windows | 149 ns | 86 ns | 87 ns | 197 ns | 1.72× |
|  | Linux | 49 ns | 23 ns | 22 ns | 116 ns | 2.22× |
| Only the arithmetic, one call per frame | Windows | 8.2 ns | 4.3 ns | 2.8 ns | 70 ns | 2.90× |
|  | Linux | 5.3 ns | 4.6 ns | 3.0 ns | 73 ns | 1.75× |

**With the SDK, Blood is 1.3 to 2.5 times as fast as GDScript when it moves nodes, and still behind C.** The
comparison with C isn't quite even: the SDK version asks Godot for each position and looks every node up
by id, so a freed node is an error and not a crash. The C version keeps the positions and trusts its pointers.

The first run on Windows took 240 ns for the second row. Two changes made the difference, measured on
their own per node:

| | Before | After |
|---|---|---|
| `get_children()` | 61 ns | 18 ns |
| `Node2D.cast(...)` | 59 ns | 11 ns |

Lists of objects were read as general Variants first, and each cast made the name of the class again.

## P1.09: cheaper crash protection

After patching Blood to leave its guard off callbacks it can prove safe, in `P1.09`. Same machine,
same work, same C as the P1 baseline below.

| | System | Before | Now | C | Now / C | Net |
|---|---|---|---|---|---|---|
| Typed call | Windows | 24.9 ns | 12.3 ns | 12.6 ns | 0.98× | 0.96× |
|  | Linux | 22.4 ns | 14.3 ns | 13.2 ns | 1.09× | 1.16× |
| Typed call with an argument | Windows | 23.9 ns | 11.8 ns | 11.7 ns | 1.01× | 1.01× |
|  | Linux | 21.8 ns | 13.7 ns | 12.4 ns | 1.10× | 1.20× |
| Dynamic call, still guarded | Windows | 32.1 ns | 30.8 ns | 23.3 ns | 1.33× | 1.42× |
|  | Linux | 31.2 ns | 33.2 ns | 25.1 ns | 1.32× | 1.42× |

**This applies to small methods such as getters and setters.** A method that could fail, or that calls
other Blood functions, keeps its guard and costs about 8 ns more.

The moving nodes use an ordinary `_process` that calls helper functions, so they are still guarded:

| | System | Blood | C | Blood / C |
|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 108 ns | 114 ns | 0.95× (0.67 to 1.03) |
|  | Linux | 34 ns | 29 ns | 1.18× |
| One call per frame moves every node | Windows | 91 ns | 92 ns | 0.99× (0.85 to 1.09) |
|  | Linux | 25 ns | 23 ns | 1.08× |
| Only the arithmetic, one call per frame | Windows | 4.5 ns | 3.0 ns | 1.51× |
|  | Linux | 4.8 ns | 3.0 ns | 1.58× |

**We have not beaten C yet.** The first two Windows rows are a tie: they vary more between rounds than
the two differ. Linux is still behind.

## P1 baseline

Before any tuning, in `P1-baseline`. 10,000 `Node2D` nodes are pulled towards the middle of the screen
and bounce off its edges. Blood, C and GDScript do the same arithmetic, and a run only counts if every
node ends in the same place, to the last bit. Median time to move one node once:

| | System | Blood | C | C, no checks | GDScript | Blood / C |
|---|---|---|---|---|---|---|
| Godot calls `_process` on every node | Windows | 107 ns | 100 ns | 97 ns | 289 ns | 1.07× |
|  | Linux | 33 ns | 27 ns | 27 ns | 150 ns | 1.22× |
| One call per frame moves every node | Windows | 90 ns | 87 ns | 90 ns | 196 ns | 1.03× |
|  | Linux | 23 ns | 22 ns | 22 ns | 115 ns | 1.02× |
| Only the arithmetic, one call per frame | Windows | 5.0 ns | 2.8 ns | 2.8 ns | 72 ns | 1.76× |
|  | Linux | 5.2 ns | 3.0 ns | 3.1 ns | 74 ns | 1.76× |

**Blood is behind C on all three.** Most of the first two rows is Godot itself, moving the node.

"C" makes the same handle and thread checks as Blood. "C, no checks" trusts the engine, like most C
extensions. Neither has crash protection. Both use Blood's own compiler flags: `-O3`, AVX2, and no
fused multiply-add, which would change the results.

Single calls, with C now built for AVX2 as well. "Net" takes off the empty loop:

| | System | Blood | C | Ratio | Net |
|---|---|---|---|---|---|
| Typed call | Windows | 24.9 ns | 12.1 ns | 2.05× | 2.80× |
|  | Linux | 22.4 ns | 12.7 ns | 1.76× | 2.31× |
| Typed call with an argument | Windows | 23.9 ns | 11.4 ns | 2.09× | 2.94× |
|  | Linux | 21.8 ns | 11.8 ns | 1.86× | 2.57× |
| Dynamic call | Windows | 32.1 ns | 22.6 ns | 1.42× | 1.53× |
|  | Linux | 31.2 ns | 23.6 ns | 1.32× | 1.41× |

Starting the exported game, making one node and quitting takes the same time in every version, about
150 ms on Windows and 120 ms on Linux. So does memory, within 1.5 MiB.

On Windows, sessions now stay on the CPU's fast cores. P0's didn't, so don't compare the two.

## P0 baseline

The first working version, before any tuning. Both extensions do the same work, and the script checks
every result. Median time per operation, including the GDScript loop:

| | System | Blood | C | Ratio | Net |
|---|---|---|---|---|---|
| Typed call | Windows | 41 ns | 23 ns | 1.78× | 2.42× |
|  | Linux | 21 ns | 13 ns | 1.70× | 2.22× |
| Typed call with an argument | Windows | 40 ns | 22 ns | 1.84× | 2.61× |
|  | Linux | 21 ns | 12 ns | 1.80× | 2.48× |
| Dynamic call | Windows | 61 ns | 40 ns | 1.53× | 1.73× |
|  | Linux | 30 ns | 23 ns | 1.33× | 1.43× |
| `_ready` callback, with adding and removing the node | Windows | 512 ns | 492 ns | 1.04× |  |
|  | Linux | 174 ns | 167 ns | 1.04× |  |
| Create and free a node | Windows | 473 ns | 335 ns | 1.41× |  |
|  | Linux | 139 ns | 124 ns | 1.12× |  |
| Empty loop | Windows | 10 ns | 10 ns | 0.96× |  |
|  | Linux | 5 ns | 5 ns | 1.00× |  |

"Net" takes off the empty loop, which is the same for both. **A typed call into Blood currently costs
well over twice what it costs into C.** The target is
at most twice, and the larger goal is to beat C on a realistic workload:
[decision 3](../decisions/0003-performance.md).

The C version here was built for any x86-64 CPU, while Blood targets AVX2. The P1 baseline above builds
both for the same level.

The two systems ran on the same machine, Linux under WSL2. Don't compare them with each other.
