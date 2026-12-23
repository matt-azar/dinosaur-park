# Quetzalcoatlus nest on crags and choose safe prey

Status: done

item-262. Matt (2026-12-23): "Make quetzalcoatlus smarter. They should be able to establish their nests in safe areas like mountains and should be more selective in going after primarily safe prey, since they can easily travel long distances."

## Done

- **Nests** (`nest_site.scout`, `seek`). A female whose eggs are due flies to steep, high, open ground within 240 m and lays there. Until then her card says "Looking for a safe place to nest." (`Block.scouting`, last in the list, so older saves open). A female courted by the player's male lays beside him at once. The site is worked out from the land each time and never stored. In a park she stays in her exhibit, so a hill inside it counts.
- **Raiders** on foot, pigs included, count a nest on steep ground as up to three times as far away (`nest_site.climb`). This holds for every species' nests.
- **Food** (`safe_prey.zig`). She passes up a meal that could cost more than 15% of her health, by the prey, its herd or a bigger carnivore near it. Hunger relaxes this from 60%, and at about 95% she takes nearly any risk. It covers living prey, carcasses, fishing spots and hunts outside an exhibit.
- **Range.** In a reserve a flyer sees food from 320 m (it was 70 to 140), goes 2.5 times as far for it, and flies to living prey instead of walking (`wild_flight.swoop`).
- **Charged on the ground** by a plant eater, it takes wing and remembers the place (`wild_flight.charged`). It used to drink on while a nesting Thescelosaurus kicked it.

## Measured

Before the review fixes below. 8 reserves of 256 cells for 64,800 ticks (9 days), one run each, on the same islands:

| | Before | After |
| --- | --- | --- |
| Nests on steep ground (grade 0.6 or more) | 2 of 11 | 12 of 12 |
| Height of the nests above the sea, mean | 3 m | 26 m |
| Health lost to Thescelosaurus, whole lives | 4.5 | 0.7 |
| Health lost to all animals but its own kind | 15.7 | 11.7 |

Its young grew up and stayed fed on every island where eggs had hatched. Rival fights among Quetzalcoatlus are unchanged and remain what hurts them most.

## Choices made

Not confirmed by Matt: 15% of its health, 40 m from bigger carnivores, 320 m of sight, 2.5 times the range, 240 m to the nest site, and that a raider counts a crag nest as up to three times as far. Flyers do not go farther for other animals' eggs than before.

## Tests

```sh
tests/unit.py "safe prey"
tests/changed.py
```

The full suite passed. A reserve gave the same bytes on one thread and on three with a restart partway. An independent review found that a courted female could stall, that a loaded save could lose the father until the next census, and three smaller points. All are fixed. Not filmed, and not run on `dellpc`.

## Left

1. Matt's look at the figures above.
