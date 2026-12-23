# Room between animals in packs and herds (item-251)

Status: open

Matt, 2026-12-23: "Dinosaurs in packs/herds often stay unrealistically close to each other, often clipping through each other. Spread them out slightly."

## Done

The rules are in [animals.md](../concepts/animals.md#room-between-animals). There were four causes:

- Animals steered round each other as if at most 1.5 m wide, the width that fits a gate. A Tyrannosaurus is drawn 4 m wide.
- Nobody looked whether a place was taken before walking there. A herd called together walked to within 3 m of one point.
- Steering only nudged. A walker went on through whoever stood in its way, and a running pack did not steer at all.
- Drinkers kept off the same 2 m of shore only.

## Measured

`park run --stats` CROWD, dev `237df609` against this change, cloud. Share of samples in which an animal with one of its kind within 20 m has its torso over 15 cm inside another's:

| | Before | After |
| --- | --- | --- |
| 12 new reserves of 256 cells, 21,600 ticks | 37.4% | 8.4% |
| Resting there | 43.0% | 4.4% |
| Walking there | 34.4% | 10.8% |
| Showcase, 16 runs of 10,800 ticks | 13.8% | 5.3% |
| Head and neck in a torso, reserves | 19.2% | 7.8% |
| Mean distance to the nearest, reserves | 6.0 m | 7.4 m |
| Walks given up as blocked, reserves | 753 | 50 |

`tools/balance/reserve.py 237df609 .`, 48 reserves a side: one row CHANGED of 51, 0.56 more Brachiosaurus left per reserve (6.5 to 7.1, chance 0.32). Hunts are `maybe` 8% fewer (145 to 133), with kills and meals within chance. Carnivores (40.0 to 39.4), herbivores (91.8 to 90.4), livestock, thirst and hunger deaths are within chance.

That run was on the version before the review fixes. The final code over 60 days, `reserve.py --ticks 432000 023b7228 .`, 48 reserves a side: Brachiosaurus left 7.7 to 10.4 (CHANGED). Two rows are `maybe`, thirst deaths 3.0 to 2.0 and kills by Allosaurus 10.3 to 12.8. Livestock 56.0 to 57.2, carnivores and herbivores are within chance.

Simulator time for 21,600 ticks on one thread, three reserves twice each: 2.0 s to 2.2 s on average, with single runs 0.5 s apart. Checkpoints match at 1 and 4 threads and across a restart.

Animals now step partly sideways more often, 2.7% of ticks to 4.6% in the showcase, as they slide along each other.

## Choices made

- About 1 m of room (`elbow`, `gap`). Matt has not confirmed the figure.
- Held up for 8 seconds an animal squeezes past, 2 if over 60% hungry or thirsty or on its way to drink. The first version kept steering while it squeezed. Deaths from hunger and thirst doubled, from 68 to 142 in 48 reserves, mostly Brachiosaurus jammed near the water. Now they are 42.
- `Animals.bank` no longer lets a preference (a busy bank) put the only bank out of reach. This holds for goats and pigs too.
- Against another's side an animal turns along it instead of leaning on it. Before that a walker needed over 8 seconds to round a sleeping Tyrannosaurus and squeezed through.
- The rare species test in `wildlife.zig` now starts its hunter facing the prey. The prey used to circle past the jaws while the hunter turned round. Now it runs clear of them.
- The fed carnivore test in `wary_test.zig` ends when its sick Edmontosaurus dies. It used to count the carnivore walking past the remains.
- Once an animal squeezes past, it keeps on until it is clear.
- The player's own animal is not held off others, and is not steered at a run, as before.
- Tails still cross. Only the thick 60% of a standing animal's tail keeps others from stopping there.

## Tests

- `tests/unit.py "walker goes round" "long shoulders"`
- `tests/changed.py`, then `tests/run_all.sh -q`
- Filmed with `tools/film.sh`: an Edmontosaurus herd from above on both builds, a stalking Deinonychus pack and the showcase.

## Left

- Matt's look on a real GPU. Frame time on `dellpc` is not measured.
- Two walkers whose ways cross still brush at times.
