# Animals favor their natural habitat

Status: done

Matt, 2026-12-21: "Make animals prefer the area that best suits their strengths and weaknesses (which should match their ecological niche)". Item-220, `Claude@cloud-niche`, commit `ec88746d`.

## Done

- `src/game/wildlife/niche.zig`: one table of what each species wants (tree cover, water, level or high ground, giant trees) and `suit(map, animal, x, z)`, 0 to 1. It reads the map as it is, stores nothing and works on every existing island. The survival plan and the biome thread agreed on the table and on this as the one source.
- It is used wherever an animal picks a place: the band's home ground (`territory.zig`, with a longer search from poor ground), a casual walk (`behavior.zig`, best of three with chance), pasture (`wild_plants.zig`, not when starving), beds (`habits.zig`), goat and pig grazing grounds (`stock_day.zig`) and where a new reserve's herds start (`wild_seed.zig`).
- Hunters that followed prey onto poor ground go back to suitable ground once fed.

## Measured

Reserves on the new islands of item-207, 256 cells, `park new SEED 256 --mode reserve`, `dev` at `93b72e2` against the same with this change. "Good ground" is the share of animals standing where `suit` is 0.7 or more, sampled through the run.

| | 9 days, 24 seeds | 30 days, 8 seeds |
| --- | --- | --- |
| Kills | 930 to 924 | 813 to 884 |
| Starved | 44 to 41 | 328 to 328 |
| Died of thirst | 69 to 69 | 683 to 695 |
| All deaths | 764 to 775 | 1671 to 1778 |
| Alive at the end | 5012 to 4915 | 3177 to 4020 |

| Good ground, percent | 9 days | 30 days |
| --- | --- | --- |
| Edmontosaurus | 27 to 70 | 24 to 57 |
| Deinonychus | 51 to 76 | 45 to 71 |
| Thescelosaurus | 48 to 63 | 44 to 59 |
| Deinosuchus | 90 to 92 | 87 to 89 |
| Stegosaurus | 68 to 87 | 60 to 77 |
| Allosaurus | 59 to 81 | 65 to 82 |
| Ankylosaurus | 29 to 63 | 25 to 61 |
| Triceratops | 27 to 61 | 31 to 53 |
| Quetzalcoatlus | 21 to 64 | 16 to 61 |
| Brachiosaurus | 59 to 74 | 58 to 76 |
| Spinosaurus | 72 to 82 | 76 to 85 |
| Tyrannosaurus | 51 to 73 | 49 to 69 |
| Goat | 8 to 10 | 12 to 7 |
| Pig | 65 to 65 | 62 to 65 |

- Long-run totals swing between builds. The larger 30-day total here is mostly Thescelosaurus, 130 to 252 a reserve. On the old islands the same change left 6 to 7 percent fewer animals.
- An earlier build was also tried on 8 islands stocked before the change: the animals drift to better ground, goats do not. In the Showcase park over three seeds, views per guest (1.51) and rating (0.87) did not change. Neither was repeated on the final code.
- Cost on a Huge reserve with 1,104 dinosaurs and 396 livestock, before the last merge: under about 0.1 ms a tick.

## Tests

- `tests/run_all.sh`: ENGINE PASS, before the last rebase onto item-207. After it, `tools/run.sh test`: 1372 of 1372.
- 9,000 ticks on 1 thread, and on 4 threads with a restart halfway, give the same save byte for byte.
- `niche.zig`: each species prefers its own ground, and a felled forest, a new pond or a raised mountain changes who likes it.
- Three tests relied on where an animal or a guest happened to stand and now wait for, or choose, a clear place. No assertion was loosened, and the Jessica test now also checks that no hunter starts within 48 m.
- Two independent reviews. Fixed from them: hungry goats and pigs chose bare ground, herds could be stocked too near a mission's start, thin streams were missed, dry ground outweighed water.

## Choices made (not confirmed by Matt)

- The niche table itself and its figures. Allosaurus hunts from the forest edge, Tyrannosaurus from nearly open country.
- A preference, never a rule: hunger, thirst, danger, herd and the other hunters' ground come first, so animals still turn up anywhere.
- Existing saves pick the behavior up. Their animals drift to better ground over the first days. Nothing is moved.

## Left

- Fences are not looked at: a pond just outside a pen still counts as water nearby.
- `src/presentation/soil.zig` counts trees itself. The item-207 thread plans to use `land.cover` there.
- Goats do not gain. Little of an island is high and steep, and they start on grass.
