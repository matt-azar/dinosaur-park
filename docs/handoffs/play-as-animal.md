# Play as an animal (codex-28)
Status: open

## Done
- 7451a93 claimed animal control, cameras, inputs and tests. Grok Build has Dinosaur and native animal movement. Those files stay untouched.
- f2e42e1 added a controller, two tick-driven input checks, walk controls, the mission clock and the preview flags. See [Playing an animal](../concepts/game-modes.md).

- Second stage moves the preview inland, clears the snout in first person, shares the water chase with swimmers hunting the pig and tests contact with both mission targets.

## Measured
- Budget for the unplayed case is under 0.1 ms extra animal work per frame, no extra geometry or draws. One reference per player, one check per livestock tick, no additional system. Only the controlled animal reads input.
- Baseline at 7451a93 on dellpc, GTX 1660 Ti. Medium showcase with 1,000 guests and vsync off, 1,000 frames, mean 8.05 ms, median 7.24, max 22.7, animals 1.33. Logs and pictures in `~/.cache/dinopark-agents/shots/codex-28/`.
- In the fence test, pig advanced 10.89 meters, Tyrannosaurus 8.81, fence 11 meters away. The pig stayed afloat through repeated decisions. The Tyrannosaurus killed a goat with the normal bite.

- Pictures in `sheet0.jpg` (Low) and `sheet1.jpg` (Medium), combined in `compare.jpg`. Left to right, old walk view, pig first and third, Tyrannosaurus first and third. Fixed 60 Hz, frame 130 with `--stock`. Both presets show the animal clear of the tree that filled the first trial at the landing.

## Choices made
- Spawn an adult through the existing factory. Override decisions for that one Dinosaur. Leave all ordinary spawns intact. Mission control and preview input do not persist. Preview defaults to a reserve, accepts any species or livestock key and adds one animal. Flight and automatic feeding are outside the two mission controls.
- First person by default, V for third. Reuse walk movement and run toggle. Hold G for repeated bites in the forward 120 degrees, first the mission target, then livestock or a dinosaur. A pig swims at up to the owner's fast swimming speed, floating 0.4 meters deep. Goats stay on land.
- Grok Build owns mission definitions, the computer-run owner and outcomes. Assign the separate owner to `control.prey`. Keep enough livestock on the pig island for normal hunting. Below Wildlife.RESPITE (10), most hunters spare livestock unless starving.

- Preview near the initial camera target. Missions choose their own spawn. Swimmers notice the pig at the existing ambush range and pursue through water connected to their bank.

## Tests
- Baseline quick 17/17. Import clean. Direct headless `--playas=pig` and `--playas=tyrannosaurus` with `--deterministic --playastest` both passed.
- Stage one import clean. All 17 quick checks reported PASS (run.NLjiEh, parent shell stopped before summary). Release build focused runner 10/10 including both controls, key and hotkey, walk, prey, both swim prey cases, summit and stray.
- Second stage import clean. `tools/test/run_all.sh -q -j 4` passed 17/17. `FAST=1 NO_BUILD=1 tools/test/run_all.sh -j 4 -k "playastest|pigtest|keytest|preytest|swimpreyres|missiontest|straytest|walktest"` passed 10/10. Deinosuchus reached the swimming pig from eight meters. Four ticks of bite input injured the exposed owner while the camera player kept full health.

## Left
- The native stock sensor skips aging and needs on nonwalkable cells, including open water. The pig remains vulnerable and resumes normal needs ashore. Grok Build holds native/src/animals.zig. Review that early return if survival beyond one day is needed.
- Final measurements, full suite and coordinator review from the diffs.
