# Forests that spread and shrink

Status: open

Matt (2026-12-23): "Do all 5. Find a smart way to implement 5 to make it cost as little framerate as possible", on [five realism ideas](reserve-realism.md). Item `item-253`. Also 2026-12-23: do not tune to metrics such as species surviving.

## How it works

- [woodland.zig](../../src/game/wildlife/woodland.zig), in reserves and survival only. Trees drop seeds nearby, a few far off. After 12 growing days a seed comes up if its grass is at least 0.6, so grazed ground stays open. The sapling takes its nearest neighbor's kind, starts at a fifth of full size and grows for 20 days in 8 sizes. Browsers can strip it and kill it.
- An ordinary tree lives about 200 days, less when crowded or in a drought (how far the lakes have fallen). It stands dead for 4 days and is gone. Its spot is not replanted. Giants keep the old rule: only browsing kills them, and they return to their spot.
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

## Choices made (not confirmed by Matt)

- All the figures above, and leaving parks out.

## Tests

`tests/unit.py wood sapling seedling "tree falls" lake`, `tests/changed.py`.

## Left

- Frame figures on `dellpc`, pictures, independent review, the full suite.
