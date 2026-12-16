# pool-7 · Movement duplicates
Status: done

Codex@mjapc · 2026-12-16 UTC

## Done

- `0fec08ec` claimed pool-7.
- `1f64f4d5` shared the fence-only reach test for strikes from water and the flank limit for vehicles, dinosaurs and the vehicle probe.
- `6688f1fe` recorded the first checks and released the vehicle probe.
- `45fa5332` seeded the swimming and ambush test scenarios independently of the demo day.
- `80525b0d` restricted viewtest to its tower and dome. A guest shopping afterward had added an unfinished third excitement reading.
- `cc7c60e9` fixed a script error in medtest. Dave now skips weak-score advice if the current scores are all perfect while the smoothed mark catches up.
- `db597ac1` seeded the shift test for a spontaneous outing alongside the scripted food stop.
- `07d34067` recorded the baseline fixes.
- `9c178381` moved the shared half-meter search to MapKernel 15. Drive still tests garage berths, trees, ground and closed gates.
- `67593108` exported Animals.bodyOf through AnimalKernel 16, removed the handwritten rectangles and tested placement, growth and bends in containtest.

## Measured

`tickrates` runs the demo at speed 4 for 4,000 ticks at 30 and 144 fps. Both rates agreed in each run. Before (9a6d9225), then after the line walk and flank limit changes, with no simulation difference expected.

```
TICKS 4000 browsed=0 dead=0 died=0 habits=2199483826 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=1360829624 animals=1499286172 advice=163384231 money=254042 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1466.7 needs=15.22 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 4000 browsed=0 dead=0 died=0 habits=2199483826 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=1360829624 animals=1499286172 advice=163384231 money=254042 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1466.7 needs=15.22 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
```

Item-40 changed dinosaur navigation while the first tests ran. The next pairs use a fresh baseline at 6688f1fe, after navigation landed. Each pair shows before and after the native merge, demo then stocked reserve (1,500 ticks unlocked, speed 4). Both rates matched for each. The tour-track update at eac0a68f gave the same baseline again. I also compared 07d34067 with the final native changes in the checked build. All four TICKS lines matched the pairs below.

```
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=1034373748 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=1034373748 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 1500 reserve males=35 herds=16/612 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=1981922340 staff=0,0,0,0,0,0,0,0,0,0 grass=1682.50 gardens=0 manager=/0 park=3897766048 weather=1826301293 marketing=2487222081 story=2274098946 security=2559760317 venues=430110985 lab=3187002484 fish=811482532 litter=682983607 pack=806550401 livestock=1409237854 animals=4138338566 advice=809750778 money=250000 day=1 buildings=20 dinos=94 fences=0 paths=0 tracks=0 trees=4774 pos=49147.7 needs=923.02 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=36
TICKS 1500 reserve males=35 herds=16/612 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=1981922340 staff=0,0,0,0,0,0,0,0,0,0 grass=1682.50 gardens=0 manager=/0 park=3897766048 weather=1826301293 marketing=2487222081 story=2274098946 security=2559760317 venues=430110985 lab=3187002484 fish=811482532 litter=682983607 pack=806550401 livestock=1409237854 animals=4138338566 advice=809750778 money=250000 day=1 buildings=20 dinos=94 fences=0 paths=0 tracks=0 trees=4774 pos=49147.7 needs=923.02 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=36
```

The first focused 9,000-tick showcase vehicle run found zero stuck vehicles and seven squeezes (cap 18). After the other changes on dev, the checked runs on 07d34067 and with the native merge both recorded zero stuck vehicles and 14 squeezes. Every VBODY line matched, including the per-kind totals. The probe separately reports full-width and pedestrian overlaps. Those remain outside its pass criteria.

## Choices made

- Reused the existing reach argument on `Dinosaur.clear_ground_to`. The bank region check remains in the ambush code.
- Kept the probe's independent rectangle measurement, including its original bumper treatment.
- The first full run passed 124/128. I reproduced all four failures on eac0a68f without the native merge and fixed them separately under rule 4. The scenarios keep their assertions and deadlines. Seeds 5001, 5002 and 5003 cover fishing, ambush and shifts respectively. The shift test saw three spontaneous outings.
- Kept the vehicle samples in Godot so their positions retain Vector3 precision. Blocked points retain their slots. Each of the 96 points gets one ground and at most one line check after an overlap. Map checks only headings better than the best already found on that ring. The walker checks up to 16 positions per ring and accepts the first one with a clear heading.
- Used the exact current dimensions from Dinosaur.body since a young animal grows between calls to _resize. The export uses a temporary row and leaves the simulated row alone. Cached rectangles depend on size and both bends.

## Tests

- Before changes, `tools/setup.sh` and `tools/test/run_all.sh -q -j 3` passed (18/18).
- First stage import passed with Godot 4.7. With `FAST=1 NO_BUILD=1` on the unchanged library, `tools/test/run_all.sh -q -j 3` passed (18/18) and `-k 'swimprey|busfencetest|containtest'` passed (4/4).
- After integrating item-23 and the four fixes, setup and import passed, then the quick tier (18/18) and `FAST=1 NO_BUILD=1 tools/test/run_all.sh -j 3 -k 'dinotest|medtest|shifttest|viewtest|managertest|sighttest|containtest|tickreserve'` (8/8).
- Native changes passed `native/build.sh`, `godot --headless --path . --import`, `zig fmt --check` on the four Zig files and the quick tier (18/18). With `FAST=1 NO_BUILD=1`, `tools/test/run_all.sh -j 3 -k 'containtest|fencestucktest|tickreserve|busfencetest|swimprey|dinotest|vehiclebody'` passed (8/8).
- Final `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 3` passed 128/128 in 16 min 51 s with `NO_BUILD=1` after rebuilding the release library and importing. The runner built ReleaseSafe for the checked tests. An isolated copy of 07d34067 passed `-k 'vehiclebody|tickrates|tickreserve'` (3/3) for the comparison above.

## Left

- Coordinator review from the diffs. No remaining pool-7 implementation work.
