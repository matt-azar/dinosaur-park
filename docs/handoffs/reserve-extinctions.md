# Species that die out in reserves

Status: open

Goats, pigs, Deinonychus and Quetzalcoatlus were gone from most reserves by day 60. They now last in most: over 60 long days goats die out on 1 of 16 islands and pigs on 6.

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

## Goats and pigs (second round)

Hunting causes 9 in 10 deaths, over half of all chases ended in a kill, and a hunter that fails tries again until it is fed. So speed, dodging, sharper eyes or more food alone made no lasting difference. A goat spent no more time on steep ground than chance, and an 8 t hunter climbed it as easily. What works is several things together:

- **Refuges.** A bolting goat makes for crags and a pig for trees, and their herds feed and sleep there while they are not hungry. Big dinosaurs run slower there and prefer prey in the open until 85% hungry. Rules and names are in the [animal guide](../concepts/animals.md#attacks-and-defense).
- **Sprint and jink**, on the same stamina and rules as small dinosaurs, for the played goat and pig too. Hunters sprint after them.
- **Food and water.** Grass under trees grows back faster, goats strip leaves, pigs root for fruit. 3 days between drinks for goats and 2 for pigs, 1.5 before.
- **A hunter smells prey 150 m off**, not the whole island. A herd of under four sets out to join one up to 250 m away, not 80.

Lab scripts, 60 days of 720 s, 16 islands, one run each. Before is `bc1f434d`. Mean alive on day 59, and islands where the species is gone:

| | Before | After |
| --- | --- | --- |
| Goats | 4.8, gone on 7 | 59.9 (median 12), gone on 1 |
| Pigs | 0.9, gone on 14 | 4.0, gone on 6 |
| Neither left | 5 | 1 |
| Deinonychus | 7.4, gone on 2 | 11.1, gone on 0 |
| Quetzalcoatlus | 2.1, gone on 6 | 4.2, gone on 0 |
| Thescelosaurus | 4.4, gone on 5 | 5.0, gone on 7 |
| Herbivores | 43.1 | 57.5 |
| Carnivores | 39.4 | 46.6 |

**Booms.** A few islands carry over 100 goats. The highest reached 298 goats and pigs around day 60 and had settled near 190 by day 120.

`tools/balance/reserve.py` over 60 shorter days (480 s), 8 islands twice each, `4b10bdbe` against `c6ff254e`. Goats and pigs left 9.2 to 42.7, Deinonychus 9.5 to 13.6 (both "maybe"). Quetzalcoatlus lost 1.12 to 0.12 and hunts 607 to 995 ("CHANGED"), carnivores and herbivores within chance. Hunters chase more often and fail more often.

### Choices made (Matt has not confirmed them)

- Every figure above, the sprints (1.7 times the run for goats, 2.4 for pigs) and the three times quicker growth under trees at 25% cover.
- The played dinosaur keeps full speed on crags and among trees. The AI's does not.
- Hunters sprint after goats and pigs in parks too.
- `tests/year.sh` tolerates a hatch whose spot is occupied, as `operations.sh` does. An animal now stands there at that tick.

### Tried and dropped

- Pig herds closing ranks, with small hunters passing over three or more grown pigs: no help.
- Pigs standing against a hunter for 30 s, not 9: not kept, the result was as good without.
- Refusing prey on crags outright: it amounted to a hidden protection.
- **Removing the hidden rules** (`hunting_select.stockAvailable`, "fewer than ten left" in `takes`, `stock_birth.pace`). On 8 islands Edmontosaurus and Thescelosaurus then died out on all of them. They stay until those two can last on their own.

### Checks

- `tests/run_all.sh -q` passes on the final code. An independent review of the first version found nine defects and a second look at the fixes one more. All are fixed, with tests in `refuge_test.zig`. Films: `tools/film.sh goat` and `pig` with `--reserve --when flee --angle above`.
- 21,600 ticks give the same bytes on one thread and on four with a restart halfway.
- Not run: `dellpc`, a real GPU, playing a goat by hand.

## Left

- Pigs still die out on about a third of islands. The last ones are killed or die of old age without a mate.
- The hidden rules above. Edmontosaurus and Thescelosaurus need a natural way to last first.
- Felling or planting trees rescales the grass a grazed patch has regrown so far (`Pasture.grown` uses today's trees). Settling the patch at that moment would fix it.
- Low findings of the first round's review: prey that keeps its route after a failed jink loses one tick of running (`leapAside` clears the lease), and a flyer fleeing on foot finishes its run before it takes off.
