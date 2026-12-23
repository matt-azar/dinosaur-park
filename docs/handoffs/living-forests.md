# Forests that spread and shrink

Status: done

Matt (2026-12-23): "Do all 5. Find a smart way to implement 5 to make it cost as little framerate as possible", on [five realism ideas](reserve-realism.md). Item `item-253`. Also 2026-12-23: do not tune to metrics such as species surviving.

## How it works

- [woodland.zig](../../src/game/wildlife/woodland.zig), in reserves and survival only. Trees drop seeds nearby, a few far off. After 12 growing days a seed comes up if its grass is at least 0.6, so grazed ground stays open. The sapling takes its nearest neighbor's kind, starts at a fifth of full size and grows for 20 days in 8 sizes. Browsers can strip it and kill it.
- An ordinary tree lives about 200 days, less when crowded or in a drought (how far the lakes have fallen). It stands dead for 4 days and is gone. Its spot is not replanted. Giants keep the old rule: only browsing kills them, and they return to their spot unless a building, camp or the helicopter's pad is close to it.
- `forest.support` is how many trees a place can hold, from the island's climate, height and slope. Seeds fail as the ground fills up, which bounds the trees that must be drawn.
- Parks and missions keep the trees their owner planted, and the old regrowth.

## Why it is cheap

- Deciding takes one strip of the island a second.
- A tree on the map is an edit of the map. Changes wait and ride in the draft of the next lake step (`lakes.advance`), which edits the map anyway. With no step for half a day they go alone, once a day at most.
- `lake_step.zig` redraws the ground on its thread for tree changes too. `Library.replant` adds and removes only the trees that changed. The others keep their level of detail.
- No new models, materials or per-frame work.

## Measured

Medium islands (256), trees and lakes alone with no animals, days 0, 40, 100 and 200:

| Seed | 0 | 40 | 100 | 200 |
| --- | ---: | ---: | ---: | ---: |
| 7 | 2,555 | 2,707 | 2,426 | 2,538 |
| 42 | 2,728 | 2,763 | 2,600 | 2,416 |
| 2024 | 2,601 | 2,607 | 2,528 | 2,279 |

Map edits, lakes included: about 2 a day. Seed 7 with animals: 2,960 trees at the start, 2,870 after 30 days, 2,240 after 90. Rocks unchanged. Pictures: project files `agent-shots/2026-12-23-living-forests/`.

On `dellpc` (GTX 1660 Ti, High, 1280x720, release build, 3 runs each, a66c4c28 against 97e03e39, `tools/bench/compare.sh --parks huge,medium --quality high --repeat 3`):

| Park | Build | Mean frame | 1% low | Over 33 ms | Miss 60 fps |
| --- | --- | --- | --- | ---: | --- |
| Huge | before | 9.60-10.10 ms | 51.6-55.1 fps | 0 | 1.6-2.7% |
| Huge | forests | 9.80-10.21 ms | 50.4-53.9 fps | 0 | 2.1-3.3% |
| Medium | before | 7.06-7.40 ms | 68.1-71.1 fps | 0 | 0.02-0.09% |
| Medium | forests | 7.11-7.38 ms | 69.0-71.9 fps | 0 | 0-0.05% |

A Huge reserve on day 14: 10.99-11.24 ms before, 11.06-11.27 ms with forests.

Longest frame of one change on a Huge reserve without animals: a lake step 43-46 ms before and with trees, trees alone without seedlings 37-40 ms, with 537 seedlings 92-100 ms. No whole rebuild ran. The seedlings' share was a search of every tree for each seedling. It now looks only around each one (613919ac): 33-38 ms with 537 seedlings, and 39-41 ms for the later frame that shows the result (31-34 ms for a lake step before the forests). It gives an identical save after 288,000 ticks on a Huge island.

## Choices made (not confirmed by Matt)

- All the figures above, and leaving parks out.

## Tests

`tests/unit.py wood sapling seedling "tree falls" lake`, `tests/changed.py`.

## Done

92ec547c the feature, 97e03e39 and 69cdee02 review fixes, 613919ac the seedling search. Reviewed three times by an independent subagent.

## Left

- Matt's look and his word on the figures above.
- A sapling browsed to death gives as much wood as a full tree.
