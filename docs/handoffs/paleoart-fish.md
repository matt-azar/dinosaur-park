# Quality audit and fish (codex-14)
Status: open

## Done

- `e0018c8` claimed the audit and fish drawing.
- `0547df2` ranked the gaps in “Where the look stands” in `docs/art-direction.md`.

## Measured

- Codex on dellpc, 2026-12-14 local. Sheets and logs under `~/.cache/dinopark-agents/shots/codex-14/`. NVIDIA GTX 1660 Ti with the GPU lock and isolated XDG folders. The audit uses the game’s shared meshes with a separate viewport, the room builders with indoor lighting, and live park views. All 56 building keys plus four theme alternatives, all 24 room entries (21 distinct layouts) plus four alternatives and the owner’s office, all 12 species, both livestock, flight models, 16 people types and owner. For vehicles use the assembled views where supplied. The component images omit runtime additions. The UI sample predates any concurrent pane changes.
- Budget before editing was one fish draw, no new materials, texture reads, frame loops or tick work, at most 200 triangles per fish (120,000 at the cap). Baseline 16 triangles with 48 unindexed vertices, 98 fish at the demo pond.

## Choices made

- Grades and order are Codex’s. Used the installed models and game lighting. No fal spend. For matched leap views the local scene fixes shader time and stages a single instance by the bank in the demo flylook pond. Natural and pond views use the full school. No changes to game assets for capture.

## Tests

- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Captured Low and Medium counters, frame costs, ticks, showcase views and fish.

## Left

- Build and check the fish, repeat measurements and tests. Leave rooms and the rest of the ranking for later assignments.
