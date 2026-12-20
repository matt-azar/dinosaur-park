# Sim timers count whole ticks (item-185)

Status: done

Matt (2026-12-20): "Are there any other places in the game where floating point arithmetic is done, where there are techniques to turn it into integer arithmetic?" After the ranked answer he said "Yes, go ahead" to item 1 (timers and ages as tick counts) and the cheap half of item 2 (constant math-library values worked out at compile time).

## Done

- `3b604874` (reviewed as `712ebc3c` before a rebase that only dropped two functions removed upstream): `src/kernels/timers.zig` (`park.timers`). Countdowns, cooldowns, ages and elapsed timers step in whole units of 1/3600 s (a tick is 240, and test steps such as 0.1, 0.25 and 1/30 s are whole units too). Each result is stored as the nearest float, so fields keep their units (seconds, days for ages) in saves, the interface and tests. Helpers: `sub`, `add`, `down` (cooldown, not below zero), `addDays` and `downDays` (ages in days of a tunable day length), `ease` and `keep` (`1 - e^(-k dt)` and `e^(-k dt)` as compile-time constants at the tick), `easeSmall` (`1 - e^(-x)` by its series for x up to 0.05).
- About 70 sites converted: `src/kernels/animals.zig` (livestock think, scare, stuck, ages; dinosaur ages, beaten, fight, raid, prowl, shun, struck, stagger, owed, free, shy, held, pose debt), `src/kernels/guests.zig` (visit time, litter, think, curb wait, waits; `Tick.of` ease weights), and in `src/game/` the dinosaur behaviors (herd, play, companions, carrion, carcass rank, hunting, owner hunting, strike, control), wildlife (water, flight, fence, shot, impact, stock routine), research countdowns, camp sites and food ages. Marketing's reputation ease uses `easeSmall`, flight drag uses `keep`.
- `simulation.zig` asserts at compile time that `timers.HZ` equals the clock's.

## Measured

- Determinism: showcase and a 128-cell reserve (seed 7), 1,800 ticks on 1 thread, equal byte for byte to 900 + 900 ticks on 4 threads (`cmp`, `park verify` passes).
- Before/after one game day (7,200 ticks, 4 threads) against `b4b04ecd`, run seeds 11, 22, 33 and the save's own: showcase guests 296/297, 297/293, 313/307, 321/318 (after/before), livestock within 1 except the save's own seed (7 vs 13). Reserve deaths that day 5/4, 4/4, 3/6, 5/7. Showcase day profit $58,135 vs $58,375. Within run-to-run noise.

## Choices made (not confirmed by Matt)

- Units of 1/3600 s stored as floats instead of integer tick fields. Rows are all f64, and changing every field's unit would have touched about 900 readers and test setters. The arithmetic is still exact: every stepped value is a whole count.
- Rates were left as they are: health and need decay, research study rate and lab progress, pasture growth, carrion's slowed age, scaled `hunt_rest`, `stuck += dt * 0.6`. Their next exact step snaps them back to the grid.
- Expected shifts (fixes): herd stock updates (`stock.acc` in `hunting.zig`) now run every 15 ticks (1.0 s) instead of 16, so about 6.7% more often, with totals per second unchanged. Timers of a whole number of ticks that float drift used to overshoot fire one tick earlier, for example the 2.2 s water clock now fires after 33 ticks instead of 34. The 0.5 s think timers still fire after 8 ticks. Seeded checkpoints from before differ.

## Tests

- `zig build test`: 1,316 of 1,318 passed. The interface diff fails the same way on `b4b04ecd` (title "Large" vs "Medium", from item-179's island rename). `timers.zig` has its own four tests.
- `tests/run_all.sh -q`: passes after rebasing on `e52b1d6a`, which fixed that interface diff.
- Deterministic run commands as in `docs/testing-flags.md#deterministic-run`, plus `park showcase` and `park new 7 128 --mode reserve`.
- Independent review of `712ebc3c` (same code as `3b604874`) (fresh subagent): no correctness bugs. It noted the stock interval and water-clock shifts above, and that a day length under 1/7200 s set directly in a test would give infinite livestock ages (the data check rejects days under 1 s).

## Left

- Rule 13: the code edits fall under item-142's broad claim of `src/game/` and `src/kernels/`. They are small, independent and landed separately.
- Not done (ranked in the same answer, not approved): integer binary angles with a sine table for headings, fence probes and the body planner (8–15 h); the weather season curve's `@sin`; economy shares in basis points; squared distance compares; integer probability thresholds; need meters, typed row columns and fixed-point positions.
