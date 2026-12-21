# Exact ordering for Dinosaur Park A*

Written against the 0.3.1 native library (`native/src/route.zig`, `native/src/map_kernel.zig`, `scripts/world/park_map.gd`). The same constants and `find` now live in [src/kernels/route.zig](../../../src/kernels/route.zig), where the off-road weight is the `off_road` argument. The public `route_cost` diagnostic still returns a double. Run `python3 bounds.py` to check the arithmetic.

## A separating integer key

Let P = 4,478,554,083 and Q = 3,166,815,962. Direct multiplication gives P² − 2Q² = 1. Hence

    0 < P − Q√2 = 1/(Q√2 + P) < 1/Q.

Encode a + b√2 by K = Qa + Pb. For any two costs let x and y be their signed coefficient differences. The scaled true difference is

    Q(x + y√2) = (Qx + Py) − y/(Q√2 + P).

When |y| < Q the last term has magnitude below 1. It cannot change the sign of a nonzero integer. If Qx + Py vanishes, coprimality (from the Pell identity) forces Q to divide y, hence y = x = 0. This proves strict order and equality in both directions. This key preserves ordering on the bounded domain. Physical distances still use the original units.

## All comparisons in find

The map is square with N ≤ 2²⁰ cells, side ≤ 1,024. Dinosaur steps have weight 1. The game uses 12 off-road, and the native vehicle and bus entry points clamp the base weight w to 1…1,000. Write W = 1,000. A vehicle or bus entering an off-road cell beside or between buildings pays twice the base weight (BESIDE_BUILT and BETWEEN_BUILT are alternatives). Thus the maximum step weight is 2W = 2,000. The heuristic still uses w alone.

1. Each accepted label describes a simple path. Induct on accepted labels. Extending a simple path to a previously visited vertex costs strictly more than its earlier prefix, since all steps are positive. The stored label at that vertex can only have improved since then, so the proposal is rejected, including when reopening is allowed. An accepted path therefore has at most N−1 steps. Even a rejected candidate has at most N. This induction also establishes arithmetic safety step by step, since the bounds below include that last rejected step.
2. Thus each candidate has diagonal coefficient at most 2NW, and key at most 2NWP. The octile estimate D has at most 1,023 moves. Its key is (hi−lo)Q + lo P ≤ 1,023P. The road estimate is H = D + (w−1) min(D, s), where s counts mandatory off-road steps on a route touching a road, with the no-road sentinel handled below. The min compares a diagonal coefficient ≤ 1,023 against zero. It is exact. H has diagonal coefficient ≤ 1,023W and key ≤ 1,023WP. The same bounds cover dinosaurs.
3. Every priority g+h has nonnegative diagonal coefficient at most (2 × 2²⁰ + 1,023)W = 2,098,175,000 < Q. The difference between any two such coefficients also has magnitude at most that bound. This covers the heap, tentative labels and heuristic selection. No assumption that the heuristic is consistent is needed.
4. Priority keys are at most 2,098,175,000P = 9,396,790,213,098,525,000 < 2⁶⁴. The no-road sentinel is 30,000, so s ≤ 59,999 and sQ fits u64. The implementation takes the minimum before multiplying by w−1. The secondary tie key uses 16K(H) ≤ 73,304,973,230,544,000 < 2⁵⁷. All products are widened before multiplication. The priority fits the upper 64 bits of the existing u128 heap entry. The other fields keep their original masks and saturation.
5. The near-goal tie field uses floor(16H), capped at 0xFFFFFF. Compare 16H with any integer threshold. Its diagonal coefficient is ≤ 16,368,000 < Q, so the same proof gives the exact floor by integer division 16K(H) / Q. The line-distance and cell tie fields do not change.

The archived `pell.patch` used Q = 1,311,738,121 before building penalties. That denominator falls below the new coefficient bound. Taking the next Pell pair puts Q above the bound while keeping keys in unsigned 64-bit range. The Pell identity itself needs wider arithmetic because P² exceeds that range.

The proof concerns mathematical route ordering. Extreme inputs could have produced different ordering under floating-point rounding. Recheck these bounds if the map cap, allowed weights, building penalties, diagonal cost, heuristic or tie scaling changes.
