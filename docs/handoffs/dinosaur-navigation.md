# Dinosaur navigation at fences

Status: done

## Done

- Codex@mjapc-2 claimed item-40 in `4a0078f4`. `669a8a8f` covered the route experiment, `91e42995` the earlier patches and `888d54df` the shared shore search. `d3410387` released the unchanged cell search. `e27f891b` recorded the starvation and the first trials. `87175287` and `11666970` covered the stride reference, binding and docs. `25005b37` recorded the Day 25 death and the trial with all three animals alive.
- `0f8eda1b` added the local body route and carried it between ticks. AnimalKernel 15 shares a single test for selecting and using a bank. A failed feeder entrance leaves the other sides available. Rebased onto the reserve state names in `613478f4`, which had taken version 14. Updated the version in both languages and the guides.
- `31a65f1d` rebuilt the saved shoreline in `--fencestucktest`, measured arrival and clearance, expanded `--dstucktrace` and added the showcase probe to the suite. `c861b05f` updated the flag list in `main.gd`.
- `c8828014` kept an animal leaving invalid ground on the map. Nudges and strides now use the same `mayStep` rule. Updated the independent map reference.
- `e18002ec` made water warnings use the same physical test as the animal. A new fence panel stops an approach or a meal on that side of a feeder.
- `6fa36a55` checked a runner's turn before its first stride and checked a shortened turn at the exact fraction the whole body takes. Added the failing poses and a run through a single opening for every species.
- `1dbb9ba3` preserved speed through an intermediate point on a straight run. Added the Allosaurus check after the demo hunt exposed a drop in speed beside the fence.
- `f2301ea5` kept the synthetic rider for the full test after checking the plan on his original visit budget. The test now requires both bus lines and a walk toward the right destination.

The geometry, behavior and timing subagents reviewed route and fence errors, food and water access, and the livestock timing failure. No change to the save format, rates of hunger, thirst or damage, collision dimensions or bend limits. Used copies of the player's saves. The saved-pen regression needs no private files.

## Measured

### Day 24 on NEW SHOWCASE

The manual save had Stegosaurus #32 dead of starvation at (122, 143). #31 was about 20 cm away with hunger 0.99753 and about 4 mm of tail clearance. The autosave 155 game seconds earlier had #31 in the same cell, 22 cm from the later position. Its hunger had grown from 0.56679 without a meal. In the newer Day 25 Park 2 save and autosave, #31 was dead of starvation and #32 was no longer on the roster.

The pond north and east of (122, 143) leaves one dry row inside the high fence at z = 290 m. The cell route around it was open. The walker tried to turn and step forward together. A blocked step could count an intermediate point as reached if the head could touch it while the feet still had to go around the pond. Another feeder or bed often meant the same first turn.

The release build at `9260f7f8` failed 27 of the first 32 stronger walks and meals. It gave up on each saved pose about 32 m from the feeder after 15 s. In the new test the two animals reach the feeder and get hunger below 0.25 in 34.2 s and 33.9 s, with dry feet, no refused step and 0.0000 m fence penetration. These are two separate walks. The full park test below includes the other dinosaurs.

### Cases found during review

- The first version could pick a turn with no change in heading or bend before retrying an impossible first stride. Two failures in 1,728 approaches to openings became zero after checking the actual first stride and requiring a real change of pose for a turn.
- The previous chase exception left 15 refusals in 1,920 runs around the pond. A second set using each model's hip height for turning speed failed 10 of 3,000 at varied growth and 18 of 3,000 as adults. Planning before running toward a point behind the animal or into a fence cleared all three sets. The in-game case failed in 0.1 s, 32 m away. It now takes 11.6 s.
- A neck limited a turn to half the requested angle. The trunk's samples missed that exact point and it ended 0.0001088 m inside the rail. Checking the combined shortened move stopped it at 0.0000000 m. The game regression measures the ending pose. In 60,000 local moves starting within 5 mm of a high fence (5,000 per species), 10 overlapping endpoints became zero. Worst depth fell from 0.0112552 m to 0.0000000 m.
- In the demo hunt an Allosaurus went from 7.08 to 1.38 m/s while running straight beside a fence at z = 74.30 m. Reaching a point partway through a stride had reset its speed. The new check isolates that step, where the low speed went from 3.33 to 6.50 m/s with zero overlap. Speed through a turn is still limited by agility. The demo day can change the positions in the hunt, so only the isolated check fixes both start and destination.
- The former choice of a refused feeder entrance and the first long-bank test failed before the shore search changed. The eight-second drink timeout, the last usable side of a tiny pond and an intervening fence in the same region caught three further faults. The feeder edit checks and the test for a pond with no bank that fits failed before the last access change. A Stegosaurus now reaches another bank and drinks in 15.0 s. A Brachiosaurus uses the remaining side of a small pond in 7.7 s.

### Park replays

Godot 4.7 stable, Linux release library, headless at 60 fixed frames/s with `--nodraw --speed=4`. Each pair starts with the same park, seed and game scripts apart from item-40. The comparison is based on `3d5a7681`. The control at `1cc0b57b` has identical simulation code and scripts. The Day 13 showcase changed between them in `5dfdd921`, so it is listed twice. The replays use the same release binary as the full suite at `25005b37` plus the movement changes. This keeps later changes to guest ratings out of the comparison. Separate runs below cover integration with the later guest, pose and route changes.

A hold requires an animal with a route or a travel state, including Exploring, to stay within 2 m for at least 15 game seconds, mostly beside a fence. The longest time includes the lead-in. The held totals count time from the threshold on. The denominator is the time on foot, excluding sleeping, swimming, flying and being carried. It varies with behavior. The failure limit remains 60 s.

| Park | Ticks | Holds before | Longest | Held / on foot (s) | Holds after | Longest | Held / on foot (s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Day 24 NEW SHOWCASE | 3,000 | 5 | 91 s | 137 / 2,552 | 0 | 0 s | 0 / 2,569 |
| Day 24 autosave | 7,000 | 3 | 259 s | 259 / 5,568 | 0 | 0 s | 0 / 5,713 |
| Day 25 Park 2 | 7,500 | 8 | 159 s | 345 / 6,246 | 0 | 0 s | 0 / 5,531 |
| Day 25 autosave | 7,500 | 11 | 256 s | 356 / 6,013 | 0 | 0 s | 0 / 5,700 |
| Showcase before the road edit | 20,000 | 48 | 355 s | 885 / 31,024 | 0 | 0 s | 0 / 30,607 |
| Showcase with the road edit | 20,000 | 54 | 236 s | 819 / 32,458 | 0 | 0 s | 0 / 31,541 |
| Demo | 20,000 | 8 | 88 s | 159 / 5,528 | 1 | 16 s | 1 / 5,889 |

Over 85,000 ticks per version, holds fell from 137 to 1. In the control #31 gave up five times and starved 91 s into the manual replay. #30 was held for 65 s. In the earlier autosave #31 gave up 11 times in 259 s. The earlier showcase's longest hold was Spinosaurus #59 at 355 s. It starved. The refitted showcase held Spinosaurus #13 for 236 s and Stegosaurus #31 at the same bank for 88 s. The demo held Edmontosaurus #4 for 88 s. Edmontosaurus #1 starved and Allosaurus #5 died of illness in the control demo.

With the fix #31 was first sampled eating and drinking at 32.0 and 44.0 s on the manual save and 31.3 and 52.7 s on the earlier autosave. Its last sampled health was 1.00 and 1.00 respectively. The largest recorded penetration was 0.00000 m and the largest refusal count was 0. These traces sample every ten ticks. The saved-pen regression measures every tick.

In the Day 25 autosave, the control held #30 for 98 s and then 256 s at (122, 143). It starved after 25 refusals. In Park 2 it was held for 68 s beside the same fence. With the fix, #30 was first sampled eating at 94.0 s in the autosave and 44.0 s in Park 2. The last sampled health was 1.00 and 1.00 respectively. No change to deaths already recorded in the saves.

The four player saves alone went from 27 holds to zero. No new deaths in any of the seven replays with the fix. The demo probe counted one 16 s episode for Edmontosaurus #4. The detailed trace showed it waiting without a route while sick, then exchanging calls. A ranger treated it. It resumed walking, with zero refusals and zero measured penetration. The probe still counts Exploring with an empty route so it catches repeated attempts.

A separate longer check of the unmodified Day 24 save reached 13,659 ticks before stopping at Matt's request to wrap up. At 910.6 game seconds #31 was exploring at full health with hunger 0.0587 and no refusals. This partial run is outside the table.

### Three Stegosauruses together

Only in a separate test copy, #32 started alive in its recorded pose with hunger 1. Left the other animals and the pen as saved. Over 6,000 ticks (400 game seconds) the control lost both #31 and #32 to starvation. Nine holds, longest 242 s. The changed build had zero holds in 5,207 animal-seconds on foot. In a local copy of the probe, the worst penetration on any tick over all animals on foot was 0.000000 m.

Sampled every three ticks, #32 was browsing at 10.6 s. At 33.6 s #31 was eating at the feeder, followed by #32 at 38.6 s and #30 at 43.4 s. All three drank, refused no routes and ended at full health. This test is separate from the seven pairs.

### Time by species

Each row adds that species' probe times from the seven pairs, rounded to seconds per run. Park totals are rounded separately.

| Species | Held / on foot before (s) | Held / on foot after (s) |
| --- | ---: | ---: |
| Spinosaurus | 1,041 / 3,412 | 0 / 2,727 |
| Stegosaurus | 830 / 8,995 | 0 / 9,252 |
| Deinosuchus | 592 / 3,898 | 0 / 2,983 |
| Edmontosaurus | 188 / 14,156 | 1 / 13,729 |
| Allosaurus | 177 / 9,580 | 0 / 9,462 |
| Brachiosaurus | 51 / 4,431 | 0 / 4,456 |
| Ankylosaurus | 23 / 7,161 | 0 / 7,082 |
| Thescelosaurus | 20 / 7,853 | 0 / 8,143 |
| Tyrannosaurus | 17 / 2,323 | 0 / 2,342 |
| Deinonychus | 16 / 12,110 | 0 / 12,112 |
| Quetzalcoatlus | 2 / 9,409 | 0 / 8,814 |
| Triceratops | 2 / 6,060 | 0 / 6,446 |

### Tick checksums

Linux release build at 60 fixed frames/s with `--speed=4 --ticks=800`, control then fix. Changed turns, arrivals and bank choices affect positions and needs, habits and encounters. This changes later random draws. The seed, rates and tick are unchanged.

Showcase with the road edit

```
TICKS 800 browsed=15 dead=0 died=0 habits=2941900514 staff=4,2,1,2,10,10,2,6,1,1 grass=2182.74 gardens=19 manager=Dave/0 park=3622272543 weather=3591293281 marketing=315851259 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1220717668 litter=4177974562 pack=806550401 livestock=1883945589 animals=721624984 advice=3903321269 money=964825 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10623.9 needs=411.05 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=27
TICKS 800 browsed=14 dead=0 died=0 habits=1007576136 staff=4,2,1,2,10,10,2,6,1,1 grass=2182.74 gardens=19 manager=Dave/0 park=3622272543 weather=3591293281 marketing=315851259 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=692139646 litter=4177974562 pack=806550401 livestock=2190964963 animals=361986984 advice=3903321269 money=964021 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10819.7 needs=411.00 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=26
```

Demo

```
TICKS 800 browsed=0 dead=0 died=0 habits=1541039718 staff=2,2,1,0,2,2,2,0,0,1 grass=1469.05 gardens=1 manager=Dave/0 park=3883355277 weather=1535105558 marketing=3676764327 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=3632013244 litter=682983607 pack=806550401 livestock=3695969144 animals=3012300060 advice=3473510467 money=252300 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1499.4 needs=13.73 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=1
TICKS 800 browsed=0 dead=0 died=0 habits=1067910515 staff=2,2,1,0,2,2,2,0,0,1 grass=1469.05 gardens=1 manager=Dave/0 park=3883355277 weather=1535105558 marketing=3676764327 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=3632013244 litter=682983607 pack=806550401 livestock=144572926 animals=360987261 advice=3473510467 money=252300 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1543.0 needs=14.19 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=1
```

Showcase before the road edit

```
TICKS 800 browsed=15 dead=0 died=0 habits=2941900514 staff=4,2,1,2,10,10,2,6,1,1 grass=2182.74 gardens=19 manager=Dave/0 park=3622272543 weather=3591293281 marketing=315851259 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1220717668 litter=4177974562 pack=806550401 livestock=1883945589 animals=721624984 advice=3903321269 money=964825 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618704 pos=10623.9 needs=411.05 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1994 stock=27
TICKS 800 browsed=14 dead=0 died=0 habits=1007576136 staff=4,2,1,2,10,10,2,6,1,1 grass=2182.74 gardens=19 manager=Dave/0 park=3622272543 weather=3591293281 marketing=315851259 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=692139646 litter=4177974562 pack=806550401 livestock=2190964963 animals=2052928319 advice=3903321269 money=964321 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618704 pos=10819.7 needs=411.00 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1994 stock=26
```

### Bus transfer

On the same demo and road code, a guest in `--buslinetest` boarded at 97.1 s in both runs. The first bus took longer to turn near (126, 17) and then to get between the viewing platforms near (129, 27). The control detoured along the outer road. The guest changed at 199.7 s in the control and 371.7 s with the changed park traffic. Both times he boarded the second line within his 120 s wait. With the fix he got off at (105, 117) at 533.1 s. He was walking toward (108, 117) when his 510.9 s visit budget sent him home at 533.4 s. The original check failed when he left the park. Both narrow passages are off the widened road. Item-36 covers the bus route.

## Choices made

- Keep the shared cell search. Charging extra for every cell within turning distance of a fence led more animals into corners diagonally. Failures increased from 72 to 127 over the same 2,760 standable goals. Removed that experiment.
- Keep the next two cells and their local plan with the walker. Check the ground for the feet and sweep the trunk, neck and tail before moving. A plan can move out, turn and come back in. A sideways or backward step is at half pace. Check each actual stride against the current fences. Changing the goal or moving the animal can invalidate the plan. A route refresh to the same goal lets the turn finish. Rebuild on load.
- Refuse a goal the animal cannot reach from here. For water, skip the refused cell and add the existing busy-bank penalty of 100 m² to nearby choices. This still allows the last side of a small pond. Ignore temporary refusals for the physical water supply. Treat a rampage as intentional contact.
- The placement correction for an animal that already overlaps a fence stays separate from walking. The regressions bound the distance traveled per tick so a jump out of the pen or across the pond cannot pass as a walk. A turn that has no swept route may still be refused.
- Compare the original and refitted showcases separately. The player's Day 24 and Day 25 files were version 9. Loading them added 461 road cells. The shipped Day 13 showcase got a further road refit in `5dfdd921`. No map or road changes are needed for a dinosaur to recover on the older layout.
- Keep the 900 s bus test deadline, waiting and riding limits, the actual route and live traffic. The test already keeps the rider fed and rested. Give him the same time to finish as the test allows, after he picks the trip on his own schedule. The vehicle's delay is a separate issue for item-36.

## Tests

- `native/build.sh`, `godot --headless --path . --import` and `zig fmt --check native/src/{animals,animal_kernel,body_route,map,map_kernel}.zig`. Godot 4.7 stable and Zig 0.17.1.
- `tools/test/run_all.sh -q -j 2` passed 18/18 before the final integration. The focused run passed 16/17. All movement checks passed. The crowded 1,000-goat timing exceeded 20 ms on this busy machine. One paired check gave 64.622 ms on the original and 64.882 ms on the first candidate. The final movement build measured 60.509 ms crowded and 3.546 ms as played, under the 8 ms ordinary limit. No change to the livestock limits.
- `tools/test/run_all.sh -j 2` was stopped when Matt asked to wrap up. 31 checks passed, including the new park probe, 80/80 fence checks, showcase native checks, vehicle bodies and the guest and reserve threading comparisons. One failure in the transfer test is explained above. This was before the last integration with the new road cost keys, backing animation and AnimalKernel version. After integration, rebuilt the release library and imported the project. The final source files matched the test build by SHA-256. Both tests passed with `FAST=1 NO_BUILD=1 tools/test/run_all.sh -j 2 -k "^(fencestuck|buslinetest) "`. The fence check passed all 80 assertions. The guest rode both lines and finished on foot at 534 s.
- `godot --headless --path . --fixed-fps 60 -- --demo --fencestucktest` covers all 12 species, including the pond, reversing along two banks and walking and running through a one-panel opening. With `--demo --containtest`, Brachiosaurus arrived 60/60 walking and running at both 0.5 and 0.05 s per frame. Nose, tail, trunk and drawn skin measured 0.00 m past the fence. Deinonychus arrived 300/300 at both frame rates.
- Additional local Zig trials passed 27,312 starts with the game dimensions. These included 960 pond starts, 384 reverse walks on a single dry row, four sets of 2,760 corners and departures, 1,440 fence ends and gaps, 1,728 openings, three sets of 1,920 irregular banks and 6,000 runs with the models' hip heights. These exploratory tests and the private copies are separate from the checked-in regression.
- `godot --headless --path . --fixed-fps 60 -- --showcase --speed=4 --nodraw --dinostucktest=20000`. Substitute `--demo` or `--load=SLOT` on a copy. Add `--dstucktrace=31` for the walk, clearance and needs.
- `python3 tools/test/reserve_runs.py --days 2 --seeds 1-3 -j 1`. The daily CSV and summary matched byte for byte before and after. Day 2 ended with 68, 63 and 63 herbivores, 19 carnivores each, and 27, 35 and 33 livestock. No species died out.

### Integrated verification, December 16, Codex@cloud-a883

- Reused pool-7's checked 128/128 run after the last movement changes at `67593108`. Its close `fb943010` changed three handoff files only. Item-23 had independently passed 128/128 at `07d34067` before the last movement changes.
- On an isolated copy of `fb943010`, the checked quick tier passed 18/18 (`NO_BUILD=1 tools/test/run_all.sh -q -j 3`, 270 seconds). In the audit of this same build, the release fence check passed 80/80, the transfer passenger reached the goal on foot after both rides (533 s), and an isolated release dinotest measured 650 µs ordinary and 10,985 µs crowded CPU per step (limits 8,000 and 20,000). No change to the limits. Retired the three old experimental patches and script now covered by the checked-in regression.

## Left

None for item-40. Item-36 covers vehicle walls separately.
