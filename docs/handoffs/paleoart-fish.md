# Quality audit and fish (codex-14)
Status: done

## Done

- `e0018c8` claimed the audit and fish drawing.
- `4fbf85c` ranked the gaps in “Where the look stands” in `docs/art-direction.md`.
- `fd245cd` recorded coverage and budget. `64b239e` corrected the audit hash after rebase.
- `fd5b49f` replaced the two cones and detached triangle with six body sections, a forked tail, paired and median fins, mouth, gill covers and eyes. Only mesh construction changed in `scripts/fishery.gd`. No shader, instance, clock, catch, save or behavior changes.
- `0d4b97a` recorded the hardware checks and test results.

## Measured

- Codex on dellpc, 2026-12-14 local. Sheets and logs under `~/.cache/dinopark-agents/shots/codex-14/`. NVIDIA GTX 1660 Ti with the GPU lock and isolated XDG folders. The audit uses the game’s shared meshes with a separate viewport, the room builders with indoor lighting, and live park views. All 56 building keys plus four theme alternatives, all 24 room entries (21 distinct layouts) plus four alternatives and the owner’s office, all 12 species, both livestock, flight models, 16 people types and owner. For vehicles use the assembled views where supplied. The component images omit runtime additions. The UI sample predates any concurrent pane changes.
- Budget before editing was one fish draw, no new materials, texture reads, frame loops or tick work, at most 200 triangles per fish (120,000 at the cap). Baseline 16 triangles with 48 unindexed vertices, 98 fish at the demo pond.

- Final mesh has 300 indexed vertices and 184 triangles, up to 110,400 triangles. In a separate 932 × 1005 viewport test on dellpc, one call for 600 instances of either mesh. Median GPU time 0.058 → 0.120 ms (`cap.log`, seven alternating pairs, each 15 warm frames then median of 75, whole viewport with only fish and one sun). This isolates the upper instance count. It is not a park frame rate.
- Low and Medium at 932 × 1005, `--demo --speed=0 --nohud --flylook` with local capture scene. Before left, after right in `fish0.jpg` (Low), `fish1.jpg` (Medium) and the two `detail` sheets. First-person eye height 1.67 m over the bank, 50 degree field of view. Nine matched views per preset with identical calls, including bank 20/103 and jump 58/144 (Low/Medium). The detail profile crops the ends, the jump fits the whole fish. The `views` and `gold` sheets compare the five showcase cameras at 0.30 and 0.15. The capture JSON is beside each set.
- `--rendercount --preset=N --nohud --rcout=...` with fixed 60 on the same card. Total calls unchanged in overview, exhibit, sweep, low, horizon, walk order. Low 136, 118, 117, 162, 115, 108. Medium 181, 257, 262, 309, 222, 207. Walk triangles Low 578,409 → 631,665 and Medium 1,351,490 → 1,406,294. Low reported one Fishery draw in all six. Both runs drifted during group hiding, particularly Medium (even a negative Fishery count on overview). Use the isolated draw check above. Both reported three leaked objects and one resource at exit after writing the CSV.
- Headless fixed 60, `--showcase --preset=N --crowd=1000 --framecost=1200`. Mean and drawing in ms were Low 6.19 → 5.55 and 0.07 → 0.06, Medium 6.65 → 6.41 and 0.25 → 0.25. Largest COST spikes were led by guests, Low 21.1 → 20.5 and Medium 24.3 → 27.8. Low after overlapped the isolated GPU check, so repeated it after the UI rebase with no other local runs (5.58 mean, 0.06 drawing). Headless skips the mesh. Treat differences as variation.

## Choices made

- Grades and order are Codex’s. Used the installed models and game lighting. No fal spend. For matched leap views the local scene fixes shader time and stages a single instance by the bank in the demo flylook pond. Natural and pond views use the full school. No changes to game assets for capture.
- The outline matters underwater. Above the surface the gold eye, gill seam and broken jade bars need to show against the sky and shoreline. The first pass (`first-pass.jpg`) lost the mouth on one side and blended away the stripe. Reversed the lip winding and separated the silver edge from the ochre stripe. Kept the same hand-painted vertex colors on every preset.

## Tests

- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Captured Low and Medium counters, frame costs, ticks, showcase views and fish.
- Both presets matched the full `TICKS` line before and after (`godot --headless --path . --fixed-fps 60 -- --demo --preset=N --flylook --ticks=600`). A local mesh check verified one surface, finite positions, normalized normals, swatch ranges, nonzero areas and face orientation. Import `godot --headless --path . --import` clean, including after the UI rebase. `godot --headless --path . --fixed-fps 60 -- --demo --fishtest` passed including flight and stray checks. The patch dropped from 1.00 to 0.04 and recovered to 0.25 in six days.
- Final `tools/test/run_all.sh -q -j 4` produced 17 PASS lines and no failures in `run.ZyCfKc/results`. The wrapping shell exited on TERM. The worker group continued to completion. Stopped a redundant retry during build.
- Full `tools/test/run_all.sh -j 4` passed 117/117 in 8 min 39 s (`run.gSY3X7`), including dinotest. Started before the new suite lock instruction arrived. The subsequent pull brought in the separate dock update.

## Left

- Matt moved the fal trees ahead of rooms during this run. For the later interiors assignment, check all themes. Use the actual 21 layouts and 24 room entries in `Interior.ROOMS` in place of the earlier estimate of 17.
- No run on mjapc. The render counter drift and exit leaks predate this mesh. Deep shade still suppresses color underwater by design.
