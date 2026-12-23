# Species that die out in reserves

Status: open

Goats, pigs, Deinonychus and Quetzalcoatlus were gone from most reserves by day 60. Deinonychus and Quetzalcoatlus now last. Goats and pigs last longer but still die out in many.

## Matt's rules

- 2026-12-22: "Don't add superficial fixes. Any solutions should add realism. The true fix is making animal behavior and the environment realistic enough that overpopulation naturally fixes itself." No caps, no births tied to a count, no hidden protection for rare species.
- 2026-12-22: "Don't leave things that obviously make no sense."
- He asked for spoiling carcasses, longer meals and drinks, large carnivores hunting small ones (item-247), fewer pond fish and calmer big herbivores. If a fix would weaken one of these, bring him the choice.
- The coordinator asked for this follow-up on 2026-12-23. Hunters' ground (item-246) is its call too, and still waits for Matt's look.

## Where it stands

8 islands of 256 cells, 60 days of 720 s, with item-246 on 50ff0668. Mean alive, and islands where the species is gone on day 59:

| | Day 20 | Day 30 | Day 40 | Day 59 | Gone |
| --- | --- | --- | --- | --- | --- |
| Goats | 4.8 | 3.1 | 2.0 | 0 | 8 |
| Pigs | 6.1 | 1.2 | 0.1 | 0 | 8 |
| Deinonychus | 9.8 | 8.2 | 8.0 | 2.8 | 7 |
| Quetzalcoatlus | 3.8 | 3.6 | 1.9 | 1.0 | 6 |
| Thescelosaurus | 15.6 | 8.2 | 4.6 | 4.2 | 2 |

(Before item-249.)

## Done

- **Goats and pigs starved beside good grass.** Grown females were too hungry to breed about 60% of the time. The herd called them back to a bare grazing ground, and they slept through the night hungry. Now a hungry one stays where the grass is about as good or better (`stock_routine.grazedOut`), and at night it gets up at 40% hunger and grazes down to 20% (`forages`). Births in the first 20 days rose from 8.9 to about 16 goats and from 6.8 to about 16 pigs an island with either half alone.
- **Fleeing animals made senseless moves.** They ran round a lake into the hunter, zigzagged from cell to cell while the hunter ran straight, circled a point they had missed, and stopped with the hunter behind them. See [flight](../concepts/animals.md#attacks-and-defense). These are fixed because they made no sense. They did not save a species.
- **Large carnivores hunt small ones from 75% hunger**, not about 57% (`outsized.peckish`). This is what saves Deinonychus and Quetzalcoatlus.

## Measured

Lab copy, 60 days of 720 s, one run on each of 16 islands. Both columns have the goat, pig and flight fixes. Mean alive on day 59, and islands where the species is gone:

| | At about 57% | At 75% |
| --- | --- | --- |
| Deinonychus | 1.0, gone on 12 | 8.6, gone on 1 |
| Quetzalcoatlus | 0.2, gone on 13 | 4.2, gone on 2 |
| Goats | 4.2, gone on 9 | 2.2, gone on 10 |
| Pigs | 3.2, gone on 15 | 0.6, gone on 15 |
| Herbivores | 50.9, most 70 | 49.6, most 91 |
| Carnivores | 31.2 | 40.8 |

At 85%, on 8 of the islands, both small carnivores lasted everywhere and died mostly of old age. With large hunters unable to hurt Deinonychus at all it also lasted on all 8, which shows that hunting ended it.

The finished game, `reserve.py d5ccafbb 5de36ba4 --islands 8 --ticks 432000`, 16 reserves a side. Its 60 days are 7,200 ticks each, so this is 40 of the lab's days. Mean left, and reserves where the species is gone:

| | Before | After | Verdict |
| --- | --- | --- | --- |
| Deinonychus | 2.9, gone in 8 | 9.5, gone in 1 | CHANGED |
| Quetzalcoatlus | 1.1, gone in 9 | 4.4, gone in 1 | CHANGED |
| Goats | 1.9, gone in 7 | 6.0, gone in 3 | beyond the chance column, not flagged |
| Pigs | 0.7, gone in 13 | 3.2, gone in 6 | maybe |
| Goats and pigs | 2.6 | 9.2 | maybe |
| Carnivores | 40.4 | 51.3 | CHANGED, mostly the two small kinds |
| Herbivores | 61.7, most 75 | 56.2, most 95 | mean within chance |

Over the lab's longer 60 days, on an earlier version of the fixes, goats and pigs still died out in most reserves (table above). The finished game has not been run that long.

## Choices made

- 75% is the coordinator's call, not Matt's (2026-12-23). He asked that large carnivores eat smaller ones "if they get hungry enough", and 57% was our own figure. `outsized.peckish` is the one number to change.
- 40% and 20% hunger for goats and pigs, the 40 m within which a hunter counts as chasing, and the quarter of the hunter's mass for the sidestep are mine.
- `data/examples/attractions.json`: the last hatch moved two cells (72,36 to 72,38), because an animal now stands there at that tick.

## Tried and dropped

- A hungry leader still leading, and hungry stock ignoring calm carnivores: no use.
- Only the weaker band blocked from nesting, or strays not blocking: large hunters doubled in the first, no help in the second.
- Every Quetzalcoatlus female lays: more eggs, no more survivors.
- Nocturnal animals resting longer by day, trees and slopes slowing big hunters, small hunters settling away from large ones: no gain beyond chance.

## How to measure

- Runs of 30 days or less miss it. Use 60 days and 8 islands, about 4 minutes on 4 cores for each version.
- The scripts are in the project files, `/mnt/project-files/balance/reserve-lab/`: `var.sh` runs islands from shared starts, `show.py` prints the populations, `dein.py` the causes of death, `hun.py` the mean hunger. They expect `/tmp/lab/r` for results and a ReleaseFast build given in `EXE`.
- `lab-249.patch` adds the logs (`LAB_log`, `LAB_trace`) and every switch tried here to a scratch copy of 747aafd6. `stock.py` prints births, deaths and hunger of goats and pigs, `chase.py` how chases end. Never commit it.
- A generic switch function in Zig needs its name inside the struct that caches it, or every switch shares one value.

## Tests

- `tests/changed.py` passed on the first version, `tests/run_all.sh -q` on 5de36ba4.
- A 21,600-tick reserve gives the same bytes on one thread and on four with a restart halfway.
- `tools/film.sh deinonychus --reserve --when flee --angle above`: it slips past a charging Triceratops and runs off in a line. An Allosaurus chase was not filmed.
- Not run: `dellpc`, a real GPU, or play in first person. The effect on parks was only covered by the suite.

## Left

- **Goats and pigs.** Large and small hunters cause nearly all their deaths: 60 goats and 45 pigs an island in 60 days, against 45 and 32 born. Allosaurus takes the most. Pigs stop being born after day 20 to 30, when too few are left to meet a mate. Leads, untested: lone animals looking farther than 60 m for a herd (`stock_bands.join`), goats fleeing to steep ground and pigs into thick cover, a boar or sow that stands up to a Deinonychus.
- `hunting_select.stockAvailable` and the "fewer than ten left" rule in `takes` still spare rare prey until a hunter is 85% hungry. That is the kind of hidden protection Matt ruled out.
- Low findings of the last review: prey that keeps its route after a failed jink loses one tick of running (`leapAside` clears the lease), and a flyer fleeing on foot finishes its run before it takes off.
- `stock_birth.pace` is a hidden limit on births too, though it hardly acts at these numbers.
