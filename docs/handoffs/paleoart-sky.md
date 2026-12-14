# Living Paleoart sky and light comparisons (codex-6)
Status: open

## Done
- `be6124a` claimed the sky and light comparisons.
- Store shots can pose storm light per picture after settling. Omitting the key restores the settled cloud, storm and flash. The park stays frozen.

## Measured
- Budget for the sky on every preset is zero added draws, triangles, texture reads or passes and under 0.1 ms added logic per frame. The camera tool runs only with `--shots`.

## Choices made
- Codex, 2026-12-14. Compare the five art-direction cameras at 10:48, 08:24, 19:36 and 10:48 with storm strength 0.75. Test the lighting alone without lightning, rain particles or a change to the simulation.
- Medium, 960×540, Xvfb and llvmpipe, 15 fixed frames per second, 0.3 s settling and four frames per camera for repeatable software captures. The shot list is `~/.cache/dinopark-agents/shots/codex-6/sky.json`. Keep the standard store cameras and their defaults intact.
- No fal calls. Total stays $19.30.

## Tests
- Baseline and camera change each passed `tools/test/run_all.sh -q -j 4` (17/17). Clean `godot --headless --path . --import`.

## Left
- Compare the sky, tune it, measure, check the pictures and run the full suite.
- GPU frame rates need Matt's permission for benchmarks.
