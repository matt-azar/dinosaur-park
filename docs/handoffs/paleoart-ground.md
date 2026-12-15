# Calmer ground detail (codex-12)
Status: done

## Done
- `5cf5259` claimed the ground work. `c65674d` added the baked Path PNG because the menu loads it directly.
- `f9187ca` paving stage. Repainted limestone, removed the extra rock sample and jointed edge, updated the guide and rebaked the glyph.
- `6506140` grass stage. Repainted three groups of blades, shortened and narrowed lawn cards and matched their root color and lighting to the lawn.

## Measured
- Budget set before editing. Zero added draws, triangles or tick work. Keep the 256 px layers, current chunk density and two cards per tuft.
- Files on dellpc in `~/.cache/dinopark-agents/shots/codex-12/`. Isolated Godot folders, GPU lock, Compatibility on Intel UHD 630. The five `tools/store/art_direction.json` views plus a wide park view, time 0.30 and 0.15, Low and Medium. See each folder's shots.json for exact cameras. Medium paving preview and `icon.png` show larger flags at street level and no dark grid across the plaza.
- Before and after, `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --framecost=1200` gave 5.94 → 5.92 ms mean, drawing 0.23 ms including clutter 0.09 ms. Both drawing figures held. Worst spike 24.3 → 22.1 ms led by guests.
- `--rendercount --preset=1 --nohud` at fixed 60, 932 × 1005. Total calls before and after in overview, exhibit, sweep, low, horizon, walk order were 180, 256, 262, 309, 222, 206. Terrain and Clutter rows matched exactly for calls and triangles. Each whole scene counted 12 more triangles, also present in the Effects delta. The counter reported drift while hiding groups in overview, exhibit and walk. Both runs logged the same resource leak at exit after writing the CSV.
- `compare-0.jpg` (Low) and `compare-1.jpg` (Medium) plus their `-gold` sheets show before on the left. Rows are street, first person, exhibit, above, overview and park. See `exhibit-detail.png` (before above) and `verge-detail.png` (before left) for Medium grass. The lawn now reads through the clumps in shade and the path network stays clear even in Low haze.

## Choices made
- Codex, 2026-12-14 local, pending Matt's review. Guest paths, main streets and plazas share one surface and can widen anywhere. Keep limestone throughout so joins stay legible and guest routes stand apart from bare exhibit earth and asphalt. Use 1 m flags in half-meter and meter courses with one-pixel seams, a small value range and no red. Packed earth remains for unpaved ground.
- Keep the number and placement of clumps so mowed and long grass still read differently. Ordinary grass cards now span 0.55–0.87 m, with height scaled from 0.32–0.63 m before mowing. Garden weeds retain their larger size. Use leaf green at the roots and transparent edges, dry tips and upward lighting on both faces. Keep cutouts, seasonal drying, sway, grazing and the existing preset distances. Low stays off. No fal spend.

## Tests
- Baseline quick tier 17/17. Godot import clean. Repeated the icon import successfully after a concurrent native rebuild briefly removed the library. Bake with `--demo --bakeicons --only=g_path`.
- Paving checked with the release library after an interrupted run. `FAST=1 NO_BUILD=1 tools/test/run_all.sh -q -j 4` passed 17/17 and `-j 4 -k 'terraintest|icontest|maptest'` passed 3/3.
- Final import clean. Grass passed the same 17 quick and 3 focused tests. The full `TICKS` line matched byte for byte with `--ticks=600` in place of `--framecost=1200` above.
- `tools/test/run_all.sh -j 4` passed 117/117 in 8 min 36 s on the default builds.

## Left
- No ground work outstanding. The render counter's existing drift and shutdown resource warning remain outside this task. Regular trees are queued as codex-13.
