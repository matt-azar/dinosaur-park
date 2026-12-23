# Low plants and dead wood

Status: open

Matt (2026-12-23): "Add the low plants, dry branches, and second fallen trunk. Combine all of the low plants under a single "low plants" tool and all dead wood under "log", similarly to what we've done with the trees and rocks respectively." Item `item-259`.

## Done

- **Low Plants brush** (Terrain menu in parks, missions and reserves). It works as Trees does: the wheel sets the size, holding the button paints, and each spot's kind follows from its position. Six Poly Haven plants (CC0): fern_02, calathea_orbifolia_01, anthurium_botany_01, shrub_02, shrub_03 and shrub_04. Kinds gather in patches (`forest.lowPlantRow`). They also grow under trees, but not on rocks, water, paving or buildings.
- **Log brush** (was Fallen Log). It works as Rocks does: the wheel sets the size, R steps through Fallen log, Fallen trunk (dead_tree_trunk_02), Dry branches (dry_branches_medium_01) and Mixed, the default. Each brush remembers its own shape.
- A low plant is a scenery row of its own (`scenery.Kind.low_plant`, saved as 12), beside the map's tree layer. `edit_scenery.Change.low` carries it, so a tree and a plant can share a cell. The bulldozer, paving, buildings, rocks rising water and Moby's feet remove it. A tree that dies or is chopped does not (`Draft.fell`). Low plants stop 16,384 rows short of the scenery limit, so saplings still find room. Animals and people ignore it.
- Dead wood is rock shapes 6, 17 and 18. The trunks stand in the way of trucks and people like rocks of their size. Dry branches do not (`forest.obstacleWidth`).
- `tools/polyhaven/plants.py` rebuilds a foliage scan: each leaf becomes a bent card, each stem a three-sided tube, with two lighter levels in the same file. `scenery_lods.py` copies those into `data/scenery.dpz`. `fetch.py` downloads a model. `convert.py` gained `--pile` (several pieces of a set laid together) and `--gain`.

| Model | Triangles near / middle / far | Size in meters |
| --- | --- | --- |
| plant_fern | 160 / 80 / 20 | 1.41 x 0.53 x 1.26 |
| plant_calathea | 443 / 161 / 30 | 1.24 x 0.62 x 1.15 |
| plant_anthurium | 120 / 60 / 16 | 1.25 x 0.72 x 1.02 |
| plant_shrub_a (shrub_02) | 1294 / 308 / 126 | 1.43 x 1.62 x 1.64 |
| plant_shrub_b (shrub_03) | 606 / 190 / 82 | 1.05 x 0.79 x 1.22 |
| plant_shrub_c (shrub_04) | 1427 / 517 / 60 | 1.14 x 0.7 x 1.19 |
| fallen_trunk | 898 | 2.2 x 0.57 x 0.57 |
| dry_branches | 900 | 1.4 x 0.39 x 1.32 |

## Choices made (unconfirmed by Matt)

- A low plant costs $10 (a tree $25). Dead wood costs what a rock of its size does.
- Low plants are drawn as far as people are (212 m on Medium), and cast shadows for half the distance other things do.
- Leaves are more saturated than the scans and take light as the generated trees do, or they read pale beside them. The dead wood is lighter than its scans, the first fallen log included, because it read black.
- The scans' shrubs are bare twigs up close, so their leaves are 35% larger and several sprigs stand together.
- **New islands grow them** (`forest.undergrowth`): thickets mostly in and along the woods, at most about 2,400 however large the island. Seed 7 has 320 on 128 cells, 1,224 on 256 and about 2,450 on 384 and 768. Existing parks, stored grounds and leveled layouts keep what they had. The coordinator chose this, Matt has been told and has not answered.
- Each plant has its own drawing distance, 40 to 100% of a person's, so they thin out instead of ending in a ring.
- No animal eats them yet.

## Measured

`dellpc` (GTX 1660 Ti, 1280 x 720), commit 8ba90663, `tools/bench/compare.sh --parks medium --repeat 2`, the frozen Showcase against the same park with 5,799 low plants from `tools/bench/low_plants.py`:

| Preset | Average fps | Slowest 1% fps | GPU ms | Slowest frame ms |
| --- | --- | --- | --- | --- |
| High | 156 -> 138 | 76 -> 68 | 5.14 -> 5.91 | 15.7 -> 22.1 |
| Low | 243 -> 214 | 89 -> 84 | 1.65 -> 1.82 | 13.6 -> 22.6 |

After the plants thin out with distance and grow on new islands (ee8b819d, High, same route rules):

| Park | Average fps | Slowest 1% fps | GPU ms |
| --- | --- | --- | --- |
| Showcase, 5,799 plants more | 153.6 -> 135.0 | 74.9 -> 67.3 | 5.20 -> 5.71 |
| New 256 reserve, seed 7, 1,224 wild plants | 150.5 -> 147.5 | 67.5 -> 67.2 | 5.82 -> 5.95 |

Thinning took a third off the plants' GPU time but did not change the frame rate: the rest is processor work, 0.37 ms of it in preparing the draw lists. The island route stays near the landing and may miss the densest thickets.

Runs of one park differed by at most 1.9%. The slowest frames are two of 4,320, 45 seconds apart, where the simulation and the draw lists each take longer. They exist without the plants too, at 10 to 14.5 ms. Not traced. `mjapc` was not measured.

## Tests

`tests/changed.py` and `tests/run_all.sh -q` pass. Focused: `tests/unit.py "low plants" "axe blows" "leave the rest placed"`, `tools/models.sh --check`, `scenery_lods.py --check`. Of `tests/godot_host.sh`, G2a, the flow and the M3 check pass in the cloud, though the script reports the last two as failed because the machine has no sound card. G2b needs SDL, which the cloud network blocks. It passes on `dellpc` with the credits check fixed. Seen in the game on High and Low, on foot and from above, with both brushes used from the Terrain menu. Pictures are in the project files under `agent-shots/2026-12-23-low-plants/`.

An independent review of ec9ae04b found no defect in saves, prices or collision. Its three findings (lake steps, the axe, the scenery limit) are fixed in the next commit.

## Left

- Matt's look at the plants, the dead wood and new islands.
- To make many plants cheaper, skip those out of reach in `Library` before they enter the draw lists. `src/godot/gpu.zig` drops them only afterwards.
- Trace the two slow frames if parks with many plants hitch.
- **Food, a stage of its own.** Wait for `item-255`, which holds `wild_plants.zig`. What reading the code showed:
  - What it can and can't do: a plant of this size has roughly 1 to 3 kg of leaves (an estimate, find a source). A 256 island has about 1,200, so with the 8 days a tree takes to grow its leaves back they give some 150 to 450 kg a day. One Triceratops eats 190. Low plants will not carry the big grazers through a dry season. They suit Thescelosaurus (12 kg a day) and goats. More plants would cost frame rate, so do not scale them up for food.
  - Reuse `wild_plants` (`Plant` records by cell, `now`, `growth`, `strip`, `eat`), `browse` and `fodder`. Don't write a second store. A cell can hold a tree and a low plant, so a record needs to tell them apart, and saves then change.
  - The map does not know low plants, only the scenery rows do. Animals need a per-cell lookup that follows edits, built from the rows and not saved.
  - Leaves should follow the clock for leaves, not the one for grass: they grow back in the dry season too.
  - Draw a cropped plant with the damage `Library.browse` gives trees. Low plants have no `foliage` on their fixed models, only `root`.
