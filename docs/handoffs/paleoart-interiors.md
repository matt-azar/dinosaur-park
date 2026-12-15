# Walk-in interiors (codex-16)
Status: open

## Done

- 929311f claimed the rooms and staff.
- Room shell stage adds a local key light, molding, ceiling fixtures, carpet borders and one soft contact mesh per room.

## Measured

- Budget chosen by Codex before the furniture pass: zero tick cost, at most 0.5 ms added to mean indoor frame time, under 40 draws and 120k triangles from the entrance, including the resort dining room. Check the separate cost of building rooms on entry.
- On dellpc, GTX 1660 Ti, 932 × 1005, isolated XDG folders, GPU lock. Cache at `~/.cache/dinopark-agents/shots/codex-16/`. The local capture scene `rooms.tscn` uses Main with `--buildings --nohud --preset=N`, hides the welcome panel, enters each layout and food theme in first person and records 45 frames after 14 to settle. These short views measure drawing in a paused park. The welcome panel covered the initial `before*` pictures, so use `baseline0` and `baseline1`.
- Baseline outdoor `./play --rendercount --nohud --rcquick --rcshot=walk --preset=N` gave 111 draws / 587k triangles Low and 207 / 1345k Medium.

## Choices made

- Keep the same art on Low and Medium. Use one shadowless light per wing over the existing ambient fill. Use the existing fal office collection. No new spend.

## Tests

- Baseline quick tier 17/17. Baseline `--demo --ticks=600` matched the same run with `--interior=resort,first`.
- Room shell import clean, quick tier 17/17 including interiortest.

## Left

- Furniture, fittings, staff, final pictures, measurements and full suite.
