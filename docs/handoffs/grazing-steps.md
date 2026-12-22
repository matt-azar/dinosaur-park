# Herbivores move while they graze (item-228)

Status: done

Matt, 2026-12-22: "Herbivores shouldn't be able to eat in the same spot on the ground for extended periods of time. They should be forced to move around like actual herbivores."

It builds on the pasture that already is eaten down and grows back (`animals.Pasture`). item-142 claims `src/`, so the edits there are under rule 13. When an animal decides to eat belongs to item-232.

## Done

- **One rule**, `src/game/wildlife/cropping.zig`: the grass within reach of an animal's mouth gives 4 seconds of eating to a dinosaur and 8 to a goat or pig (`Crop`). Then it must move on, 1.5 m plus its girth for a dinosaur and 1.5 m for livestock. It holds for AI and played animals, in parks, reserves and missions.
- **The AI steps on.** A meal of grass goes on over several spots until the animal is full. The next spot is a few steps ahead for choice, on better grass and near the herd (`cropping.next`).
- **Played animals** get "Eaten short here. Step on to fresh grass." when they try to go on in one place.
- **No room.** Left alone for 10 seconds a spot starts to come back, so an AI animal in a pen too small to step on still feeds. A played animal always has to move.
- **Young goats and pigs** may graze up to 3.5 m from their mother instead of 2.2, or following her would pull them back onto the spot they just cropped.
- A dinosaur ends its meal early when it gets thirstier than it is hungry.
- Leaves, fruit, feeders and carcasses are unchanged. So are the amount of grass on the land and its regrowth.
- Saves carry each animal's last spot in a new block (`has_crop`). Older saves open as before.

## Measured

Reserves of 256 cells, 90,000 ticks (12.5 game days), 48 seeds (100 to 147), ReleaseSafe in the cloud. Before is `8cafb154`, after is that plus this work. Not repeated on top of item-226 and item-230, which landed meanwhile.

| | Before | After |
| --- | --- | --- |
| Mean, longest seconds eating on one spot, dinosaurs | 6.8, 20 | 3.6, 7 |
| Mean, longest seconds eating on one spot, goats and pigs | 8.2, 108 | 4.9, 17 |
| Share of goats' and pigs' grazing beyond 10 s on a spot | 34% | under 0.5% |
| Starved | 47 | 40 |
| Died of thirst | 79 | 82 |
| Herbivores, carnivores, livestock left | 5438, 1698, 1877 | 5295, 1705, 1777 |

Paired by seed, livestock left changed by -2.1 a reserve with a standard error of 2.0 and herbivores by -3.0 with 2.8. Neither is clearly more than noise, but goats and pigs ended about 5% fewer in every build tried, so watch them. One reserve of 45,000 ticks took 3.1 s before and 3.0 s after on one thread.

Showcase, 2 game days, 2 seeds: nobody died, 30 dinosaurs, mean health 1.0, comfort 0.923 and 0.923 against 0.929 and 0.920. This was an earlier build of the same rule.

## Choices made (not confirmed by Matt)

The 4 and 8 seconds, the distance to a new spot, the 10 seconds before a spot comes back, 3.5 m for the young, and that trees are not included ("on the ground").

## Tests

- `src/game/wildlife/cropping.zig` and `cropping_test.zig`: the rule, four species filling up over several spots, a small pen with a Triceratops, a goat and a pig, a played Triceratops and goat, and a save that remembers the spot.
- `zig build test -Doptimize=ReleaseSafe` and the scenario scripts of `tests/engine.sh`. The same 9,000 ticks on one thread and on four with a save and reload halfway end in the same bytes.

## Review

An independent review of `3c75da84` found no save, crash or determinism bug and six smaller points, all fixed: hungry livestock never looked past 4 m, young ones pulled back to a cropped spot, a long meal putting off a drink, steps landing inside the old spot, the meal counter, and nearly full goats eating on.

## Left

- Not seen on a GPU or on foot.
