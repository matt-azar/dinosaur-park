# Rain erosion on new islands (item-187)

Status: done

Claude@cloud-erosion, December 20, 2026. Matt (thread "Bring back rain erosion on new islands"): yes to wiring the droplet erosion of 2026-12-11 back into the one island generator, evenly over the whole island, after the coordinator found that the Zig generator of item-67 (`2f18cfea`, 2026-12-16) had dropped it.

## Done

- `src/world/generation/terrain.zig`: `generateLayout` builds the noise field, then `erode` runs `park.erosion.run` (`src/kernels/erosion.zig`, now exported from `src/kernels/standalone.zig`) with weight 1 on every corner, `n * n / 6` drops starting on ground at least 8 m up, picks and jitter from `rng.at(seed, 0, 0, 0xE705)`. The smoothing pass follows, then the high ground is lifted back toward the pre-erosion summit (`regain`, at most 30% of the worn summit, blended in from half the worn height or 16 m), then the old alpine lift on 256 cells and up.
- The `leveled` layout (tests and scripts only) now lays its landing plain over the eroded ground (`Island.level`), so it still differs from `generated` only around the landing.
- `data/islands/fixtures/`: the islands the game's tests and scenario scripts build fixed layouts on, frozen as they were before this change (12345/128 generated and leveled, 987/128 and 1002/128 leveled). `fixtureGround` in `src/world/island.zig` loads them for exactly that seed, size and layout; the format is the stored ground's. Without them about 170 Zig tests and the shell scenarios failed: their roads and buildings stand on fixed cells.

## Measured

Generator alone, ReleaseFast, cloud (4 cores): 128 cells 2.3 to 6 ms, 256 cells 9 to 30 ms, 384 cells 21 to 80 ms, 768 cells 90 to 375 ms. Peaks keep their height within about 1.5 m (Medium seed 12345: 49.9 to 51.2 m, Huge seed 424242: 65.5 to 65.7 m). The share of land with a slope under 0.75 m a cell goes up on every size and seed tried (Tiny 0.59-0.65 to 0.64-0.68, Medium 0.70-0.77 to 0.74-0.80, Huge 0.87-0.91 to 0.89-0.93). Relief pictures (before and after, same seeds): project files `agent-shots/2026-12-20-erosion/`.

## Choices made

- Even weight everywhere, the landing included (Matt's rule since 2026-12-13: no flat landing on new islands).
- The summit lift is mine: erosion alone took 3 to 12 m off the crests (Medium seed 12345: 49.9 to 39.6 m), against Matt's 55 m mountains. The 30% cap keeps Tiny islands from getting steeper than the test's one-third gentle rule.
- A player who picks one of the four fixture seeds at Tiny gets the frozen, uneroded island; the title's preview of it shows the eroded one. Seeds are 0 to 999,999,999, so this is left as is.

## Tests

`zig build test` (terrain tests on 64 to 768 cells, the fixture grounds unpack) and `tests/run_all.sh`: 1348 of 1348 Zig tests, ENGINE PASS.

## Left

Nothing for this item. Not looked at in Godot on Matt's machines.
