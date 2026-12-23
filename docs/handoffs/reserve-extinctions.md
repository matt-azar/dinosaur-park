# Species that die out in reserves

Status: open

Goats, pigs, Deinonychus and Quetzalcoatlus were gone from most reserves by day 60. They now last on every one of 8 test islands, without the hidden rules that protected rare animals. See [the third round](#without-the-hidden-rules-third-round) first.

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
### Checks

- `tests/run_all.sh -q` passes on the final code. An independent review of the first version found nine defects and a second look at the fixes one more. All are fixed, with tests in `refuge_test.zig`. Films: `tools/film.sh goat` and `pig` with `--reserve --when flee --angle above`.
- 21,600 ticks give the same bytes on one thread and on four with a restart halfway.
- Not run: `dellpc`, a real GPU, playing a goat by hand.

## Without the hidden rules (third round)

The rules that spared species, goats, pigs and nests with few left are gone, and so is the one that steered hunters to Thescelosaurus. With them simply removed, Edmontosaurus and Thescelosaurus died out on all 8 islands. The causes:

- **Nobody minded a grazer's eggs.** Half to nine tenths were eaten, because only carnivore parents went back to the nest. Now the mother feeds within 14 m of it, the herd stays round it, and any grown one of the band keeps raiders off and strikes one that comes.
- **Hunters walked past carcasses to hunt.** Deinonychus set out for a living Thescelosaurus from 300 m at 25% hunger. Now a peckish hunter goes to the nearest carcass within 150 m first. This is what makes pigs last.
- **Females waited alone.** A third of their time no male was near, and their rest stopped at half. Now it counts in full, a rested female walks to a male within 200 m, a male of another herd will do, and small bands find others from 250 m, not 60.

**Then a few islands filled up.** One reached 887 Edmontosaurus on day 114 before food ran out. So illness spreads ([rules](../concepts/animals.md#illness)). It is one commit of its own, "item-249: illness spreads through crowded animals in reserves" (4ee9a9ba). To take it out, revert that commit. A later fix touched it, so expect small conflicts in `livestock.zig`, `contagion.zig` (delete it) and the claim record. The coordinator chose to add it. Matt has not seen the choice.

### Measured (third round)

Lab scripts, 60 days of 720 s, 8 islands from shared starts, one run each, so single species swing widely. Before is `37031a41`. Mean alive on day 60, and islands where the species is gone:

| | Before | No hidden rules, no illness | With illness |
| --- | --- | --- | --- |
| Herbivores | 49.9, most 63 | 330.0, most 632 | 167.1, most 296 |
| Carnivores | 41.8 | 47.1 | 56.5 |
| Goats | 39.8, gone on 0 | 189.5, 0 | 136.9, 0 |
| Pigs | 4.0, gone on 3 | 32.2, 0 | 52.8, 0 |
| Edmontosaurus | 5.6, gone on 1 | 47.6, 0 | 31.0, 1 |
| Thescelosaurus | 2.9, gone on 4 | 179.1, 0 | 64.0, 0 |
| Quetzalcoatlus | 5.0, gone on 1 | 1.9, 3 | 3.2, 0 |
| Deinonychus | 9.8, gone on 0 | 9.9, 1 | 12.5, 0 |
| Tyrannosaurus | 2.2, gone on 1 | 3.4, 2 | 4.8, 1 |
| Allosaurus | 8.5, gone on 1 | 11.4, 0 | 13.5, 1 |
| Species lost, all islands | 11 | 6 | 3 |

**Illness and rare species.** At these figures it did not wipe out small herds. A harsher one did: caught three times as easily and breaking out five times as often, it left Edmontosaurus gone on 2 of 3 islands and Thescelosaurus at 3.7. `outbreak` in `contagion.zig` is the number that matters: each new outbreak goes through a small herd, so it has to be rare.

The project's own comparison agrees: `tools/balance/reserve.py 37031a41 4ee9a9ba --islands 8 --ticks 432000`, two runs an island, mean per reserve. Its days are shorter.

| | Before | After | Change | Verdict |
| --- | --- | --- | --- | --- |
| Herbivores | 66.1 | 204.6 | +138.5 ±27.9 | CHANGED |
| Goats and pigs | 58.6 | 175.8 | +117.2 ±18.6 | CHANGED |
| Carnivores | 55.6 | 56.3 | +0.7 ±4.1 | chance |
| Pigs left | 8.3 | 55.3 | +47.0 ±12.2 | CHANGED |
| Thescelosaurus left | 5.9 | 73.0 | +67.1 ±14.2 | CHANGED |
| Edmontosaurus left | 12.8 | 37.2 | +24.4 ±11.4 | maybe |
| Starved | 0.9 | 11.4 | +10.5 ±5.7 | CHANGED |
| Died of thirst | 2.4 | 7.5 | +5.1 ±2.4 | CHANGED |
| Hunts | 1,045 | 577 | -468 ±82 | CHANGED |

### Choices made (third round, Matt has not confirmed them)

- That illness exists in reserves, and its figures: 15 m, a coin toss a day for each sick neighbor, 2 days, 30% die, 20 days immune, one new case in 1,000 animal days. The played animal is exempt, and so are missions.
- Eaten eggs can now finish a species off if its herd leaves the nest. Matt asked on 2026-12-21 that they should not, and the hidden rule that made sure of it is gone, by his later rule against hidden protection.
- The distances above.
- A park female kept without a male now lays soon after one arrives. She used to need half her interval more.

### Tried and dropped (third round)

- Hunters' ground that shrinks where prey is plentiful: twice the Allosaurus and fewer herbivores, no fewer goats.
- Nursing goats and pigs not breeding: within chance. Kept out for simplicity.
- Smelling carcasses from 75 m instead of 150, prey weighed by its real kick, small prey fleeing to trees: no gain.
- Illness in place of `stock_birth.pace`: goats and pigs reached 1,031.

### Checks (third round)

- An independent review of the first version found eight defects, all fixed. The worst: a lone female stopped after one step toward the male, and illness reached twice its 15 m. A second reviewer read the fixes and found two more: a female could set out for a distant male at half her rest and be called back, over and over (she now waits until 95%), and a sick suckling was not labeled. Both fixed.
- The same bytes on one thread, on four, and after a restart at an odd tick, over 21,600 and 151,200 ticks.
- `tools/film.sh "291,219" --save x1.sav`: an Edmontosaurus herd moving about its nest (project files, `agent-shots/2026-12-23-nest-care/`).
- `tests/run_all.sh -q`: the whole headless suite passed on 08125b0f. After the second review's fixes (560d9ff9), `tests/changed.py` passed but for one test whose figure had to follow the new wait. That test and the illness tests then passed.
- The tables above predate those fixes. `reserve.py 4ee9a9ba 560d9ff9 --islands 8 --ticks 432000` finds no change beyond chance: herbivores 204.6 to 204.4, carnivores 56.3 to 56.9.
- Not run: `dellpc`, a real GPU, playing by hand, a sick animal on screen.

## Left

- `stock_birth.pace` still slows goat and pig births as the island's pasture fills. It is the last rule tied to a count. Without it they reach 700 or more, because the pasture feeds far more goats than a real one would. A goat eats about its own weight a day here. Fixing how much grass grows and how much animals eat is the natural next step, and it touches every herbivore.
- Goats settle near 140 an island, well above the 40 of before.
- A sick goat or pig walks at its usual speed. Only dinosaurs slow down.

- Felling or planting trees rescales the grass a grazed patch has regrown so far (`Pasture.grown` uses today's trees). Settling the patch at that moment would fix it.
- Low findings of the first round's review: prey that keeps its route after a failed jink loses one tick of running (`leapAside` clears the lease), and a flyer fleeing on foot finishes its run before it takes off.
