# Native and simulation documentation

Status: working

## Done

- `24d4c1c` claimed the first half of the stale docs.
- Native and performance notes now cover all six class versions, rendering helpers, routes, terrain meshes, gate state, body collisions and dinosaur rows. Corrected test-only field checks, animal seeding, index timing, animal synchronization and stock routing. Updated the laptop name, benchmark references and bus seating notes.

## Measured

The test table has 116 entries at `1bcb457`. The vehicle body test in `c6e0727` raised the count from 115. No performance measurements.

## Choices made

Kept dated results with their original counts. Distinguished the existing animal generator seeded through `Sim.seed_of` from a new generator returned by `Sim.rng`. No gameplay changes.

## Tests

- `tools/setup.sh` with the official Godot 4.7 first on PATH.
- Baseline `tools/test/run_all.sh -q` passed 17 of 17.

## Left

Finish the tick notes and the comment on `Eased.begin()`, verify import and rerun the quick tier.
