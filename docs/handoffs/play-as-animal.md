# Play as an animal (codex-28)
Status: open

## Done
- 7451a93 claimed animal control, cameras, inputs and tests. Grok Build has Dinosaur and native animal movement. Those files stay untouched.
- First stage adds a controller, two tick-driven input checks, walk controls, the mission clock and the preview flags. See [Playing an animal](../concepts/game-modes.md).

## Measured
- Budget for the unplayed case is under 0.1 ms extra animal work per frame, no extra geometry or draws. One reference per player, one check per livestock tick, no additional system. Only the controlled animal reads input.
- Baseline at 7451a93 on dellpc, GTX 1660 Ti. Medium showcase with 1,000 guests and vsync off, 1,000 frames, mean 8.05 ms, median 7.24, max 22.7, animals 1.33. Logs and pictures in `~/.cache/dinopark-agents/shots/codex-28/`.
- In the fence test, pig advanced 10.89 meters, Tyrannosaurus 8.81, fence 11 meters away. The pig stayed afloat through repeated decisions. The Tyrannosaurus killed a goat with the normal bite.

## Choices made
- Spawn an adult through the existing factory. Override decisions for that one Dinosaur. Leave all ordinary spawns intact. Mission control and preview input do not persist. Preview defaults to a reserve, accepts any species or livestock key and adds one animal. Flight and automatic feeding are outside the two mission controls.
- First person by default, V for third. Reuse walk movement and run toggle. Hold G for repeated bites in the forward 120 degrees, first the mission target, then livestock or a dinosaur. A pig swims at up to the owner's fast swimming speed, floating 0.4 meters deep. Goats stay on land.
- Grok Build owns mission definitions, the computer-run owner and outcomes. Assign the separate owner to `control.prey`. Keep enough livestock on the pig island for normal hunting. Below Wildlife.RESPITE (10), most hunters spare livestock unless starving.

## Tests
- Baseline quick 17/17. Import clean. Direct headless `--playas=pig` and `--playas=tyrannosaurus` with `--deterministic --playastest` both passed.
- Stage one import clean. All 17 quick checks reported PASS (run.NLjiEh, parent shell stopped before summary). Release build focused runner 10/10 including both controls, key and hotkey, walk, prey, both swim prey cases, summit and stray.

## Left
- First pictures found the reserve landing inside a tree. Check a clear start, both views, both presets.
- Make sure a swimming pig is still hunted. The library skips livestock needs in nonwalkable water.
- Final measurements, full suite and coordinator review from the diffs.
