# pool-7 · Movement duplicates
Status: open

Codex@mjapc · 2026-12-16 UTC

## Done

- `0fec08ec` claimed pool-7.
- `1f64f4d5` shared the fence-only reach test for strikes from water and the flank limit for vehicles, dinosaurs and the vehicle probe.
- `6688f1fe` recorded the first checks and released the vehicle probe.
- `45fa5332` seeded the swimming and ambush test scenarios independently of the demo day.
- `80525b0d` restricted viewtest to its tower and dome. A guest shopping afterward had added an unfinished third excitement reading.
- `cc7c60e9` fixed a script error in medtest. Dave now skips weak-score advice if the current scores are all perfect while the smoothed mark catches up.
- `db597ac1` seeded the shift test for a spontaneous outing alongside the scripted food stop.

## Measured

`tickrates` runs the demo at speed 4 for 4,000 ticks at 30 and 144 fps. Both rates agreed in each run. Before (9a6d9225), then after the line walk and flank limit changes, with no simulation difference expected.

```
TICKS 4000 browsed=0 dead=0 died=0 habits=2199483826 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=1360829624 animals=1499286172 advice=163384231 money=254042 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1466.7 needs=15.22 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 4000 browsed=0 dead=0 died=0 habits=2199483826 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=1360829624 animals=1499286172 advice=163384231 money=254042 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1466.7 needs=15.22 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
```

## Choices made

- Reused the existing reach argument on `Dinosaur.clear_ground_to`. The bank region check remains in the ambush code.
- Kept the probe's independent rectangle measurement, including its original bumper treatment.
- The first full run passed 124/128. I reproduced all four failures on eac0a68f without the native merge and fixed them separately under rule 4. The scenarios keep their assertions and deadlines. Seeds 5001, 5002 and 5003 cover fishing, ambush and shifts respectively. The shift test saw three spontaneous outings.

## Tests

- Before changes, `tools/setup.sh` and `tools/test/run_all.sh -q -j 3` passed (18/18).
- First stage import passed with Godot 4.7. With `FAST=1 NO_BUILD=1` on the unchanged library, `tools/test/run_all.sh -q -j 3` passed (18/18) and `-k 'swimprey|busfencetest|containtest'` passed (4/4).
- After integrating item-23 and the four fixes, setup and import passed, then the quick tier (18/18) and `FAST=1 NO_BUILD=1 tools/test/run_all.sh -j 3 -k 'dinotest|medtest|shifttest|viewtest|managertest|sighttest|containtest|tickreserve'` (8/8).

## Left

- Share the clear-pose search and export the native body rectangles. Check the result with the full suite.
