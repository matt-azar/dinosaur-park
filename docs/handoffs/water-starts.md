# Animals start near water

Status: open

Matt, 2026-12-22: "On a huge island, Deinosuchus can end up being spawned too far away from water to make it to a body of water before dying of dehydration". Item-234, `Claude@cloud-niche`.

The animals did start at water, but often at a pond too small to swim in. `swim` then drew a pool from the whole island, and the walk there never stopped for a drink. Each lake also had a single way in, which could be at its far end.

## Done

- `wild_seed.zig`: Deinosuchus and Spinosaurus start beside a pool of at least 48 cells, as in an exhibit. Every other herd, goats and pigs included, starts within about 100 m of walking from fresh water, and 24 cells from a mission's start.
- `wild_water.zig`, in reserves: a swimmer keeps to the water it lives by. A hungry one goes only as far as it can walk before it needs a drink, and drops a walk that has become too long. That also saves animals already on their way in an older save.
- `fishery.zig`, in reserves: every cell of a lake leads to the bank nearest to it.
- Parks keep their choices and their random draws.

## Measured

New reserves before (`b94257a7`) and after.

| | Before | After |
| --- | --- | --- |
| Huge, 16 seeds, 9 days: Deinosuchus and Spinosaurus dead of thirst | 18 | 0 |
| Same, all dinosaurs dead of thirst | 51 | 15 |
| Same, dinosaurs and livestock alive at the end | 2800 and 582 | 3073 and 649 |
| Huge, full stock, 6 seeds, 1.5 days: Deinosuchus and Spinosaurus dead of thirst | 54 | 0 |
| 256 cells, 24 seeds, 9 days: dead of thirst | 50 | 36 |
| Same, alive at the end | 3721 and 996 | 3738 and 953 |
| Longest walk to a drink at the start, 40 seeds on 128, 256, 384 and 768 cells | 855 m | 158 m |

- The driest of those Huge islands has 990 bank cells of fresh water. No seed had none.
- Three reserves saved mid-walk by the old build and loaded in the new one: no swimmer died of thirst in the nine days after, where four died before.
- Full stock, 3,000 ticks: 3.6 to 3.9 s before, 3.6 to 4.2 s after, within the spread.

## Tests

- `tests/run_all.sh`, a Deinosuchus test in `habitat_test.zig` and a stocking test in `wild_seed.zig`.
- 9,000 ticks on 1 thread and on 4 threads with a restart give the same save.
- One independent review by reading. Its findings are fixed. The fixes were not reviewed again.

## Left

- On a fully stocked Huge island about one Brachiosaurus in twelve still dies of thirst in the first days, within a few meters of water, because the banks are crowded (79 before, 35 after, of 432). Not a matter of distance. When and how animals drink belongs to the hunger and thirst work.
- An animal the player releases stands where they put it. It looks for water as usual.
