# Play as an animal (codex-28)
Status: done

## Done
- 7451a93 claimed animal control, cameras, inputs and tests. Grok Build has Dinosaur and native animal movement. Those files stay untouched.
- f2e42e1 added a controller, two tick-driven input checks, walk controls, the mission clock and the preview flags. See [Playing an animal](../concepts/game-modes.md).
- bd5d8c6 moved the preview inland, cleared the snout in first person, shared the water chase with swimmers hunting the pig and tested contact with both mission targets.

## Measured
- Budget for the unplayed case is under 0.1 ms extra animal work per frame, no extra geometry or draws. One reference per player, one check per livestock tick, no additional system. Only the controlled animal reads input.
- Baseline at 7451a93 on dellpc, GTX 1660 Ti. Medium showcase with 1,000 guests and vsync off, 1,000 frames, mean 8.05 ms, median 7.24, max 22.7, animals 1.33. Logs and pictures in `~/.cache/dinopark-agents/shots/codex-28/`.
- In the fence test, pig advanced 10.89 meters, Tyrannosaurus 8.81, fence 11 meters away. The pig stayed afloat through repeated decisions. The Tyrannosaurus killed a goat with the normal bite.
- Pictures in `sheet0.jpg` (Low) and `sheet1.jpg` (Medium), combined in `compare.jpg`. Left to right, old walk view, pig first and third, Tyrannosaurus first and third. Fixed 60 Hz, frame 130 with `--stock`. Both presets show the animal clear of the tree that filled the first trial at the landing.

- At bd5d8c6, same `--showcase --crowd=1000 --preset=1 --framecost=1000`, mean 8.29 ms, median 7.56, max 24.7, animals 1.33, livestock tick 0.02 from 0.01. One pass per build under the suite and GPU locks with pick_gpu and isolated XDG folders.
- Fixed 60 Hz `--rendercount --rcquick --preset=1`, no controlled animal. Draws unchanged at 292/366/370/416/327/285 for overview, exhibit, sweep, low, horizon and walk. Whole-scene triangles in thousands went from 964/1899/1778/1564/879/1326 to 964/1899/1778/1561/877/1325. No geometry added.
- `--reserve --stock --walk=first` at frame 130, before and after PNGs byte-identical at each preset. See `no-animal.jpg`, Low above Medium. Low 205 draws and 433k triangles, Medium 279 and 870k.
- `--demo --ticks=600` matched byte for byte before and after.

```
TICKS 600 browsed=0 dead=0 died=0 habits=2449229189 staff=2,2,1,0,2,2,2,0,0,1 grass=1408.61 gardens=1 manager=Dave/0 money=252300 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1477.8 needs=13.19 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=1
```

## Choices made
- Spawn an adult through the existing factory. Override decisions for that one Dinosaur. Leave all ordinary spawns intact. Mission control and preview input do not persist. Preview defaults to a reserve, accepts any species or livestock key and adds one animal. Flight and automatic feeding are outside the two mission controls.
- First person by default, V for third. Reuse walk movement and run toggle. Hold G for repeated bites in the forward 120 degrees, first the mission target, then livestock or a dinosaur. A pig swims at up to the owner's fast swimming speed, floating 0.4 meters deep. Goats stay on land.
- Grok Build owns mission definitions, the computer-run owner and outcomes. Assign the separate owner to `control.prey`. Keep enough livestock on the pig island for normal hunting. Below Wildlife.RESPITE (10), most hunters spare livestock unless starving.
- Preview near the initial camera target. Missions choose their own spawn. Swimmers notice the pig at the existing ambush range and pursue through water connected to their bank.

## Tests
- Baseline quick 17/17. Import clean. Direct headless `--playas=pig` and `--playas=tyrannosaurus` with `--deterministic --playastest` both passed.
- Stage one import clean. All 17 quick checks reported PASS (run.NLjiEh, parent shell stopped before summary). Release build focused runner 10/10 including both controls, key and hotkey, walk, prey, both swim prey cases, summit and stray.
- Second stage import clean. `tools/test/run_all.sh -q -j 4` passed 17/17. `FAST=1 NO_BUILD=1 tools/test/run_all.sh -j 4 -k "playastest|pigtest|keytest|preytest|swimpreyres|missiontest|straytest|walktest"` passed 10/10. Deinosuchus reached the swimming pig from eight meters. Four ticks of bite input injured the exposed owner while the camera player kept full health.
- At bd5d8c6, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 119/119 in 9 min 14 s (run.y8ZOaO).

## Left
- The native stock sensor skips aging and needs on nonwalkable cells, including open water. The pig remains vulnerable and resumes normal needs ashore. Grok Build holds native/src/animals.zig. Review that early return if survival beyond one day is needed.
- Both rendercount logs report three leaked objects and one resource still in use at exit.
- Coordinator review from the diffs, especially the Dinosaur subclass and shared water chase. Mission integration is in grok-18 and grok-19.
