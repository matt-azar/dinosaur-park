# Reserve stepping

Status: done (landed in 5f3d568; Left is notes for review)

Grok Build@dellpc.

## Done

A park still steps every living dinosaur every tick. A reserve steps every living dinosaur every third tick, staggered by its number (`turn = tick + number`, `turn % 3`), with `stag` set and a walk lease of 3. An animal that is busy is due every tick, with lease 1. A carcass is still due once a second (`turn % 15`). The camera arguments of `dino_due` are ignored, so where the player looks and which graphics preset is on do not change who steps, including in the first `Dinosaur.VIEW_FROM` ticks. `walkStep`, `slideAlong` and `shuffle` were not changed. The Godot signature is the same. The parent updated the comments in `dinosaur.gd` and the Cost bullet in `docs/concepts/reserve.md` so they describe this schedule. The call still passes the camera arguments.

Busy, from the row: `State.HUNT` (a stalk or a chase), `State.AMBUSH` (the strike from the water), `State.EAT` when the carnivore flag is set (feeding on a kill), `State.FLEE`, `State.FIGHT`, `State.SWIM`, `State.RETURN_BANK` (swimming back to shore), or the owner on foot within 40 m. Near the owner is `player_on` and a flat distance to `(player_x, player_z)`.

## Measured

Headless, `--fixed-fps 60`. Park `TICKS` is identical before and after. The lines below are from the worktree, before the feeder commit. The parent remeasured on `dev` after that commit: the showcase line moved with the feeders and then stayed put when stepping landed, and the reserve after-line, Low and Ultra all matched the after-line here.

Parent, after the feeder commit and before this schedule: `TICKS 300 browsed=15 dead=0 died=0 habits=1443563494 staff=4,2,1,2,10,10,2,6,1,1 grass=2184.92 gardens=19 manager=Dave/0 money=955042 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10622.4 needs=408.90 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=28`

Parent, after this schedule, the same showcase command, the same line. Reserve, Low (`--preset=0`) and Ultra (`--preset=3`) all printed the after-line below. The reserve before-line on that tree matched the before-line below.

Showcase, `--showcase --ticks=300 --deterministic`:

`TICKS 300 browsed=14 dead=0 died=0 habits=3524515330 staff=4,2,1,2,10,10,2,6,1,1 grass=2184.92 gardens=19 manager=Dave/0 money=954817 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10651.9 needs=408.36 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=28`

Reserve, `--reserve --stock --ticks=600 --deterministic`. Before:

`TICKS 600 reserve males=35 herds=15/606 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=2681281052 staff=0,0,0,0,0,0,0,0,0,0 grass=792.35 gardens=0 manager=/0 money=250000 day=1 buildings=13 dinos=94 fences=0 paths=0 tracks=0 trees=2669 pos=30273.3 needs=886.48 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=36`

After (and both `--preset=0` and `--preset=3`, the `presetreserve` pair):

`TICKS 600 reserve males=35 herds=15/606 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=2697582016 staff=0,0,0,0,0,0,0,0,0,0 grass=792.35 gardens=0 manager=/0 money=250000 day=1 buildings=13 dinos=94 fences=0 paths=0 tracks=0 trees=2669 pos=30133.8 needs=885.50 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=36`

Frame cost, `--reserve --cells=384 --stock --stockx=4 --speed=4 --framecost=800`, 376 dinosaurs and 144 livestock. Before: `FRAMECOST frames=800 mean=23.29 ms max=54.9 ms median=22.98 ms`, `COST animals 18.00 ms` (`animals draw 10.15`, `animals tick 7.34`, `livestock tick 0.42`, `dinosaur 0.08`). After: `FRAMECOST frames=800 mean=21.17 ms max=33.1 ms median=20.73 ms`, `COST animals 15.61 ms` (`animals draw 10.66`, `animals tick 4.41`, `livestock tick 0.44`, `dinosaur 0.08`).

Eight-day reserve runs, seeds 1-4, not 40 days. Mean kills by hunter, before then after: deinonychus 19.8 / 19.2, deinosuchus 19.8 / 21.5, allosaurus 16.8 / 20.0, quetzalcoatlus 10.2 / 7.2, tyrannosaurus 4.8 / 6.8, spinosaurus 3.8 / 2.5, triceratops 0.2 / 0. About 75 hunter kills a run before and 77 after. Day 8 means: herbivores 189 (153-224) before and 181 (160-203) after, carnivores 56 (53-59) and 54 (52-57), livestock 61 (42-80) and 66 (51-81). No species died out. The totals stay inside the old seed spread, so this is not a different game.

## Choices made

- Parks are unchanged. Every living dinosaur is due every tick. The camera is not read.
- Reserves do not read the camera. Every living dinosaur's script is due every third tick, staggered by its number. The code's `turn = tick + number` and `turn % 3` are used for every reserve animal, not only ones out of view.
- A carcass stays once a second (`turn % 15`), in a park and in a reserve.
- Every tick while the animal is busy, even in a reserve: hunting (stalk, chase, strike, or feeding on a kill when that is a hunt state), fleeing, fighting, swimming, or near the owner. Stalk and chase are both `State.HUNT` (the stalking flag tells them apart). The strike from the water is `State.AMBUSH`. Feeding on a kill is `State.EAT` with the carnivore flag, so a herbivore's meal stays on the third-tick schedule. Fleeing is `State.FLEE`. Fighting is `State.FIGHT`. Swimming is `State.SWIM` and `State.RETURN_BANK` (swimming back to shore). Near the owner means `player_on` and a flat distance to `(player_x, player_z)` of 40 m. The distances the game uses for a dinosaur noticing the owner on foot live only in GDScript (`OWNER_NOTICE` 22, `OWNER_WARY` 45, `OWNER_HUNGRY` 45), so 40 m is the stand-in.
- Busy animals get lease 1, because `stag` is left at 0 and `dinoGo` sets the lease from it. Animals on the third-tick schedule keep `stag` and lease 3, so they keep walking the current way between decisions.
- The special case for the first `VIEW_FROM` ticks is dropped inside the library. `dinosaur.gd` still passes no camera for those ticks. Zig ignores `eye`, `fwd`, `far` and `cam`, so those ticks follow the same rule.
- The new state numbers are not `DS_` constants. `Animals.check` requires every `DS_` name to exist in `scripts/entities/animals.gd`, and that file was not in this change.
- `livestock.gd` was not edited. The owner position was already `env.player_on`, `player_x` and `player_z`.
- A graphics preset must not change the simulation. Low and Ultra on a reserve printed the same `TICKS` line.
- The 8-day kill totals did not move far enough to make a different game, so the schedule was not tuned further.

## Tests

`reservetest` and `behaviortest` passed before the change (12s and 11s) and after (10s and 9s), `tools/test/run_all.sh -k 'reservetest|behaviortest' -j 2`. `godot --headless --path . --import` after the Zig edit showed no script errors. `native/build.sh` left a ReleaseFast `bin/libdinopark.linux.x86_64.so`. The `presetreserve` pair (`--fixed-fps 60`, `--preset=0` and `--preset=3`, `--reserve --stock --ticks=600 --deterministic`) printed the same `TICKS` line.

Parent, on `dev` after the feeder commit and these edits: import during the quick run, `tools/test/run_all.sh -q -j 2` 18 of 18, `behaviortest` passed. Low and Ultra printed the same reserve `TICKS` line.

## Left

The Cost bullet in `docs/concepts/reserve.md` now has the schedule. The Doc paragraph below is the text that was used.

The kill comparison is 8 days, not 40. A 40-day run was not started.

What Matt should know about behavior: in a reserve, an animal the camera can see now decides every third tick unless it is busy, and the first 30 ticks do too. Still on the third-tick schedule, on purpose: wading, catching fish (`State.FISH`), heading to the water, defending, sparring, a rampage, walking to a carcass (`State.TO_FOOD`), and waiting for a turn at a kill (`State.YIELD`). Those were not in the busy list. Their scripts still receive the time they waited, and a walker keeps the lease of 3.

`dinosaur.gd` still builds the camera arguments. The library does not use them.

## Doc paragraph

In a reserve every living dinosaur's script is due every third tick, staggered by its number (`turn = tick + number`, then `turn % 3`), and it keeps walking the current way between those decisions. The camera is not read, so where the player looks does not change the run, and neither does a graphics preset, including during the first `Dinosaur.VIEW_FROM` ticks. An animal that is busy is due every tick instead: hunting (a stalk or a chase, the strike from the water, or a carnivore feeding on a kill), fleeing, fighting, swimming (including swimming back to shore), or within 40 m of the owner on foot. Those notice distances live only in GDScript, so 40 m stands in for them. A carcass is still due once a second.
