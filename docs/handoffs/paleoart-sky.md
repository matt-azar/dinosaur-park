# Living Paleoart sky and light comparisons (codex-6)
Status: done

## Done
- `be6124a` claimed the sky and light comparisons.
- `b1d1ee6` Store shots can pose storm light per picture after settling. Omitting the key restores the settled cloud, storm and flash. The park stays frozen.
- `8c1eebc` Sky shader narrows the warm horizon and paints cloud crowns above violet bases by looking up the same bank twice. Overcast blocks the sun glow. The projection stays finite below the horizon.

## Measured
- Budget for the sky on every preset is zero added draws, triangles, texture reads or passes and under 0.1 ms added logic per frame. The camera tool runs only with `--shots`.
- Headless `--fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --framecost=1500` on dellpc. COST world 0.22 to 0.23 ms, main 0.05 both, drawing 0.23 both, mean frame 6.04 to 6.02 ms. The shader still reads the noise texture twice. No additional pass.
- Xvfb `--rendercount --rcquick --preset=1 --nohud`, same resolution and fixed rate as the pictures. Draws and thousands of triangles before and after matched for overview 243/1217, exhibit 345/2299, low 378/1752, horizon 303/1121 and walk 281/1468. Sweep went from 371/1798 to 370/1797 with one fewer visible object, consistent with scene variation. Shadow counts identical.

## Choices made
- Codex, 2026-12-14. Compare the five art-direction cameras at 10:48, 08:24, 19:36 and 10:48 with storm strength 0.75. Test the lighting alone without lightning, rain particles or a change to the simulation.
- Medium, 960×540, Xvfb and llvmpipe, 15 fixed frames per second, 0.3 s settling and four frames per camera for repeatable software captures. The shot list is `~/.cache/dinopark-agents/shots/codex-6/sky.json`. Keep the standard store cameras and their defaults intact.
- Contact sheets beside the shot list. `history-before.jpg` compares the old world at `2c44396` (archived assets and scripts, current compatible native binary and shot driver) with the current palette, buildings and light before tuning. `before-after.jpg` isolates the sky adjustment. Each pair also has `morning_`, `evening_` and `storm_` versions. Left is earlier. To repeat, use isolated XDG folders and Xvfb with `godot --path . --display-driver x11 --rendering-driver opengl3 --resolution 960x540 --fixed-fps 15 -- --mute --nohud --showcase --shots=PATH/sky.json`.
- The old sky had clear blue overhead. The palette pass left the street sky almost cream and the storm ceiling flat. The revised sky restores blue between broad cream clouds, keeps warm light low and breaks up overcast. Strategy shots already have enough distance haze to separate tree rows. Leave fog and grade alone here.
- No fal calls. Total stays $19.30.

## Tests
- Baseline and camera change each passed `tools/test/run_all.sh -q -j 4` (17/17). Clean `godot --headless --path . --import`.
- Sky change passed the quick tier again (17/17), all 20 captures per build completed, and `--showcase --ticks=600` printed byte-identical TICKS lines before and after tuning.
- Full suite `tools/test/run_all.sh -j 4` passed 117/117 in 8 min 30 s.

## Left
- Both render counts still reported the three leaked ObjectDB instances and one resource in use at exit seen by codex-5.
- GPU frame rates need Matt's permission for benchmarks.
