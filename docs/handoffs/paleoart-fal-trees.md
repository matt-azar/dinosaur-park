# Ordinary trees from fal (codex-15)
Status: open

## Done

- `d87ab6c` claimed the tree pipeline, six trees, forest atlases and notes.
- Added six species briefs for Nano Banana 2 and sent the reviewed references to Hunyuan 3D 3.1 Pro. Replaced the procedural spray generator with the giants’ depth layers. The shared bake samples each GLB at 1.68 million surface points. The ordinary trees use 160 px tiles and drop the horizontal slice through the base to avoid a stretched trunk. Both levels use the same vertices.

## Measured

- Budget before baking is unchanged draw calls, at most 5 ms for Low near trees, the existing 512 px merged layers, no new shader samples or simulation work.
- Pictures and reports on dellpc go in `~/.cache/dinopark-agents/shots/codex-15/`. See `refs.jpg` for the six references.
- Estimated fal spend is $3.19 for seven references ($0.08 each) and seven meshes (using the previous $0.375 rate), including one replacement. The mesh estimator could not quote the endpoint. Estimated total $22.49 of $50.
- The fitted full meshes use 380, 464, 444, 342, 616 and 538 triangles in conifer, cycad, broadleaf order, A then B. The simpler meshes use 70, 88, 72, 70, 88 and 88. Total full triangle area before alpha testing rose from 431 to 1,009 square meters for one of each. Compare actual GPU times below.

## Choices made

- Codex, 2026-12-14 local, pending Matt's review. Square references give the ordinary crowns room. Pair a stone pine with a Norfolk Island pine, a Japanese sago with a forked Eastern Cape giant cycad, and an Indian laurel fig with a southern magnolia.
- The shell lacked FAL_KEY. The first model.py reference request returned HTTP 401. Used Matt's connected fal account to submit generate.py's same prompts, settings and endpoints. Kept the references, dense GLBs, job IDs and URLs in `~/.cache/dinopark/fal-stage/codex-15/` for reuse.
- The first fig GLB lost all its leaves. Kept it under `rejected/` and used a new reference with a continuous canopy. Warmed the green samples toward moss because the first bake was much bluer than the giants. Fit the crown about the median stem position at the bottom 4% of each GLB so the planting point stays fixed.

## Tests

- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.

- Verified finite vertices, unit normals, UV and index bounds and nonzero triangle areas at both levels. Bounds match the installed meshes within 0.001 mm. Repeating the fit through model.py gave identical JSON and PNG files. The exported giants and both decoded giant atlas rows matched exactly.
- `godot --headless --path . --import` passed. The checked quick run ended with SIGTERM during its native build. On the rebuilt release library, `FAST=1 NO_BUILD=1 tools/test/run_all.sh -q -j 4` passed 17/17 and the same command with `-k treetest` in place of `-q` passed 1/1.

## Left

- Check the fitted trees in the park, compare costs, run the full checked suite.
