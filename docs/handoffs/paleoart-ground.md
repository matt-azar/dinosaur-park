# Calmer ground detail (codex-12)
Status: open

## Done
- `5cf5259` claimed the ground work. `c65674d` added the baked Path PNG because the menu loads it directly.
- Paving stage. Repainted limestone, removed the extra rock sample and jointed edge, updated the guide and rebaked the glyph.

## Measured
- Budget set before editing. Zero added draws, triangles or tick work. Keep the 256 px layers, current chunk density and two cards per tuft.
- Files on dellpc in `~/.cache/dinopark-agents/shots/codex-12/`. Isolated Godot folders, GPU lock, Compatibility on Intel UHD 630. The five `tools/store/art_direction.json` views plus a wide park view, time 0.30 and 0.15, Low and Medium. See each folder's shots.json for exact cameras. Medium paving preview and `icon.png` show larger flags at street level and no dark grid across the plaza.
- Baseline `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --framecost=1200` gave 5.94 ms mean, drawing 0.23 ms including clutter 0.09 ms. Worst spike 24.3 ms led by guests.

## Choices made
- Codex, 2026-12-14 local, pending Matt's review. Guest paths, main streets and plazas share one surface and can widen anywhere. Keep limestone throughout so joins stay legible and guest routes stand apart from bare exhibit earth and asphalt. Use 1 m flags in half-meter and meter courses with one-pixel seams, a small value range and no red. Packed earth remains for unpaved ground.
- No fal spend.

## Tests
- Baseline quick tier 17/17. Godot import clean. Repeated the icon import successfully after a concurrent native rebuild briefly removed the library. Bake with `--demo --bakeicons --only=g_path`.

- Paving checked with the release library after an interrupted run. `FAST=1 NO_BUILD=1 tools/test/run_all.sh -q -j 4` passed 17/17 and `-j 4 -k 'terraintest|icontest|maptest'` passed 3/3.

## Left
- Grass, final camera comparisons, counts, checksums and full suite.
