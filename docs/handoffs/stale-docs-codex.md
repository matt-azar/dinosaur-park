# Native and simulation documentation

Status: done

## Done

- `24d4c1c` claimed the first half of the stale docs.
- `906d9ca` Native and performance notes now cover all six class versions, rendering helpers, routes, terrain meshes, gate state, body collisions and dinosaur rows. Corrected test-only field checks, animal seeding, index timing, animal synchronization and stock routing. Updated the laptop name, benchmark references and bus seating notes.

- `3efcb44` Corrected the registration order in the tick notes and the comment on `Eased.begin()`. Updated carried dinosaur interpolation, map caching, instanced seating, fishery and Titan tick slots, and dated the old vehicle timings.

## Measured

The test table has 116 entries at `1bcb457`. The vehicle body test in `c6e0727` raised the count from 115. No performance measurements.

## Choices made

Kept dated results with their original counts. Distinguished the existing animal generator seeded through `Sim.seed_of` from a new generator returned by `Sim.rng`. No gameplay changes.

## Tests

- `tools/setup.sh` with the official Godot 4.7 first on PATH.
- Baseline `tools/test/run_all.sh -q` passed 17 of 17.
- `godot --headless --path . --import` passed with the library in place. One repeat import overlapped the native rebuild and could not load the library. The clean rerun reported no errors.
- After editing, `tools/test/run_all.sh -q -j 4` passed 17 of 17. Checked six versions against Zig and GDScript, all 75 registered map methods against the notes, and verified that only comments changed in GDScript.

## Left

No assigned work remains. The coordinator can retire items 1–4 of `docs/orientation.md` section 15 and update the older 115-test counts in that file and `CLAUDE.md`.
