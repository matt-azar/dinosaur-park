# Animals find their own water and explore

Status: open

Topic 6 of [smarter animals](animal-minds.md) (item-268). Matt (2026-12-23): "Do all 6", then "Along with 6, make animals explore more often, especially carnivores". Earlier the same day: "animals should rarely die of thirst if they know of a viable water source".

## Done

Reserves and survival only. In a park everything lies inside the exhibit's fence. `src/game/dinosaurs/explore.zig` holds it, for dinosaurs, goats and pigs.

- **What a band knows.** Every 8 s an animal takes in the ground round it. Water within 60 m and ground it has been over go into its band's memory. `Animals.bank` offers only banks near the animal or near remembered water. Water found gone is forgotten.
- **New to the island.** A band with no memory yet (founders, animals the player places, older saves) learns the nearest water at its first look, so nobody starts lost.
- **Lost.** One that knows no water searches from a need of 0.2: low ground first, where its band has not been. A band searches the same way together. Goats and pigs follow their leader.
- **Failing water.** Out of reach of water, a place is worth only as much as the best water the herd knows (`trek.supply`), so good grass no longer keeps a herd whose one pond is drying up. A band gives up a clutch once hardly any water or food is left beside it (`trek.forsaken`).
- **Seasonal journeys** (`trek.zig`) weigh only known places. If none will do, the herd walks on to unseen ground. A pond that its drinkers have lowered or fouled now counts as failing, not only one the drought has lowered.
- **Exploring.** Packs go 80 to 180 m out together about once a day and come home, unless rivals took their ground. Herds go 50 to 90 m about once in four or five days and stay if they like it. Single members also go and look, hunters and curious ones more, and three times as often if the band knows only one water. Nobody leaves a clutch for it. Swimmers and Quetzalcoatlus do not go on these trips: they stay by their lake or fly over the whole island anyway.
- **Thirsty animals on the way to food** (the loose end of [animal memory](animal-memory.md)). Hunger as great as thirst kept them walking past water. Thirst kills in 90 s and hunger in days, so thirst now ends the walk (`risk.pressing`), and a very thirsty animal drinks at water it passes.
- Saves: two more kinds of place in each band's memory, `sighted` and `scouted`. Older saves open.

## Measured

Six reserves of 256 cells, 90,000 ticks (12.5 days), nobody playing, one run each on the same islands and seeds, before (`1624d8ec`) and after. A temporary print listed every dinosaur dead of thirst.

| Island | Before | After |
| --- | --- | --- |
| 1, 2, 4, 5, 6 | 2, 0, 2, 1, 1 | 0 each |
| 3 | 13 | 37 |

On island 3 about 80 Thescelosaurus and some Triceratops lived off one small pond, which dried up on day 11. The next water is 150 to 250 m away, and most died before they found or reached it, starving as well. Before this work they knew every lake from the start. One run an island can't tell a small difference from chance. The runs took about as long as before (37 to 50 s), and a big island was not timed.

## Choices made

Not confirmed by Matt.

- Water is smelled from 60 m, and remembered for up to about 40 days.
- Ground a band has been over fades by half in two days, so it goes back to look again.
- A band abandons its eggs when the water or food beside them falls below 0.12 of full.
- Bands do not learn from other species or other herds.

## Review

One independent review of `c249d665` found saves, memory safety and determinism sound by reading. It found two serious faults in behavior (goats never searched once their remembered pond had gone, and a shore under a risen lake counted as unknown) and three minor ones. All are fixed. The fixes and the rules on failing water came after it and were not reviewed again. They add nothing to saves.

## Tests

```sh
tests/unit.py explore: trek: risk: memory:
tests/changed.py
```

The whole suite passes at `f0b8298e`. 6,000 ticks of a reserve give the same bytes on one thread and on four with a restart halfway.

## Left

1. Matt's look. Nothing here was watched on screen.
2. Goats and pigs explore too since [item-274](livestock-roam.md), as a herd and never alone.
3. Herds that share one small pond could leave it sooner (island 3).
