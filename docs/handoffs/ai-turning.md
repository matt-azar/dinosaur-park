# Dinosaurs turn at their own pace
Status: open

Claude@cloud-turning · Dinosaur Park 0.5.1-dev · December 24, 2026 · item-275

Matt (2026-12-24): "You need to apply common sense on this sort of thing. Is there anything else you skipped and needs to be fixed because you interpreted it too literally?" The played animal has turned smoothly to drink and feed since `fac751e`. Those the game controls still snapped round in one tick.

## Done

- `Animals.turnOnSpot` (src/kernels/animals.zig) is the one way to turn on the spot. The played animal (`behavior.turnTo`), the walker, swimmers and flyers taking off all use it, at `turnCap` and `steerRate`.
- A routine asks with `Routine.facePoint`, `faces` or `faceTo` in each step. The step loop hands the heading to the walker (`DinoBatch.face`, `GO_FACE` with the heading in `w0x`), so a reserve animal stepped every third tick still turns every tick.
- It comes round before it drinks, eats (feeder, tree, carcass, eggs, fish) or breaks a fence. Within 0.35 rad it begins and eases through the rest. Where a fence stops the turn (`behavior.jammed`) it begins from where it stands.
- Watching, greeting, waiting at a carcass, sparring, defending, standing off from a fire and turning to prey at arm's length use the same turn.
- A guard strikes what is within the played animal's `strike.arc`. Stegosaurus and Ankylosaurus keep the tail toward the foe and strike once it is beside or behind.
- A Quetzalcoatlus comes round as it climbs. Shot down, it falls along its course.
- The played animal's body no longer snaps to its target when a blow lands.
- Prey in a Deinosuchus's jaws swings across them, goats and pigs too.
- Goats and pigs already turned this way everywhere (`turnStock`, item-229).

## Measured

One seed each, the parent `a4c1386a` against this work. The differences in meals, drinks and kills are too small to mean anything.

| | before | after |
|---|---|---|
| Showcase, 27,000 ticks: meals / drinks / kills | 458 / 632 / 19 | 478 / 616 / 20 |
| Reserve 12345, 32,400 ticks: meals / drinks / kills | 26,096 / 9,156 / 67 | 26,046 / 9,091 / 67 |
| Reserve: deaths / blocked | 269 / 2,967 | 223 / 2,498 |

The `SWAY` line counts only turns the walker makes, so it could not see the old snaps, and its pivots go up.

## Choices made

Not confirmed by Matt.

- A Brachiosaurus with its back to the water takes about 12 s to come round. A foe behind a big herbivore is safe from its horns or kick until it has turned.
- An aimed blow can land before the played animal has come all the way round. Damage is unchanged.
- An animal held by a Deinosuchus swings at a fixed rate, and a Deinosuchus hauling its catch keeps its fixed 0.8 rad/s.

## Tests

- `tests/unit.py turning strike: "herd routine"`
- `tests/changed.py` on the first commit: every check passed, 1,683 unit tests.
- 1,800 reserve ticks on one thread, and on four with a restart halfway: identical saves.
- `tools/film.sh brachiosaurus --when to_water --need thirsty --seconds 30 --angle above`, also a Triceratops and a Quetzalcoatlus takeoff. Drawn in software, not on a GPU.
- On top of item-273's fence fix (`docs/handoffs/player-chase.md`), its probes give the same counts: Tyrannosaurus, Spinosaurus, Allosaurus and Deinonychus bite at 48 of 48 spots by a pen corner, and in 39, 37, 38 and 39 of 40 random fence layouts. A hunter that has begun to turn in `bite.close` finishes the turn, or it dithered at a fence.
- An independent review found the narrow strike angle and a played herbivore turning away from a target it touched. Both are fixed. The merge with item-273 came after it and was checked with the probes and tests only.

## Left

- Matt's look at it in play.
