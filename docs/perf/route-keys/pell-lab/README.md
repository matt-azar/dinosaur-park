> In the repository since 2026-12-15 (Matt, 21:14 UTC: "Read and queue for testing/implementation if it seems promising"). Written in a cloud container: `run.sh` now finds the repository from its own place and Pell from `../pell.patch` (the same file), otherwise as sent. Backlog: `heap.patch` lands with pool-8, the move masks are item-30, pruning and the monotone queue were parked in `docs/perf/zig-todo.md`, which no longer exists. This lab targets the removed `native/src` at 4ab3e65.

# Exact A* experiments after Pell

Run `bash /workspace/pell-lab/run.sh` in this cloud environment. The script exports just native/src at 4ab3e65 to a temporary directory, applies the experiment from dev (745899bf, docs/perf/route-keys/pell.patch), substitutes libc allocation for Godot's and builds six standalone ReleaseFast executables. No game files are modified.

The fixture is a synthetic 192×192 map with road grid, scattered obstacles and fences. Each process uses the same 600 endpoint pairs per mode, weight 12, including unreachable pairs. Six rounds rotate execution order. Times are CPU microseconds from libc clock, including a rolling checksum over expansions, path lengths and ordered cells. Columns are mask preparation, dinosaur, vehicle, bus and combined search time (excluding preparation). The timing script checks each mode's checksum and total expansions against the Pell baseline. These are stress tests on one fixed map. A production change needs the actual showcase, local routes, edit invalidation, multi-thread parity and live tick timing.

## Variants

* base uses the published Pell patch.
* tour selects the minimum among four heap children with two independent pairwise comparisons, then one final comparison. The normal loop handles a partial level. Left wins ties as before.
* mask precomputes the three exact movement bytes for every cell. Each expansion reads one byte. Both the baseline and cached experiments time preparation separately. Storage is 108 KiB at 192 and 3 MiB at 1024. For production, update masks on the map writer before dispatching jobs. A changed cell affects origins in its 3×3 neighborhood. For an edge edit take the union around both endpoints. Rebuild on bulk changes and include gate, track, road, bridge, walkability and fence edits. Keep road-distance invalidation separate.
* both combines tour and mask.
* prune intersects the legal byte with the five directions having nonnegative dot product with the incoming move. Leave the source unrestricted. A negative dot product is a reversal or a 135-degree turn. A reversal cannot improve the parent. In the other case the two-step displacement is cardinal. The diagonal's four-edge clearance guarantees the direct cardinal edge from the parent, including for buses. Its destination weight is identical and the two-step cost strictly larger. That relaxation was already considered when the parent was expanded. If itself pruned, the same argument goes back one more parent until an earlier dominating relaxation. This does not assume uniform weights.
* all combines all three.

## A further exact result

The road heuristic is consistent under the current movement rules. In Pell units let D be octile distance, R the Chebyshev distance to any road, S = max(R−1,0) + R(goal), and H = D + (w−1) min(D,QS). For an edge u→v of length L in {Q,P}, D drops by at most L and S by at most one, so the minimum drops by at most L. This covers off-road entries costing wL. For road entries, R(v)=0 and R(u)≤1. Both S values equal R(goal) and D(v)≥Q R(goal). Thus the minimum cannot decrease and H drops by at most L. With no roads only the first case is needed.

Consequently a closed cell never needs reopening under exact ordering. More usefully, popped primary f keys are monotone. After the special start pop, each new key is at most 2wP above the current one by the reverse geometric bound on H. A candidate future experiment is a monotone integer queue on f with the original full tie order inside each equal-f group. The full packed priority is not monotone because a successor can have the same f and smaller remaining distance. This queue has not been timed.

## Measurements

In results.txt the six rounds were pinned to CPU 3 with taskset, overlapping a setup refresh. All three mode signatures matched in all 36 processes. The combined median search time for 1,800 queries fell from 1,156 ms to 703 ms with pairwise selection and masks, faster in six of six rounds. Even adding the measured mask preparation to each combined run preserves those six wins. The pairwise heap alone took 835 ms, masks alone 925 ms, pruning alone 1,170 ms, all three 681 ms. Host speed varied widely. The small difference between the two fastest variants is inconclusive. An earlier unpinned run during the quick suite also favored the heap but showed no independent mask benefit. Start with heap.patch (applies on master or after Pell), then measure caching on real edited maps before accepting its maintenance cost. The standalone harness does not implement dynamic invalidation.

Run python3 consistency.py to check the monotonicity bound on all 512 road arrangements on a 3×3 grid with every goal, directed edge and weights 1, 12 and 1000.
