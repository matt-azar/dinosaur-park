# Walk-in interiors (codex-16)
Status: done

## Done

- 929311f claimed the rooms and staff.
- 6376443 adds a local key light, molding, ceiling fixtures, carpet borders and one soft contact mesh per room.
- 9f764a7 fits the existing fal pieces, batches four or more of a kind, panels the counters and renews the furnishings and displays. Added trade colors, working poses and attention to the player for indoor staff.
- 1648e6f records the matched captures, frame costs and full suite.

## Measured

- Budget chosen by Codex before the furniture pass: zero tick cost, at most 0.5 ms added to mean indoor frame time, under 40 draws and 120k triangles from the entrance, including the resort dining room. Check the separate cost of building rooms on entry.
- On dellpc, GTX 1660 Ti, 932 × 1005, isolated XDG folders, GPU lock. Cache at `~/.cache/dinopark-agents/shots/codex-16/`. The local capture scene `rooms.tscn` uses Main with `--buildings --nohud --preset=N`, hides the welcome panel, enters each layout and food theme in first person and records 45 frames after 14 to settle. These short views measure drawing in a paused park. The welcome panel covered the initial `before*` pictures, so use `baseline0` and `baseline1`.
- Matched before and after sheets are `comparison-0.jpg`, `comparison-1.jpg`, `comparison-staff-0.jpg` and `comparison-staff-1.jpg` (Low 0, Medium 1). Each pair reads left to right. The 25 views per preset cover all 21 layouts plus the other four food themes, with 23 staff views. The first Medium after run (`after1`) opened at 932 × 492, so use `repeat1` for Medium and `after0` for Low. Run `python3 stats.py baseline0 after0 baseline1 repeat1` in the cache to read the logs.
- Across those 25 views, mean frame time went from 1.85 to 1.84 ms Low and 1.90 to 2.07 ms Medium. Median calls went from 5 to 7 on both. The final maximum was 16 calls at HQ and 106,673 triangles in the resort (11 calls, up from 25,337 triangles and 7 calls). In the wider Medium view the resort used 17 calls and 119,335 triangles.
- Live test after the change, with the HUD and `--disable-vsync -- --showcase --crowd=1000 --preset=N --interior=resort,first --framecost=1000` on NVIDIA. At 1,002 guests Low averaged 7.44 ms (median 6.56, max 21.2), Medium 7.76 ms (median 6.98, max 41.1). The largest Medium COST spike was led by 22.5 ms in the manager tick. This flag omits the window dimensions, so these are separate playability checks.
- Entering the rooms in this order, median time in Player.enter went from 4.1 to 15.3 ms Low and 3.1 to 13.9 ms Medium. On Medium HQ fell from 263 to 81 ms as other rooms now load those meshes first, but the hall rose from 6 to 54 ms, clinic 2 to 75 ms and lobby 30 to 93 ms. These include first loads and room construction. They exclude the first render. See Left.
- Headless `--fixed-fps 60 -- --demo --interior=resort,first --framecost=900` gave 1.78 to 1.38 ms, staff 0.05 to 0.04, player 0.07 to 0.05, drawing 0.17 to 0.03. The baseline overlapped the initial quick tier and this command did not pin a preset. No speedup inferred.
- Before and after, outdoor `./play --rendercount --nohud --rcquick --rcshot=walk --preset=N` gave 111 draws / 587k triangles Low and 207 / 1345k Medium. Both Low readings drifted to 110 / 585k during counting. Both builds reported one resource still in use at rendercount exit.

## Choices made

- Keep the same art on Low and Medium. Use one shadowless light per wing over the existing ambient fill. Use the existing fal office collection. No new spend.
- The first review showed a stretched storage chest in place of a tall locker, repeated maps on the drawing office wall, a second pot showing through the seedlings and spiked fingers in a folded-arm pose. Kept upright lockers with louvers and label holders, drew three spans for the drafting room, used the palm’s own pot and kept guards’ hands behind their backs.
- The numerical cutoff keeps small groups independently culled in the two HQ rooms and preserves the individual models the office check counts. Larger groups include dining chairs, the lobby palms and the seedlings. Fitting changes only the drawing. All furniture footprints, interactions, staff positions and guest seating points stay as before.
- Retain the employee meshes and faces for the existing cast. The room selects clothing on a local copy. Staff turn as before, with the head leading through the crowd shader. Hands and faces are still at crowd mesh detail.

## Tests

- Baseline quick tier 17/17. Baseline `--demo --ticks=600` matched the same run with `--interior=resort,first`.
- Room shell import clean, quick tier 17/17 including interiortest.
- Furniture and staff import clean, quick tier 17/17. `FAST=1 tools/test/run_all.sh -j 4 -k "officetest|venuetest|storytest|interiortest"` passed 4/4 including all room entries.
- After the change both 600-tick lines matched their baselines byte for byte (habits 2449229189, grass 1408.61, money 252300, pos 1477.8). Full lines in `before-headless` and `after-headless`.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` at 9f764a7 passed 116/117 in 13 min 3 s (`full.log`). Only dinotest failed, at 23,747 us for all animals every frame against 20,000 us. As played it measured 1,151 us against 8,000 us. Its isolated rerun under the lock with `FAST=1 tools/test/run_all.sh -j 1 -k dinotest` passed (`dino-rerun`). Both use the shipped library for that test. No change to the test or simulation.
- Rebased over Grok Build’s seat and indoor dwell changes. Repeated the import and the four focused tests at 1648e6f, clean and 4/4.

## Left

1. Reduce first-entry hitches. Check the cost of meshing versus loading the textures and meshes. The staged resource loader is outside this assignment. Avoid preloading in the title screen or adding work per building outdoors.
2. Close up, the staff still have the shared low-detail fingers and facial features. Low retains the fittings, light and contact shadows but its procedural floors and walls have less texture with Surface detail off.
3. The Low target on mjapc stays with Matt.
