# Last Patrol · item-32
Status: done

Codex@dellpc · 2026-12-15

## Done

- `af920d6` claimed item-32.
- `9250c92` Last Patrol now has all six carnivore species. The menu counts the configured herd and the opening brief counts live animals, including custom placements. The mission sets the owner's existing spare count on entry and restart. Shore species get first pick of the banks. The test follows live marks and counts through a nest hatching and a win.

## Measured

The old mission had seven animals and 15 rounds. The new one has 12 and 60. With `--mission=cull --missiontest` and `--rng=12345`, `17` and `73`, the starting herd took 42, 55 and 40 rounds, leaving 18, 5 and 20. Each run counted a Quetzalcoatlus that hatched before the next mission tick and withheld victory until it died.

`godot --headless --path . --fixed-fps 60 -- --mission=cull --ticks=150` before and after, in order. The island change affects trees and the additional animals and new placement change herd, position and needs checksums.

```
TICKS 150 reserve males=3 herds=5/24 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=222977957 staff=0,0,0,0,0,0,0,0,0,0 grass=318.39 gardens=0 manager=/0 park=3165760475 weather=2023441913 marketing=2487222081 story=2274098946 security=2559760317 venues=4100093049 lab=3187002484 fish=3836888431 litter=2089807711 pack=806550401 livestock=2699604951 animals=3506076877 advice=809750778 money=250000 day=1 buildings=0 dinos=7 fences=0 paths=0 tracks=0 trees=985 pos=1646.7 needs=58.97 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=0
TICKS 150 reserve males=6 herds=9/62 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=3796528794 staff=0,0,0,0,0,0,0,0,0,0 grass=318.39 gardens=0 manager=/0 park=3165760475 weather=2023441913 marketing=2487222081 story=2274098946 security=2559760317 venues=4100093049 lab=3187002484 fish=3836888431 litter=2089807711 pack=806550401 livestock=2699604951 animals=566559561 advice=809750778 money=250000 day=1 buildings=0 dinos=12 fences=0 paths=0 tracks=0 trees=1183 pos=2981.9 needs=108.70 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=0
```

## Choices made

- Use seed 8 for fresh water on the starting land. Seed 24 lacked it. Keep the original seven and add two Deinosuchus, one Spinosaurus and two Quetzalcoatlus. Use the species' existing shore preference so the flyer also starts where it can fish.
- Give the player 55 spare rounds beside the five loaded. The 45-round trial ran dry. The larger supply leaves room for misses without changing other missions or the reserve.
- The mission bot has no Last Patrol route. The seeded test holds animals still, moves both Deinosuchus into adjacent water, and uses the kit's steady test input from walkable ground, including against resting flyers. It advances the kit through reloads. These are controlled checks of the budget and target visibility, not timed playthroughs.

## Tests

- Baseline quick tier passed 18/18. Godot headless import and three seeded mission tests passed.
- After the change, `tools/test/run_all.sh -q -j 3` passed 18/18 and `tools/test/run_all.sh -j 3 -k 'mission|straytest'` passed 5/5.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 127/127 in 9 min 22 s at `9250c92`.
- Checked the opening brief on the GTX 1660 Ti with `./play --mission=cull --frames=80 --screenshot=PATH`. The brief and clock both showed 12 and the kit showed 5 / 55.

## Left

None.
