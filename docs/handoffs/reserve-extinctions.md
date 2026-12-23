# Species that die out in reserves

Status: open

Goats, pigs, Deinonychus and Quetzalcoatlus are gone from most reserves by day 60. Find what ends each one, then fix the causes. Nothing is built yet.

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

## Leads

- **Goats and pigs** were dying out before tonight (gone on 4 of 8 islands by day 59 on 3227d8c4) and got worse with spoiling carcasses. Their deaths have not been logged. `stock_birth.pace` is a hidden rule that slows births as goats and pigs together near 15% of the pasture patches. At these numbers it hardly acts.
- **Deinonychus**, on d46a0f09, before item-247 and item-246, 6 islands: 40 deaths an island in 60 days. 20.5 were by Allosaurus, 7 by Tyrannosaurus, 5.5 of old age, 4.2 by big herbivores and 0.8 of thirst or hunger. So Allosaurus was already the main killer. With item-247 the species is gone sooner.
- **Quetzalcoatlus**, same runs: 9.7 deaths, 5.3 of old age and 3.2 by Tyrannosaurus. It lays 9.7 eggs in 60 days, because only the oldest female of a band lays (`one_mother`, item-246 kept it, not confirmed by Matt). Too few young may matter more than killers.
- Edmontosaurus boomed to 119 on one of the 8 islands.

These are causes of death by count. Prove each with a paired run that removes it, as item-246 did for herbivore charges.

## How to measure

- Runs of 30 days or less miss it. Use 60 days and 8 islands, about 4 minutes on 4 cores for each version.
- The scripts are in the project files, `/mnt/project-files/balance/reserve-lab/`: `var.sh` runs islands from shared starts, `show.py` prints the populations, `dein.py` the causes of death, `hun.py` the mean hunger. They expect `/tmp/lab/r` for results and a ReleaseFast build given in `EXE`.
- `lab.patch` adds the death log (`LAB_log`) and test switches to a scratch copy of 18c92450. Copy its hooks onto a current copy and never commit them. Scratch builds need `root.link_libc = true` in `build.zig`. The log does not cover goats and pigs yet: hook `reserve_records.death` and `hunting.perish`.
- A generic switch function in Zig needs its name inside the struct that caches it, or every switch shares one value.

## Left

Everything above. Start with the goats and pigs.
