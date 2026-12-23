# Small carnivores keep clear of big plant eaters

Status: done

item-270. Matt (2026-12-23): "look into deinonychus and quetzalcoatlus dying on day one."

## Why they died

In a full reserve (`--stock full`, 1,104 dinosaurs) nearly every blow that killed them landed while they were already running away.

- A small carnivore minded bigger carnivores but no plant eater, so it strolled and rested within the 5 to 7 m where a Brachiosaurus or Triceratops charges it.
- That near, a charge begins in contact. The small one leapt aside in the same tick as the blow began, and the blow landed half a second later while it was still picking up speed. One blow often kills.

Ordinary reserves had it too, less often: 3 Deinonychus killed by Brachiosaurus in two days on three islands.

## Done

- **They give giants room** (`wary.berth`, `giveWay`). Deinonychus, Quetzalcoatlus on the ground and young carnivores stay 4 m beyond where they would be charged, and take another way if theirs leads past one. Not when the giant sleeps, not on a hunt or at a meal, and less the thirstier they are.
- **A dodge in time works** (`herd.dodge`). One that sees the charge gets clear before the blow. One hit from behind, lying down or at its bite can still be struck.

## Measured

Day one (7,200 ticks) of the full reserve, island 31, one run each, and two days on three ordinary islands (31, 7 and 12). One run each, so this shows that it works, not a balance.

| Killed | Before | After |
| --- | --- | --- |
| Deinonychus, full reserve (55) | 36 | 14 |
| Quetzalcoatlus, full reserve (44) | 5 | 1 |
| Deinonychus, three ordinary reserves | 3 | 1 |

In the runs before the review fixes, the carnivores of the ordinary reserves hunted and ate as much as before. In the full reserve there is about 12 m between dinosaurs, so some are still taken from behind.

## Choices made

Not confirmed by Matt: the 4 m, and that a charge from behind still hits.

## Tests

```sh
tests/unit.py wary "herd routine"
tests/changed.py
```

`tests/changed.py` and `tests/run_all.sh -q` passed. The full reserve gave the same bytes after 1,800 ticks on one thread and on three with a restart halfway. One Deinonychus was filmed from above in the full reserve for 16 s. An independent review found that giants could hide a nearer hunter from it, that they could fill its list of dangers, and that one lying down got away for free. All three are fixed, with a test for the first two. Not run on `dellpc`.

## Left

1. Matt's look at the figures above.
