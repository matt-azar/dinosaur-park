# Balance runs

Run these only when Matt asks. "Don't worry about tuning things to meet artificial metrics like ensuring species survive. We can't keep doing that for every single change" (Matt, 2026-12-23). An ordinary change to animal behavior needs realistic figures and a check that it works.

`tools/balance/reserve.py` answers one question: did this change move the balance of a reserve, or is it chance? Use it instead of writing another script with its own seeds.

```sh
tools/balance/reserve.py                  # the commit you branched from, against your checkout with its edits
tools/balance/reserve.py c7406c11^ c7406c11     # two commits
tools/balance/reserve.py --islands 48     # sharper: chance shrinks by about 30%
tools/balance/reserve.py --first-island 25     # the same comparison on 24 fresh islands
tools/balance/reserve.py --store          # only make the "before" result of origin/dev
tools/balance/reserve.py --same           # an unchanged build against itself
tools/balance/reserve.py --help
```

Each side plays 24 islands of 256 cells for 90,000 ticks (12.5 game days) with nobody playing. Every island is played twice with different luck: `park new SEED` makes the island, and `park run --seed N` changes only what happens on it. On 4 cores a side takes about 2.5 minutes to build and 1.5 minutes to play.

## Stored results

A side that was played before is read from the store, so the usual run builds and plays only your version. The store is `balance/` in the project files where that folder is mounted, otherwise `~/.cache/dinopark-balance/store`. `PARK_BALANCE_STORE` overrides it. Results are keyed by the content of `src/`, `data/` and `build.zig*` with the run's settings, the Zig version and the way results are measured. Commits that touch only documents share a result, and a changed file never reuses an old one. More islands add to a stored result.

## Reading the table

| Column | Meaning |
| --- | --- |
| before, after | Mean of one reserve. `left_*` is animals alive at the end, the rest are totals over the run |
| change | After minus before |
| chance | How far apart two sets of runs of the same build are, in 19 cases out of 20 |
| CHANGED, maybe | Beyond three, or two, standard errors |

Checked on dev `b7b80077` on December 22, 2026, by splitting four runs of each island 400 ways. With nothing changed, 3 to 4% of rows said `maybe` and 0.2% said CHANGED. A table has about 50 rows, so expect a `maybe` or two from chance alone. Believe a row you predicted. Confirm one you did not with `--first-island 25`, which plays 24 islands the first run did not use. More islands with `--islands` make the table sharper but include the ones that raised the flag.

A change the size of the chance column is flagged only about half the time. To be found four times in five, on that build, it must be about 8 herbivores of 106, 5 goats and pigs of 24, 2 carnivores of 33, or 5 kills of 50 a reserve. A smaller effect needs more islands: four times as many halve the chance column. Do not report a change inside it as a result.

## Counting something else

`--probe SCRIPT.py` runs your script on a scratch copy of each side's source before it is built. Have it add prints to standard error that start with a word in capitals, such as `KILL allosaurus goat 12.5`. Each distinct line, numbers left out, becomes a row (`KILL_allosaurus_goat`). The script must work on both versions. Nothing reaches the checkout.

The command covers reserves only. For a park's income see [the economy runs](../tools/economy/README.md).
