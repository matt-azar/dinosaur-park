> **Historical experiment (December 15–16, 2026).** It measured route search in the 0.3.1 GDScript game's native library (`native/src`, since removed). The exact integer key it proves now lives in [src/kernels/route.zig](../../../src/kernels/route.zig) (`P`, `Q`). The scripts below need that old revision and are kept as a record.

> In the repository since 2026-12-15 for Backlog item pool-8 (`docs/handoffs/assignments.md`): this README, `Proof.md`, `pell.patch` and `bounds.py` (the proof's bound checks, `python3 bounds.py`). The benchmark scripts, the other two patches and the result logs are in Matt's project files (`route-benchmark/`), not in git. Matt's follow-up A* experiments on top of Pell (a faster heap select, per-cell move masks, pruning) are in `pell-lab/`.

# Dinosaur Park route cost experiment

Run from an empty working directory containing this archive's contents and a fresh disposable clone called game. Use Git commit 4ab3e652af237a9680d58ef91f4418654146b49c, Linux x86-64, Godot 4.7.2, Python 3 and Zig 0.17.1 on PATH. Adapt taskset CPU IDs to the local machine. Keep the included results directory as a reference by moving it out of the way first.

    bash build.sh
    bash run.sh
    bash live.sh
    bash test.sh
    python bounds.py
    python summarize.py

No game assets or binaries are bundled. Build variants are the original, simple.patch (only deletes the equality guard), and pell.patch (one u64 accumulated key, integer heuristic and heap). The patches intentionally reproduce the timed code exactly. Some surrounding comments still describe the baseline. These are experiment patches for a disposable clone. The build script leaves the benchmark hook installed in that clone. The verification and live scripts use their own copies without that hook. Proof.md documents the exactness argument.

## Reading the results

All builds use native/build.sh linux, ReleaseFast. Host CPU AMD EPYC 9V74. Headless Godot loads the shipped showcase save, which fixes the actual map to 192×192 regardless of the CLI cell request. Calls go through ParkMap to MapKernel. No rendering or startup timing is included. The three tests ran on separate CPU affinities with overlapping execution on a shared host, so timings include scheduling noise.

Each numbered log is a fresh launch pinned to CPU 3. The six rounds cover all six build orders. RNG seed 884733 selects 300 pairs in the largest region shared by workloads 0, 1, 2 (dinosaur, staff vehicle, bus). Workload 3 uses 1,800 local dinosaur queries, with independent offsets up to 18 cells per axis. It includes failures and trivial queries. The untimed pass warms the search and hashes each route length, expansion count and ordered cell IDs as packed 64-bit integers. BENCH fields are workload, repeat, query count, total returned cells, elapsed microseconds. Each process times three batches per workload. Report the median within process then the median across six processes. For combined totals sum each matching repeat across the four workloads first. This is a stress mix, not the distribution of requests during gameplay.

Live logs use the same showcase with the game's deterministic single-thread ticks, fixed delta and CPU 1. LIVE fields are wall microseconds from the start of tick 61 to the start of tick 661, number of ParkMap route requests and microseconds inside the instrumented wrappers. Wall time includes frame work. Individual route timers include instrumentation overhead and microsecond rounding. Three rotated runs per variant are useful for gauging the share of time, not detecting tiny changes to overall throughput. Compare TICKS lines at tick 661. The stock --showcase --nativetest checks use CPUs 5–8. Their printed individual timings are not used for the benchmark.

## Observations

Median microseconds per query. Positive percentages give time saved relative to the original.

| Workload | Original | No equality guard | Pell | Pell saving |
|---|---:|---:|---:|---:|
| Across park, dinosaur | 138.098 | 140.807 | 126.912 | 8.1% |
| Across park, staff vehicle | 178.753 | 173.253 | 156.795 | 12.3% |
| Across park, bus | 174.932 | 172.938 | 150.270 | 14.1% |
| Local dinosaur | 1.567 | 1.629 | 1.348 | 13.9% |
| Combined | 56.934 | 55.203 | 49.776 | 12.6% |

Pell beat baseline on combined time in all six rounds. Removing the guard alone beat baseline in four and lost in two. All 18 launches matched on paths and expansion counts. Nine live runs had identical final checksums. The baseline wrappers consumed 1.245 ms in 3,087.789 ms (ratio of medians). This gives no evidence for a material whole-game benefit here. Do not extrapolate the stress mix to everyday play. The live workload has only 161 calls per sample, and Pell's live median time in those wrappers was actually higher at 1.405 ms. A larger or more route-heavy park may behave differently.
