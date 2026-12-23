# Benchmarks

Written by `python tools/bench.py --record`. Each file holds every trial, the exact versions and the
hash of the sources.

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

The C version here was built for any x86-64 CPU, while Blood targets AVX2. The next baseline builds both
for the same level.

The two systems ran on the same machine, Linux under WSL2. Don't compare them with each other.
