# Walk-in interiors (codex-16)
Status: open

## Done

- 929311f claimed the rooms and staff.
- 6376443 adds a local key light, molding, ceiling fixtures, carpet borders and one soft contact mesh per room.

- Furniture stage fits the existing fal pieces, batches four or more of a kind, panels the counters and renews the furnishings and displays. Added trade colors, working poses and attention to the player for indoor staff.

## Measured

- Budget chosen by Codex before the furniture pass: zero tick cost, at most 0.5 ms added to mean indoor frame time, under 40 draws and 120k triangles from the entrance, including the resort dining room. Check the separate cost of building rooms on entry.
- On dellpc, GTX 1660 Ti, 932 × 1005, isolated XDG folders, GPU lock. Cache at `~/.cache/dinopark-agents/shots/codex-16/`. The local capture scene `rooms.tscn` uses Main with `--buildings --nohud --preset=N`, hides the welcome panel, enters each layout and food theme in first person and records 45 frames after 14 to settle. These short views measure drawing in a paused park. The welcome panel covered the initial `before*` pictures, so use `baseline0` and `baseline1`.
- Baseline outdoor `./play --rendercount --nohud --rcquick --rcshot=walk --preset=N` gave 111 draws / 587k triangles Low and 207 / 1345k Medium.

## Choices made

- Keep the same art on Low and Medium. Use one shadowless light per wing over the existing ambient fill. Use the existing fal office collection. No new spend.

- The first review showed a stretched storage chest in place of a tall locker, repeated maps on the drawing office wall, a second pot showing through the seedlings and spiked fingers in a folded-arm pose. Kept upright lockers with louvers and label holders, drew three spans for the drafting room, used the palm’s own pot and kept guards’ hands behind their backs.
- The numerical cutoff keeps small groups independently culled in the two HQ rooms and preserves the individual models the office check counts. Larger groups include dining chairs, the lobby palms and the seedlings. Fitting changes only the drawing. All furniture footprints, interactions, staff positions and guest seating points stay as before.
- Retain the employee meshes and faces for the existing cast. The room selects clothing on a local copy. Staff turn as before, with the head leading through the crowd shader. Hands and faces are still at crowd mesh detail.

## Tests

- Baseline quick tier 17/17. Baseline `--demo --ticks=600` matched the same run with `--interior=resort,first`.
- Room shell import clean, quick tier 17/17 including interiortest.
- Furniture and staff import clean, quick tier 17/17. `FAST=1 tools/test/run_all.sh -j 4 -k "officetest|venuetest|storytest|interiortest"` passed 4/4 including all room entries.

## Left

- Final pictures, measurements and full suite.
