# Legal move masks for route search (item-30)

Codex@cloud-a883 · December 16, 2026

The December 16 comparison (`ce23fd60`) measured a private Linux prototype against dev at `fb943010` with Godot 4.7 stable and Zig 0.17.1 ReleaseFast. Both paths use the same exact integer keys, four-way heap, road distances and tie order. Only the source of each cell's legal steps changes. The experimental map stores one byte per cell per kind, 108 KiB on the 192-cell showcase or 3 MiB on a 1,024-cell island, plus an index of hand gates.

## Measured

Keep the current direct search. The cache saved just 1.01 and 0.40 µs per tick on the untouched showcase including the first build. With edits, the cache cost an extra 2.23 µs per tick on one thread and saved 0.54 µs on eight (median of paired differences). The small, variable savings do not justify five writer hooks and three extra grids.

CPU milliseconds per workload on the 192 × 192 showcase. Upkeep covers the deferred first build and any later rebuilds or neighborhood refreshes. The edited cases are three-run medians by column. The median paired saving above can differ from the difference between column medians. Other rows are single samples on a shared host.

| Workload | Threads | Calls | Expansions | Direct | Cached | Upkeep | Cached + upkeep |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1,800 ticks | 1 | 461 | 27,481 | 13.608 | 7.889 | 3.903 | 11.792 |
| 1,800 ticks, 30 edits | 1 | 1,180 | 33,152 | 16.321 | 18.040 | 4.244 | 22.935 |
| Fingerprints | 1 | 1,500 | 1,990,015 | 377.962 | 258.693 | 1.578 | 260.271 |
| Native route checks | 1 | 4,968 | 3,547,026 | 1089.625 | 889.619 | 3.468 | 893.088 |
| 1,800 ticks | 8 | 461 | 27,481 | 13.752 | 9.952 | 3.073 | 13.024 |
| 1,800 ticks, 30 edits | 8 | 1,180 | 33,152 | 26.226 | 18.216 | 2.915 | 21.681 |
| Fingerprints | 8 | 1,500 | 1,990,015 | 645.279 | 464.195 | 3.122 | 467.317 |
| Native route checks | 8 | 4,968 | 3,547,026 | 724.349 | 600.646 | 2.033 | 602.679 |

The edited live runs included one initial build and 370 neighborhood refreshes. The native route timings start after construction and reload. Separately, the native edit sequence required two rebuilds and 1,022 neighborhood refreshes, 14.505 and 4.540 ms of additional CPU time.

The synthetic 192 × 192 stress workload expanded 2,188,659 cells for 1,800 searches. Median direct versus cached search fell from 679.110 to 555.196 ms, an 18.2% reduction. Adding the 4.029 ms median build cost still left six wins in six rounds. Each live edited run expanded just 33,152 cells for 1,180 searches. Eight of the calls were for vehicles and eight for buses.

One eight-thread edited sample spent 29.99 ms in the eight direct vehicle searches alone. The total direct search over all modes in the three samples varied from 11.11 to 40.93 ms. I kept all samples.

Both thread settings matched all five recorded route digests and passed 8,234,770 reference comparisons plus 20 complete mask checks per native run. Every live TICKS line matched its stock counterpart. SHA-256 including LF was `a22a074a5fe53234de617ce6dfc75f2803a47552168ea8b0008bcc4a465ab8fe` for plain and `419026c5c1c0c14af9b4b93d6a619d438b800fd9902f92f469e6b9aa7d1723ed` for edited.

## Invalidation and measurement

A cell write that changes WALK, ROAD, TRACK or bridge state refreshes the 3 × 3 neighborhood. A changed fence edge refreshes the union of those neighborhoods for its two cells. Replacing the gate list refreshes old and new gate neighborhoods. Changing gate animation has no effect on legal routes. Bulk cell and fence writes mark all three grids stale. The next lookup on the main thread rebuilds them together.

I timed both `route.find` versions on every call in the same process with Linux thread CPU time. They had independent persistent scratch space and I alternated which ran first for each kind. Each pair had to match on expansions, route length and every cell. The game received the cached answer. I timed mask maintenance separately, excluding the independent full-grid comparisons, and reset the counters before the first tick. The cloud worker was shared with other tests. These figures measure native route work under load. They cannot predict rendered frame rates.

## Repeating the comparison

Run each case with fresh Godot data and configuration. Use `godot --headless --path . --fixed-fps 60 -- --showcase` and repeat with `--threads=1` and `--threads=8`. The native search itself runs on the calling thread.

- `--ticks=1800` once on the untouched park and three times with 30 live edits at each thread setting. At 60-tick intervals starting at tick 60, lay a 4 × 4 road at (28, 20), remove it, place four horizontal fence sections at (28..31, 22), add a gate on the second, remove the gate and remove the fence. Repeat five times. Recompute every byte independently after every edit and compare the final TICKS line with the equivalent run of the stock library.
- `--nativetest` compares against script reference answers on the showcase with construction, demolition, bridges, fences, gates, reloading and rebuilds. Check every cached byte against freshly generated steps at each `_same` checkpoint.
- `--nativetest --routefingerprint` hashes 300 searches per group. Compare five ROUTES lines with the pool-8 baseline.
- For stress, use [the lab fixture](pell-lab/bench.zig) and the dev sources, substituting libc allocation as in its runner. Build both search variants. Alternate run order across six rounds, resetting seed 884733 for each group of 600 dinosaur, vehicle and bus queries. Verify the ordered cell hashes and total expansions in each mode.

Revisit if profiling a future park shows a material cost for ordinary route searches.
