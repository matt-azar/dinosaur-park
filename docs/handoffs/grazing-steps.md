# Herbivores move while they graze (item-228)

Status: open

Matt, 2026-12-22: "Herbivores shouldn't be able to eat in the same spot on the ground for extended periods of time. They should be forced to move around like actual herbivores."

It builds on the pasture that already is eaten down and grows back (`animals.Pasture`). item-142 claims `src/`, so the edits there are under rule 13. When an animal decides to eat belongs to item-232.

## Done

- **One rule**, `src/game/wildlife/cropping.zig`: the grass within reach of an animal's mouth gives 4 seconds of eating to a dinosaur and 8 to a goat or pig (`Crop`). Then it must move on, 1.5 m plus its girth for a dinosaur and 1.5 m for livestock. It holds for AI and played animals, in parks, reserves and missions.
- **The AI steps on.** A meal of grass goes on over several spots until the animal is full. The next spot is a few steps ahead for choice, on better grass and near the herd (`cropping.next`).
- **Played animals** get "Eaten short here. Step on to fresh grass." when they try to go on in one place.
- **No room.** A spot comes back at a tenth of the time that passes, so an animal in a pen too small to step on still eats, slowly.
- Leaves, fruit, feeders and carcasses are unchanged. So are the amount of grass on the land and its regrowth.
- Saves carry each animal's last spot in a new block (`has_crop`). Older saves open as before.

## Measured

Reserves of 256 cells, 90,000 ticks (12.5 game days), 48 seeds (100 to 147), ReleaseSafe in the cloud. Before is `8cafb154`, after is that plus this work.

| | Before | After |
| --- | --- | --- |
| Mean, longest seconds eating on one spot, dinosaurs | 6.8, 20 | 4.2, 9 |
| Mean, longest seconds eating on one spot, goats and pigs | 8.2, 108 | 5.5, 18 |
| Share of goats' and pigs' grazing beyond 10 s on a spot | 34% | under 0.5% |
| Starved | 47 | 36 |
| Died of thirst | 79 | 78 |
| Herbivores, carnivores, livestock left | 5438, 1698, 1877 | 5354, 1703, 1762 |

Paired by seed, livestock left changed by -2.4 a reserve with a standard error of 1.7 and herbivores by -1.8 with 2.3, so neither differs clearly from noise. An earlier build of this work on 24 other seeds had Edmontosaurus starving 10 times against 2. The 48 seeds above have 10 against 10.

The longest figures come from spots an animal came back to or that grew back.

Showcase, 2 game days, 2 seeds: nobody died, 30 dinosaurs, mean health 1.0, comfort 0.923 and 0.923 against 0.929 and 0.920.

## Choices made (not confirmed by Matt)

The 4 and 8 seconds, the distance to a new spot, the tenth for recovery, and that trees are not included ("on the ground").

## Tests

- `src/game/wildlife/cropping.zig` and `cropping_test.zig`: the rule, four species filling up over several spots, a 12 m pen with a Triceratops, a goat and a pig, a played Triceratops and goat, and a save that remembers the spot.
TESTLINE

## Left

- Not seen on a GPU or on foot.
