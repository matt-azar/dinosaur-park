# Item-50 · Road width and reserve state names

Status: done

Codex@dellpc · 2026-12-15

## Done

- Claimed item-50 in `d1bc631`, `4d99070` and `3b456d5`.
- `1504528` corrected the Road card and comments. `b1ea808` updated the road and bridge bullets in the movement guide.
- `35d22a7` released the road files. `613478f` replaced the four reserve state numbers with checked names and updated the AnimalKernel version.
- Checked MapKernel 12 in `docs/native.md` and `docs/orientation.md` against `Terrain.KERNEL` and the native version. Both notes already agreed.

## Measured

The Road card and drag hint now agree on four tiles. The card fits at 932 × 1005 on Medium. Compare `~/.cache/dinopark-agents/shots/item-50/cards.png` on dellpc.

Both pairs matched byte for byte with `cmp`. Each pair below shows before then after, with the release library and `godot --headless --path . --fixed-fps 60 --` followed by the listed flags.

### showcase

`--showcase --ticks=600 --deterministic`

```text
TICKS 600 browsed=15 dead=0 died=0 habits=3037223523 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 park=1931960820 weather=2279947738 marketing=2414218042 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1854064834 litter=4177974562 pack=806550401 livestock=1375318629 animals=4059697592 advice=2510579916 money=960940 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10743.7 needs=410.23 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=27
TICKS 600 browsed=15 dead=0 died=0 habits=3037223523 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 park=1931960820 weather=2279947738 marketing=2414218042 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1854064834 litter=4177974562 pack=806550401 livestock=1375318629 animals=4059697592 advice=2510579916 money=960940 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10743.7 needs=410.23 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=27
```

### reserve

`--reserve --stock --ticks=600 --deterministic`

```text
TICKS 600 reserve males=35 herds=15/606 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=1969379153 staff=0,0,0,0,0,0,0,0,0,0 grass=1408.61 gardens=0 manager=/0 park=1442278909 weather=1000469324 marketing=2487222081 story=2274098946 security=2559760317 venues=430110985 lab=3187002484 fish=4245363506 litter=682983607 pack=806550401 livestock=3766913151 animals=2827119012 advice=809750778 money=250000 day=1 buildings=20 dinos=94 fences=0 paths=0 tracks=0 trees=4774 pos=48795.9 needs=890.66 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=36
TICKS 600 reserve males=35 herds=15/606 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=1969379153 staff=0,0,0,0,0,0,0,0,0,0 grass=1408.61 gardens=0 manager=/0 park=1442278909 weather=1000469324 marketing=2487222081 story=2274098946 security=2559760317 venues=430110985 lab=3187002484 fish=4245363506 litter=682983607 pack=806550401 livestock=3766913151 animals=2827119012 advice=809750778 money=250000 day=1 buildings=20 dinos=94 fences=0 paths=0 tracks=0 trees=4774 pos=48795.9 needs=890.66 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=36
```

## Choices made

- Kept the existing exhibit score weights and the references to older road widths in save migrations. Corrected the stale drag comment in `build_tool.gd` as well.
- The comparisons live in Zig. Added EAT, SWIM, RETURN_BANK and AMBUSH to both DS lists so `Animals.check()` verifies them against `Dinosaur.State`. Raised AnimalKernel to 14 because `names(12)` now returns four more entries. Scheduling, state values and saved data stay the same.

## Tests

- `zig fmt --check native/src/{animals,animal_kernel}.zig`, `native/build.sh` and `godot --headless --path . --import` passed.
- Captured the Road card with `--demo --tool=road --buildcard --frames=55 --screenshot=PATH` before and after.
- `tools/test/run_all.sh -j 3 -q` passed 18/18 before and after. `tools/test/run_all.sh -j 3 -k "icontest|exhibittest|movetest1|bridgetest|animaltest|presetreserve"` passed 6/6.

- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 127/127 in 9 min 26 s on the changes over `35d22a7`. After rebasing onto `7236d00` with the backing gait, `tools/setup.sh`, both checksum comparisons and `FAST=1 tools/test/run_all.sh -j 2 -k "animaltest|posetest"` passed again.

## Left

None.
