# Hunger that builds up over days

Status: open

Matt (2026-12-23) said "Do all 5" to a list of realism ideas. This is the second: "Animals could get visibly thin over days, lay fewer eggs and fall ill more easily." He also said not to tune for artificial metrics such as species surviving, so nothing was tuned to a population figure.

## Done

- `Plan.flesh` in [condition.zig](../../src/game/dinosaurs/condition.zig): the fat and muscle a dinosaur carries, 0 to 1. Hunger is its stomach, and one meal fills it. Condition follows how hungry it has been for days. One rule for the AI and the played animal, in every mode.
- **Laying** (`breeding.lay`): the old limits on the hunger of the moment are gone. Condition sets how fast she gets ready (full pace from 0.7, none below 0.25) and the clutch (down to half). The card and Dave give the real wait.
- **Illness** (`contagion.zig`, and `wildlife.illness` in parks): up to twice as likely to catch it, and in a reserve to die of it.
- **Starving**, in parks and reserves alike: a well-fed animal with an empty stomach first lives off its fat, and loses health only below 0.5. The kernel reads the pace from `dino_drain`.
- **Look** (`Rig.waste` in `dino_rig.zig`): narrower flanks, neck and tail root and a raised belly, so hips and shoulders stand out. Plates and sails keep their height. A sleeping or dead animal stays on the ground.
- The animal's card says "Thin", "Very thin" or "Starved", with a reason. `park wildlife` prints `hunger` and `flesh`. `tools/film.sh --need thin` shows one.
- Saves carry it in an optional part of the dinosaur section (`has_flesh`, 2048). Older saves open with every animal in full condition.

## Measured

One reserve (`park new 31 256 --mode reserve --stock normal`), 30 days of 720 s, nobody playing, one run, at cd5ef128. This shows that the feature happens. It is not a balance result.

| Day | Dinosaurs | Thin (below 0.7) | Very thin (below 0.5) |
| --- | --- | --- | --- |
| 9, rains | 175 | 2 | 0 |
| 12, rains end | 197 | 8 | 0 |
| 18, dry | 263 | 73 | 9 |
| 24, dry season ends | 276 | 95 | 25 |
| 27, rains | 281 | 139 | 35 |
| 30, rains | 297 | 144 | 20 |

Grass eaters go thin first: every Triceratops was thin from day 18 on. Big carnivores and Brachiosaurus stayed fat. The herds stay thin into the new rains, because grass needs its time to grow back. No nesting season followed by itself: nests were 4 to 19 on any day, with no pattern.

## Choices made (not confirmed by Matt)

- Pace: most of the change in 2.5 days for an animal of a ton, by the fourth root of the weight (1.3 days for a Deinonychus, over four for a Tyrannosaurus). A year is 24 days, so a day stands for two weeks.
- An Edmontosaurus from full condition now lasts about three and a half days on an empty stomach instead of 0.4. A thin one dies in well under half that time.
- Parks follow the same rule (Matt, 2026-12-23). Before, a park animal with an empty stomach died in 90 s. Now it gets thin first, so there is time to fix its food. Thirst still kills in 90 s.
- A mission's played animal starves as before, because a mission lasts minutes.
- Goats and pigs have no condition (Matt: he doesn't expect them to matter much in 1.0).
- A flying Quetzalcoatlus is not drawn thin.

## Tests

- `tests/unit.py condition`: hungry days against one meal, the same for a played animal, starving, clutches, rest, a save.
- The rig test "a gaunt animal" (run by `tools/models.sh`): every species, awake, asleep and dead.
- `tests/run_all.sh -q` passed at f1da69c3 (before the last rebase). 3,000 ticks of the 30-day reserve gave the same bytes on one thread, and on two and four with a restart halfway.
- Parks rule: `tests/changed.py`, with the two tests it broke corrected and run again.
- An independent review found a mission save that failed on the tick of a starvation, floating sleepers and carcasses, and wrong laying forecasts. All are fixed.
- Seen only in software rendering. The line on the animal's card was not looked at on screen.

## Left

1. Matt's word on the figures.
2. Fold this into [animals](../concepts/animals.md) and delete it.
