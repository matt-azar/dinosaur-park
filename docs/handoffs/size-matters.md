# Big prey is hard for one small hunter

Status: done

Matt (2026-12-23) said yes to "Shall I make large prey harder for one small hunter to bring down?" (item-266). The pack trainer had shown one Deinonychus killing a grown Edmontosaurus, 70 times its weight, in about 30 seconds.

## Done

- **Small jaws, thick hide** (`heft.hide`). Catalog health hardly grows with the body, so a small bite did far too much. Past eight times the hunter's weight a bite counts by the cube root of the difference: 0.49 for Deinonychus on a grown Edmontosaurus, 0.43 on a Triceratops. Every other pair of hunter and prey under eight times is unchanged, Allosaurus on Edmontosaurus for one.
- **A big animal's kick is worth more and throws a small one off** (`heft.of`, `heft.throw`). The same cube root the other way. The small one stumbles, loses the bite it was at and can't bite for 1.5 s. Thrown and badly hurt (30 to 60% health, by hunger), it gives up and runs.
- **No rule for packs.** A kicking animal hits one hunter at a time, so the others go on biting.
- **Hatchlings stay easy prey.** A bigger animal's weight counts only as it grows.
- One implementation for the AI, the played animal, the trainer and the Quetzalcoatlus' own reckoning of danger (`safe_prey`), in every mode. No new save state.

## Measured

`tools/training` arena, four grown Edmontosaurus, 80 to 190 hunts a row. The same trained loner's brain steers every hunter, on islands it never saw.

| Hunters | Killed before | Killed after | Hunters lost a hunt, after |
|---|---|---|---|
| 1 | 85% in 30 s | 0% | 0.82 |
| 2 | | 41% in 43 s | 0.76 |
| 3 | | 82% in 36 s | 0.18 |
| 5 | | 88% in 26 s | 0.07 |
| 6 | | 93% in 22 s | 0.02 |

- A loner trained for 5 minutes against the new rules ended with no kills. It learned to keep away.
- Today's hunting code: packs of 3 to 6 killed 4 to 12%, and 10 to 14% before, on about 80 hunts each. The game's lone hunters did not try before either.
- One loner on hatchling Edmontosaurus (88%), today's code on Thescelosaurus (85% alone, 91% as five) and five on hatchling Triceratops (92%) are the same before and after.

## Choices made

Not confirmed by Matt: eight times the weight as the limit, the cube root, and 1.5 s to recover.

## Tests

```sh
tests/unit.py heft "strike:" "young prey" "safe prey" control
tests/changed.py
```

`tests/changed.py` and `tests/run_all.sh -q` passed. A new reserve gave the same bytes after 6,000 ticks on one thread and on three with a restart halfway. An independent review found that a zero blow could throw a carnivore and that the Deinosuchus lunge bypassed the hide. Both are fixed.

## Left

- Not looked at on screen. The stumble and flinch are the ones a bite already causes.
- A played animal can skip the 1.5 s by starting to eat or drink.

- `tools/training/train.py` stopped once with NaN after a learning batch of one row (`g.std()` of a single value). Reported to item-260, which owns it.
