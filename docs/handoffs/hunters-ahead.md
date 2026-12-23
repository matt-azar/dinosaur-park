# Hunters think ahead

Status: done

Topic 3 of [smarter animals](animal-minds.md) (item-264). Matt (2026-12-23): "Do all 6."

## Done

All in `src/game/dinosaurs/chase.zig`, used by `bite.quarry`, `bite.close`, `hunting.pursue` and `Routine.hunt`. The same in parks, reserves and missions. No new save state.

- **Cutting the corner** (`aim`). Within 45 m of moving prey, over open ground, a hunter leaves its route and runs to where the prey will be when it gets there, up to 4 s ahead. It knows only how the prey runs now, not its route. A fence or shore ahead of the prey shortens the lead. Before, it ran at where the prey was, and only within 14 m.
- **The dodge still works.** It takes three quarters of the lead, less from 10 m and none within 3 m of its jaws.
- **Giving up** (`toll`). The 32 s of a chase now count by how it goes: four times as fast while it falls behind (8 s), twice while the gap holds or while it gains only by a sprint it can't keep up (16 s), and a quarter while it would catch up within 4 s. It judges only over open ground, because a way round a pond says nothing about who is faster. A bite restarts the clock, as before.
- **Rest after it** (`recovery`). 15 s if it gave up fresh, up to the old 45 s if it is out of breath. It looks after the prey for 3 s first. A Tyrannosaurus still trails prey that bleeds.

## Measured

Before the review fixes below. 8 reserves of 256 cells, twice each, 90,000 ticks (12.5 days), on the same islands. This shows that the feature happens and moves nothing else. A mean of one reserve:

| | Before | After | Chance |
| --- | --- | --- | --- |
| Chases given up with breath left | 5.6 | 17.9 | ±4.9 |
| Chases given up out of breath | 19.4 | 19.9 | ±3.4 |
| Animals killed | 43.2 | 44.9 | ±3.7 |
| Carnivores left | 49.1 | 49.6 | ±3.3 |
| Herbivores left | 241 | 245 | ±12 |

## Choices made

Not confirmed by Matt: every figure above (45 m, 4 s ahead, three quarters of the lead, 8 and 16 s, 15 to 45 s of rest).

## Tests

```sh
tests/unit.py chase stalk bite:
tests/changed.py
```

One thread, and four threads with a restart halfway, gave the same bytes over 12,000 ticks on a reserve. The full suite passed. One Allosaurus hunt was watched from above in software drawing (stalk, rush, bite). Giving up was not watched on screen, and nothing was run on `dellpc`.

## Review

An independent review found that a fence beside the straight line could end a hunt, that a hunter no longer squeezed through a crowd to its prey, and that it slowed too early for prey running at it. All three are fixed (`chase.open`, `bite.close`) and were rechecked with the same scenes.

## Notes for others

- Item-255: a few lines changed in `hunting.zig` (`pursue`) and `behavior.zig` (`hunt`, the end of a chase).
- Pack roles (topic 4) can use `chase.aim` for the ones that lie in wait, and `chase.closing` to tell a drive that is failing.
- The pack trainer's comparison with the game's own hunters has a new baseline.

## Left

1. Hunters of the player on foot (`hunting_owner.zig`) and swimmers (`wild_water.pursue`) still head for where their prey is.
