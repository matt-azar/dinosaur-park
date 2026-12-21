"""Check the integer A* bounds in Proof.md with arbitrary-precision arithmetic."""

from math import isqrt

P, Q = 4_478_554_083, 3_166_815_962
CELLS = 2**20
WEIGHT = 1_000
STEP_WEIGHT = 2 * WEIGHT
HEURISTIC = (isqrt(CELLS) - 1) * WEIGHT
PRIORITY = CELLS * STEP_WEIGHT + HEURISTIC
SCALE = 16

assert P * P - 2 * Q * Q == 1
assert PRIORITY < Q
assert PRIORITY * P < 2**64
assert (2 * 30_000 - 1) * Q < 2**64
assert SCALE * HEURISTIC * P < 2**64
assert SCALE * HEURISTIC < Q

# The straight component contributes a whole number of sixteenths.
# Check the exact floor for every possible remaining diagonal coefficient.
for b in range(HEURISTIC + 1):
    assert SCALE * b * P // Q == isqrt(2 * (SCALE * b) ** 2)

# Check the nearest integers to b√2 at each convergent and at the bound.
# This includes the archived pair, whose denominator now lies inside the range.
def check_order(b):
    lower = isqrt(2 * b * b)
    assert lower * Q < b * P < (lower + 1) * Q


a, b = 1, 1
while b <= PRIORITY:
    check_order(b)
    a, b = a + 2 * b, a + b
assert (a, b) == (P, Q)
check_order(PRIORITY)
print("All bound checks passed.")
