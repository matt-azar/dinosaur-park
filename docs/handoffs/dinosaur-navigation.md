# Dinosaur navigation at fences

Status: open

## Done

- Codex@mjapc-2 claimed item-40 in `4a0078f4`, extended the claim for the route experiment in `669a8a8f`, for the superseded handoff attachments in `91e42995` and for the shared shore search in `888d54df`.
- `d3410387` released the unchanged cell search for pool-8.
- Reproduced both reported poses on a copy of the shoreline and reproduced the remaining live animal's death on copies of the manual save and autosave. The original saves and `assets/parks` were untouched.
- `e27f891b` recorded the first park replays. `87175287` and `11666970` added the stride reference, binding and water and food docs to the claim.
- Reproduced a third starvation on the newer autosave. The shared walker, shore search and regressions are in the agent clone for the full suite after the AnimalKernel change. No edits to the player's files.

## Measured

The Day 24 manual save of NEW SHOWCASE already held #32 dead of starvation at (122, 143). Stegosaurus #31 was about 20 cm away with hunger 0.99753 and about 4 mm of tail clearance. The autosave 155 game seconds earlier had #31 in the same cell, 22 cm from the later position. Its hunger grew from 0.56679 without a meal. The log records #31 starving after the manual save was loaded.

Water north and east of that cell leaves a single dry row inside the high fence at z = 290 m. The animal could turn along the fence and step down onto the bank. Steering tried to walk forward as it turned. A blocked step could then retire an intermediate point within head reach while the feet still had to go around the pond. A new feeder or bed often gave it the same first turn.

The original release build at `9260f7f8` failed 27 of the first 32 stronger walking and feeding cases. It gave up on each of the saved Stegosaurus poses about 32 m from the feeder after 15 s. A separate test for a passed-over feeder entrance and another for a long unsuitable bank also failed before the goal search changed.

### Day 25 and the current build

Park 2 and the newer autosave already recorded #31 dead of starvation. #32 was off the roster. On a copy of the newer autosave, the unmodified walker held Stegosaurus #30 for 98 s and then 256 s at the very same cell (122, 143). It starved after 25 refusals. On the new walker #30 was drinking at 2 s, eating at 94 s and at full health at 500 s. No holds in 7,500 ticks, no refused routes for #30 and no fence overlap in its trace. On the Day 24 manual save, #31 ate at 32 s and drank at 44 s. It was at full health at 200 s with no refusals. These are samples every ten ticks.

The new control set uses the same game scripts from `1cc0b57b` and `3d5a7681`. The only park difference between these revisions is the road change to the showcase in `5dfdd921`. The two Day 24 saves, two Day 25 saves, both versions of the showcase and the demo had 137 holds in 85,000 ticks, affecting all 12 species. On the refitted showcase Spinosaurus #13 was held for 236 s, and #31 for 88 s at (122, 143).

In a test copy alone we restored #32 to life with its recorded hunger of 1 at (122, 143). On the control both #31 and #32 starved. On the current build #32 browsed at 10.6 s and ate at the feeder by 38.6 s. #31 was eating at 33.6 s and #30 at 43.4 s. All three drank. In 400 game seconds there were no holds, and maximum measured fence penetration for all animals on foot was 0.000000 m. All three Stegosauruses ended at full health.

### First park replays

These numbers and checksums are for the first working build on `8413b53a`, before the road changes in `f97ac542` and the additional opening and bank tests. The unmodified build at `9260f7f8` supplied the control. Repeating both controls on `8413b53a` gave identical `TICKS` lines. The source changes are still under test in the agent clone.

Linux release library, headless at 60 fixed frames/s and speed 4. The probe follows each animal on foot with an errand. A hold starts after 15 game seconds within 2 m of the same spot, mostly near a fence. The longest time includes the lead-in. The held totals count only the time from the threshold on. Sleeping, swimming, flying and being carried are excluded. The denominator changes with behavior.

| Park | Ticks | Holds before | Longest | Held / active seconds | Holds after | Longest | Held / active seconds |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Day 24 manual | 3,000 | 5 | 91 s | 137 / 2,559 | 0 | 0 s | 0 / 2,602 |
| Earlier autosave | 7,000 | 7 | 258 s | 453 / 5,833 | 0 | 0 s | 0 / 5,814 |
| Showcase | 20,000 | 45 | 200 s | 432 / 32,554 | 0 | 0 s | 0 / 31,649 |
| Demo | 20,000 | 9 | 88 s | 155 / 5,805 | 0 | 0 s | 0 / 5,547 |

Before, #31 gave up five times and starved 91 s into the manual replay. #30 was held 65 s. On the autosave #31 was held 245 s and Allosaurus #22 for 258 s. The showcase's longest hold was Deinosuchus #65 and the demo's was Edmontosaurus #4.

With that build the first sampled meal and drink for #31 were at 32.0 and 44.0 s in the manual replay and 31.3 and 52.7 s in the autosave. Neither trace showed a refused route or a positive fence depth. Its last sampled health was 1.00 and 1.00 respectively. These observations are every ten ticks. The regression measures every tick.

In a separate test copy, #32 started alive in its recorded position with its saved hunger of 1. Both #31 and #32 starved within 91 s in the control. In the test build, #32 browsed at 10.8 s and reached the feeder by 39.2 s, #31 was eating at 33.4 s and #30 followed. All three drank. No hold over 400 game seconds.

### Tick checksums

Headless at 60 fixed frames/s with `--speed=4 --ticks=800`, before then after for each park. Different turns, arrivals and water choices change positions, needs, habits, livestock encounters and the subsequent random draws. In the showcase this includes browsing, fishing and money. No save format, hunger rate, tick or random seed change.

`--showcase`

```
TICKS 800 browsed=15 dead=0 died=0 habits=2941900514 staff=4,2,1,2,10,10,2,6,1,1 grass=2182.74 gardens=19 manager=Dave/0 park=3622272543 weather=3591293281 marketing=315851259 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1220717668 litter=4177974562 pack=806550401 livestock=1883945589 animals=721624984 advice=3903321269 money=964825 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10623.9 needs=411.05 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=27
TICKS 800 browsed=14 dead=0 died=0 habits=1390032508 staff=4,2,1,2,10,10,2,6,1,1 grass=2182.74 gardens=19 manager=Dave/0 park=3622272543 weather=3591293281 marketing=315851259 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=73469851 litter=4177974562 pack=806550401 livestock=1266127468 animals=2307076762 advice=3903321269 money=964387 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10713.7 needs=410.18 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=27
```

`--demo`

```
TICKS 800 browsed=0 dead=0 died=0 habits=1541039718 staff=2,2,1,0,2,2,2,0,0,1 grass=1469.05 gardens=1 manager=Dave/0 park=3883355277 weather=1535105558 marketing=3676764327 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=3632013244 litter=682983607 pack=806550401 livestock=3695969144 animals=3012300060 advice=3473510467 money=252300 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1499.4 needs=13.73 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=1
TICKS 800 browsed=0 dead=0 died=0 habits=2275150712 staff=2,2,1,0,2,2,2,0,0,1 grass=1469.05 gardens=1 manager=Dave/0 park=3883355277 weather=1535105558 marketing=3676764327 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=3632013244 litter=682983607 pack=806550401 livestock=144572926 animals=3900932026 advice=3473510467 money=252300 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1521.4 needs=14.19 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=1
```

## Choices made

- Keep the shared cell search. In a separate experiment, charging extra for every cell within turning distance of a fence led more animals into corners diagonally and increased failures from 72 to 127 on the same 2,760 standable corner goals. Dropped that change.
- Plan a short sequence of poses per animal in Zig, outside the saved rows. Check the full sweeps and the actual first stride before committing, then check each stride again. A route may reverse or move sideways while the body stays aligned with a fence. The existing joint limits, collision shapes, water rules, reserves' movement schedule and health rules still apply.
- The first build checked additional banks in the script. The current version folds the body check and route refusals into the shared native shore search so herd spacing still applies. A failed feeder entrance leaves the other sides of the feeder available.
- The saved-shore test rebuilds the water cells in an isolated pen and starts both animals alive for the test. It can be run on another machine without the private save. The original #32 remains dead in the save.

## Tests

- The current release build passed 80 checks in `--fencestucktest` and all 18 quick tests. The probe on the refitted showcase in the focused suite had zero holds in 7,500 ticks (11,820 animal-seconds on foot).
- Reviewing the shortened turns found 10 overlapping endpoints in 60,000 moves very close to a fence. Checking all parts together at the actual fraction taken reduced that to zero. An additional 27,312 cases of varied growth, angle, footing, bends and paths passed in local Zig checks.
- The chase trial caught an artificial loss of speed at intermediate points. A straight run along a rail now carries 6.50 m/s through a point where it fell to 3.33 m/s. The demo hunter again catches the goat and eats 39 kg. The focused run passed 16 of 17 tests. Its only failure was the crowded livestock timing, 60.51 ms for a 20 ms limit with other suites running. Run it alone against the control.

### First version

- The first build passed the quick tier (18/18) and 20/21 selected tests with `tools/test/run_all.sh -j 2`. All movement and behavior checks passed. The 1,000-animal crowded livestock timing in `dinotest` exceeded its 20 ms limit. Under shared load the control also failed (64.62 ms against 64.88 ms). Recheck alone. The three two-day reserve runs had byte-identical `summary.md` and `days.csv` before and after.
- In `--containtest` the Brachiosaurus arrived 60 times in 60 runs both walking and running at each of 0.5 s and 0.05 s. Nose, tail, trunk and drawn skin measured 0.00 m past the fence. The Deinonychus arrived 300 times in 300 runs at each step size.
- The stronger saved-pen check took 34.3 s for #31 and 34.2 s for #32 to get hunger below 0.25. Neither refused a route, stepped into the pond or crossed a rail. A Stegosaurus passed the unusable bank, reached another and drank in 15.1 s.
- Additional local Zig checks with species dimensions from the game varied size, starting angles and neck and tail bends. All 960 clear starts at the pond and 384 reverse walks along a single dry row passed. A second seed at 30 steps/s passed 210 pond starts per species. For each of 2,760 corner positions admitting a standing pose, also checked approaching diagonally, facing away, starting at the goal and walking out, and taking steps of 0.5 s. These are exploratory runs outside the repo. The portable game test above is the regression.

- Build with `native/build.sh` and `godot --headless --path . --import`. Check `zig fmt --check native/src/{animals,body_route,map}.zig`.
- `godot --headless --path . --fixed-fps 60 -- --demo --fencestucktest`. Also run `--demo --containtest` for slow and fast frames and the drawn Brachiosaurus skin.
- For the park probe, run `godot --headless --path . --fixed-fps 60 -- --showcase --speed=4 --dinostucktest=20000`. Substitute `--demo` or `--load=SLOT` on a copy. Add `--dstucktrace=31` to see the walk and needs.
- Compare `python3 tools/test/reserve_runs.py --days 2 --seeds 1-3 -j 1` before and after. Use a separate output directory for each.

## Left

1. Finish the full suite, check livestock costs alone and record the remaining paired park and reserve results for the current build.
2. Retire the three experimental attachments named on the board and release the claim with the final handoff.
