# Goats and pigs turn with inertia (item-229)

Status: done

Matt (2026-12-22): "It seems like pigs and goats are exempt from the inertia rules that prevent instantaneous pivoting." They were. [Smooth turning](smooth-turning.md) covered dinosaurs only.

Overlap: item-142 claims `src/`. This item edits there under rule 13.

## Cause

- A played goat or pig took the input's direction as its heading in one tick.
- One left to itself turned at up to 7 rad/s bolting and 3.2 rad/s plus its speed otherwise, from the first tick, and could reverse at once.
- A curious goat snapped 60% of the way round to a person twice a second.

## Done

- `Animals.tipCap` and `Animals.steer` (`src/kernels/animals.zig`) are the dinosaurs' `turnCap` and `steerRate` for any animal. Dinosaurs get the same numbers as before.
- `Animals.turnStock` is the only way a goat or pig turns by itself: walking, bolting, butting, looking, drinking and striking, played or not.
- They slow into a turn and walk on through it in a curve, along the way they face. A played one also takes a moment to reach its pace and to stop.
- Saves are unchanged. The turn rate is the row's `heading` less its `pheading`, taken as each tick begins (`stockTurned`). Turn a goat or pig only after that point in the tick, or a reload differs.
- Ranger pickups: a truck could park 7 to 9 m from a standing goat for good, because the route planner counted it as arrived and the catch did not. Both now use the planner's rule (`vehicle_route.serves`), which also refuses a catch through a fence. New routes to the goat in an existing test exposed it.

## Measured

48 reserves of 256 cells, 90,000 ticks (12.5 game days), same seeds, ReleaseSafe in the cloud. Before is dev `e5822e6d` (with item-226 hunting styles). After is that plus this item, before the review fixes, which change only played animals and ranger pickups. Not measured again with items 228 (grazing steps) and 231 (keep away).

| | Before | After |
| --- | --- | --- |
| Goats, pigs lost | 335, 276 | 386, 312 |
| Livestock left | 1795 | 1742 |
| All kills | 1896 | 2095 |
| Herbivores, carnivores left | 5586, 1705 | 5487, 1675 |

Quicker turning does not win the loss back (reach 0.6 and 0.8 m instead of 0.75 and 0.95 gave the same within noise). Nor does quicker acceleration (15 m/s² instead of 9). If goats become scarce, `nature.bunch` is still the knob ([prey senses](prey-senses.md#measured)).

A pig told to walk the other way comes round in about 1.2 s.

## Choices made

Not confirmed by Matt: the figures in `nature` (goat agility 8 rad/s and reach 0.75 m, pig 6.5 and 0.95), a played one's 9 m/s² to its pace and 15 to a stop, and the extra losses above.

## Review

An independent review of the first version found two bugs in played animals, both fixed: a turn during a strike or drink was lost from a save, and running along a fence at an angle slowed to a crawl. Its other points (a doubled turn after a strike, a catch through a fence) are fixed too.

## Tests

- `control_test.zig`: a goat and a pig, played or bolting, gather their turn, never swap sides, move only the way they face and turn quicker than any dinosaur. A played goat keeps its pace along a fence.
- `wildlife.zig`: a goat turning to strike or bolting is the same after a reload in the middle of the turn.
- `cropping_test.zig` (item-228): the small pen's limit for the goat and pig went from 0.6 to 0.8 hunger. Over 24 starts, 7 miss 0.6 with this change and 7 without it, and the pigs average 0.48 against 0.53.
- Every part of `tests/run_all.sh` on the merge with items 228 and 231. The pen test above was the one failure of 1,422 unit tests, and passes after its new limit (rerun with the other livestock tests). The opening scenario (`tests/park.sh`) releases its raptor 4 m over, because an animal now stands on the old spot at that tick. That last part was rerun alone after the move.
- Watched in the Godot frontend in the cloud (software drawing), third person, pig mission: walk, then turn right round.

## Left

- Not seen on a real GPU or in first person.
- Dinosaurs left to themselves still snap to face water or a carcass on arrival (`Routine.face`), as noted in smooth turning.
