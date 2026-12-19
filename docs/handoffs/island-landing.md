# New islands without the flat landing

Status: done

Matt, 2026-12-19: "The world generator appears to have reverted to generating maps with a flat square at the bottom. Why?" His rule from 2026-12-13 in the Godot game (`fe139ae`, `67e9da7`): no newly generated island has the flat landing square, reserves and missions included. There is one island generator. Only layouts scripted at the landing level it.

## Cause

The Zig generator (item-67, `2f18cfea`, 2026-12-16) was written fresh, not ported from 0.3.1. Within about 20 cells of the landing, `Island.elevation` replaced the ground with a plain 1.6 to 4 m high and ran a straight-sided beach out to the map's south edge. `forest.cover` cleared the trees from it. `island.zig` required that landing to be dry and treeless and the terrain tests required it flat. The 2026-12-18 comparison kept it as intentional (`construct.psv`, `island-landing`). The 12-13 rule was only in the Godot code and its notes.

## Done

- `terrain.Layout` gains `leveled`, and `Layout.levels()` says whether the landing plain and clearing are drawn. `generated` (every new park, sandbox, reserve and survival island) no longer has them. `authored` (showcase, starter, missions, exercises) and `leveled` keep them.
- `island.landing(map)`: walk up the middle column from row 7 to the first cell 0.3 m above the sea on the island's open land (the largest region). This matches 0.3.1's `Terrain.shore_landing`, and it also steps past an islet or sandbar offshore. `island.shore(alloc, heights, size, level)` gives the same answer from heights alone for the title's preview mark. `landingCell` is still the nominal (n/2, 7).
- The landing's users: the first camera (`view.zig`), L in the editor, commuters without a lodge (`staff_shifts.home`), the paramedics' fallback (`interaction.zig`), the reserve outpost layout (`survival_sites`), the preview mark (`islands.zig`).
- `island.leveled` / `island.startLeveled` and `park new ... --landing level` give a new island's survey with the landing leveled. They are for tests and scripts that build or stand at the landing, as the Godot tests leveled their own ground. A player never gets one.
- Tests switched to leveled islands: `field_test.island`, `wild_impact`, `wildlife` (two helpers), `field_outpost_test`, `build_tools`, `life_test.Scene`, `construct_comparison_test` landing, `tests/economy.sh`. `tests/island.sh` reads the landing from `park new`.

## Measured

- Byte-identical to before: `park showcase`, `park starter`, and `park new SEED SIZE --landing level` against `park new` at `30fa3fb4` (seeds 7, 12345 and 987 on 128 and 256, reserve 1002/128 empty).
- 2,048 seeds at each of 128, 192, 256 and 384 cells: no `UnusableLanding`. The landing left row 7 on 78%, 89%, 94% and 98% of seeds, at most row 59, 79, 119 and 146.
- Near the landing (32 by 28 cells) the dry ground's spread rose from 0.3-0.5 m to 0.6-2.0 m. Pictures: project files `agent-shots/2026-12-19-landing/`.

## Choices made (not confirmed by Matt)

- Islets are skipped, which 0.3.1 did not do. The landing follows terrain edits and fences at run time, as 0.3.1's did.
- Mountains still stay away from the landing (0.3.1's `MOUNTAIN_FROM`).

## Tests

`zig build test`, `tests/run_all.sh`, and each `tests/*.sh` scenario with `PARK_EXE`.

## Left

The `authored` survey is a second shape of the generator, kept byte for byte for the built-in parks' layouts by `8e0354e0`. Matt's 2026-12-13 rule says one island generator. Merging needs those layouts re-surveyed or their ground stored. Not started.
