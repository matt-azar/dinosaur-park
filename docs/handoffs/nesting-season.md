# A nesting season

Status: open

Topic 4 of [what else can be more realistic](reserve-realism.md) (item-261). Matt (2026-12-23) said "Do all 5" to a list that had: "Most young would arrive with the rains, followed by lean months. Rare species could miss a year." He also said not to tune for metrics such as species surviving, so nothing was tuned to a population.

## Done

- `nesting.pace` in [nesting.zig](../../src/game/dinosaurs/nesting.zig): how fast a female gets ready for her next clutch depends on the day of the year. 2.5 times the average on day 2 of the rains, a tenth of it half a year later, a smooth curve between. Hunger still counts on top: a thin mother is slower.
- The curve averages 1, so a female lays as many clutches in a year as before. There is no closed window. In life a slow breeder that isn't ready in time lays late, and big slow animals are the least seasonal, so a rare species doesn't lose a year here either.
- One rule for parks, reserves and missions. Goats and pigs are left out: pigs breed all year in life, a park's hunters need a steady supply, and Matt expects them to matter little in 1.0.
- The card and Dave forecast the laying day by the season, in calendar days. In a reserve the old forecast ignored the night. In the dry season the card can say "Waits for the rains. Lays in about 6 days."
- A female without a male near walks to one half a day before she can lay (`seekMate`), whatever the season. A played male can't court a female whose clutch hasn't hatched (`receptive`).
- Nothing new is saved.

## Measured

Three reserves of 256 cells (seeds 31, 32 and 33), 48 days of 720 s each, nobody playing, one run each. Nests at the end of each day, added over the three islands:

| | Rains, days 1 to 8 | Days 9 to 12 | Dry, days 13 to 20 | Days 21 to 24 |
| --- | --- | --- | --- | --- |
| Year 1, nests on an average day | 68 | 10 | 2 | 37 |
| Year 2 | 43 | 10 | 4 | 28 |

- Dinosaurs in a new reserve grow from about 95 to 275, 264 and 325 in the first eight days, because the game starts at the peak of the season with healthy adults. In the 30-day run of [body condition](body-condition.md), on the first island, there were 175 on day 9. After that they fall through the dry months and rise again with the next rains.
- Island 32 fell to 68 dinosaurs after two years, the others stood at 202 and 235. No run without the season was made to compare, so this says nothing about the cause.

## Choices made (not confirmed by Matt)

- The peak on day 2, so that most young hatch in the first week of the rains. The first nests come about four days before them.
- 2.5 times at the peak and a tenth at the quietest. Faster would let a Deinonychus lay again before her last eggs hatched.
- The season in parks too.

## Tests

```sh
tests/unit.py nesting: condition:
tests/changed.py
```

- Every species over ten years: the same number of clutches within 5%, over 80% of them in the half year around the start of the rains, and never two unhatched clutches.
- 9,000 ticks of a reserve gave the same bytes on one thread, and on four with a restart halfway.
- An independent review of 5fb4baa6 found a wrong card text, long waits beside a male in the dry season and courting while on eggs. All are fixed.
- `tests/run_all.sh -q` passed once at the end, before the last rebase.
- The new line on the card was not looked at on screen.

## Left

1. Matt's word on the choices.
2. Fold this into [animals](../concepts/animals.md) and delete it.
