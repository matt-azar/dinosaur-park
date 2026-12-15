# Exact ordering for Dinosaur Park A*

Applies to matt-azar/dinosaur-park at 4ab3e652af237a9680d58ef91f4418654146b49c. See native/src/route.zig (find, entry, roads), native/src/map_kernel.zig (three entry points) and scripts/world/park_map.gd (OFFROAD_WEIGHT). The experiment changes the search representation only. The public route_cost diagnostic still returns a double.

## A separating integer key

Let P = 1,855,077,841 and Q = 1,311,738,121. Direct multiplication gives P² − 2Q² = −1. Hence

    0 < Q√2 − P = 1/(Q√2 + P) < 1/Q.

Encode a + b√2 by K = Qa + Pb. For any two costs let x and y be their signed coefficient differences. The scaled true difference is

    Q(x + y√2) = (Qx + Py) + y/(Q√2 + P).

When |y| < Q the last term has magnitude below 1. It cannot change the sign of a nonzero integer. If Qx + Py vanishes, coprimality (from the Pell identity) forces Q to divide y, hence y = x = 0. This proves strict order and equality in both directions. The integer key is an order embedding on the bounded domain, not an exact conversion to meters.

## All comparisons in find

The map is square with N ≤ 2²⁰ cells, side ≤ 1,024. Dinosaur steps have weight 1. The game uses 12 off-road, and the native vehicle and bus entry points clamp to 1…1,000. Write W = 1,000.

1. Each accepted label describes a simple path. Induct on accepted labels. Extending a simple path to a previously visited vertex costs strictly more than its earlier prefix, since all steps are positive. The stored label at that vertex can only have improved since then, so the proposal is rejected, including when reopening is allowed. An accepted path therefore has at most N−1 steps. Even a rejected candidate has at most N. This induction also establishes arithmetic safety step by step, since the bounds below include that last rejected step.
2. Thus each candidate has diagonal coefficient at most NW, and key at most NWP. The octile estimate D has at most 1,023 moves. Its key is (hi−lo)Q + lo P ≤ 1,023P. The road estimate is H = D + (w−1) min(D, s), where s counts mandatory off-road steps on a route touching a road, with the no-road sentinel handled below. The min compares a diagonal coefficient ≤ 1,023 against zero. It is exact. H has diagonal coefficient ≤ 1,023W and key ≤ 1,023WP. The same bounds cover dinosaurs.
3. Every priority g+h has nonnegative diagonal coefficient at most (2²⁰ + 1,023)W = 1,049,599,000 < Q. The difference between any two such coefficients also has magnitude at most that bound. This covers the heap, tentative labels and heuristic selection. No assumption that the heuristic is consistent is needed.
4. Priority keys are at most 1,947,087,846,835,759,000 < 2⁶¹. The no-road sentinel is 30,000, so s ≤ 59,999 and sQ fits u64. The implementation takes the minimum before multiplying by w−1. The secondary tie key uses 16K(H) ≤ 30,363,914,101,488,000 < 2⁵⁵. All products are widened before multiplication. The priority fits the upper 64 bits of the existing u128 heap entry. The other fields keep their original masks and saturation.
5. The near-goal tie field uses floor(16H), capped at 0xFFFFFF. Compare 16H with any integer threshold. Its diagonal coefficient is ≤ 16,368,000 < Q, so the same proof gives the exact floor by integer division 16K(H) / Q. The line-distance and cell tie fields do not change.

The original proposed denominator 93,222,358 suffices under the normal weight 12 but this worst-case argument does not certify it for the API limit. The larger pair covers both. The proof concerns mathematical route ordering. It does not promise to reproduce hypothetical floating-point misorderings on extreme inputs, nor does it prove the entire game's determinism. Recheck the bounds if the map cap, allowed weights, diagonal cost, heuristic or tie scaling changes.
