# Item-49 · One way to make an animal sick
Status: done

Codex@dellpc · 2026-12-15

## Done

- 0021f74 claimed item-49.
- a18a676 consolidated the illness guard, state change and notices in `Events.start_illness`, removed `Dinosaur.make_sick` and updated the park notes.
- 0dcb5ba recorded the focused checks and released the implementation files.

## Measured

With `godot --headless --path . --fixed-fps 60 -- --demo --sick --speed=4 --ticks=4000`, the same Edmontosaurus fell sick and received treatment. The checksums matched as expected for a refactor.

Before
```
TICKS 4000 browsed=0 dead=0 died=0 habits=3034516660 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=2712953362 animals=1003295913 advice=3979529584 money=253606 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1543.5 needs=14.57 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
```

After
```
TICKS 4000 browsed=0 dead=0 died=0 habits=3034516660 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=2712953362 animals=1003295913 advice=3979529584 money=253606 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1543.5 needs=14.57 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
```

## Choices made

All callers already used `Events.start_illness`. Kept the filter before the random roll so dead and sick animals consume no random draws. Left direct test fixture setup alone.

## Tests

- `godot --headless --path . --import` passed.
- `tools/test/run_all.sh -q -j 3` passed 18/18 before and after.
- `tools/test/run_all.sh -j 3 -k 'managertest|busfencetest|garagetest|jobtest|stafftest|animaltest'` passed 6/6. No staff and no gate both triggered warnings. A reachable illness stayed quiet and a ranger took the job after eight frames. Treatment followed 54 game seconds after a gate opened the route.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 127/127 in 9 min 27 s after rebasing onto 7adc747.

## Left

None.
