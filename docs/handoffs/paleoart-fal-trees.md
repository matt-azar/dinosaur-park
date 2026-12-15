# Ordinary trees from fal (codex-15)
Status: done

## Done

- `d87ab6c` claimed the tree pipeline, six trees, forest atlases and notes.
- `3530b9b` added six species briefs for Nano Banana 2 and sent the reviewed references to Hunyuan 3D 3.1 Pro. Replaced the procedural spray generator with the giants’ depth layers. The shared bake samples each GLB at 1.68 million surface points. The ordinary trees use 160 px tiles and drop the horizontal slice through the base to avoid a stretched trunk. Both levels use the same vertices.
- `927c942` refined the crown edges after checking the first bake in the park. Use the outside surface on both sides and recover brushwork from each reference. Remove broad gradients before applying it to green pixels. Lower the center of the lighting normals for the ordinary crowns.

## Measured

- Budget before baking is unchanged draw calls, at most 5 ms for Low near trees, the existing 512 px merged layers, no new shader samples or simulation work.
- Pictures and reports on dellpc go in `~/.cache/dinopark-agents/shots/codex-15/`. See `refs.jpg` for the six references.
- Estimated fal spend is $3.19 for seven references ($0.08 each) and seven meshes (using the previous $0.375 rate), including one replacement. The mesh estimator could not quote the endpoint. Estimated total $22.49 of $50.
- Final full meshes use 378, 458, 444, 338, 616 and 534 triangles in conifer, cycad, broadleaf order, A then B. The simpler meshes use 70, 88, 72, 70, 88 and 88. Full triangle area before alpha testing rose from 431 to 1,002 square meters for one of each.
- Codex on dellpc, GTX 1660 Ti, isolated XDG folders, `./play` under the GPU lock. In overview, exhibit, sweep, low, horizon and walk order, whole-scene calls matched on Low (151, 127, 111, 161, 130, 110) and Medium (181, 256, 263, 310, 222, 207). In `--rendercount --preset=1 --nohud`, merged calls matched (10, 20, 19, 13, 14, 13). Merged triangles went from 142848, 607246, 499790, 276970, 91912, 291954 to 115552, 512528, 463532, 246530, 74780, 271664.
- `--rendercount --preset=0 --nohud --rctime --rckinds=trees,nothing` measured Low merged GPU times of 0.015, 0.047, 0.034, 0.013, 0.010, 0.026 ms before and 0.017, 0.087, 0.060, 0.028, 0.027, 0.037 ms after. The other final run peaked at 0.086 ms. The near MultiMesh group peaked at 0.008 ms after. Both are within 5 ms.
- Hiding groups can drift while counting. Low overview attributed one more call each to near and merged in the final timed run, with a one-call drift in the scene. The number of simple and whole chunks drawn matched in all shots. Both versions reported a resource still in use on rendercount exit. One Medium capture stopped with SIGTERM and was rerun.
- Headless fixed 60, `--showcase --preset=1 --crowd=1000 --framecost=1200`, mean 6.56 → 6.08 ms, drawing 0.25 → 0.23, ParkVisuals 0.03 → 0.02. Guests led both worst spikes (26.6 → 22.0 ms). Treat small changes as run variation. Replacing framecost with `--ticks=600` gave byte-identical TICKS lines.

## Choices made

- Codex, 2026-12-14 local, pending Matt's review. Square references give the ordinary crowns room. Pair a stone pine with a Norfolk Island pine, a Japanese sago with a forked Eastern Cape giant cycad, and an Indian laurel fig with a southern magnolia.
- The shell lacked FAL_KEY. The first model.py reference request returned HTTP 401. Used Matt's connected fal account to submit generate.py's same prompts, settings and endpoints. Kept the references, dense GLBs, job IDs and URLs in `~/.cache/dinopark/fal-stage/codex-15/` for reuse.
- The first fig GLB lost all its leaves. Kept it under `rejected/` and used a new reference with a continuous canopy. Warmed the green samples toward moss because the first bake was much bluer than the giants. Fit the crown about the median stem position at the bottom 4% of each GLB so the planting point stays fixed.

## Tests

- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.
- Verified finite vertices, unit normals, UV and index bounds and nonzero triangle areas at both levels. Bounds match the installed meshes within 0.001 mm. Repeating the fit through model.py gave identical JSON and PNG files. The exported giants and both decoded giant atlas rows matched exactly.
- `godot --headless --path . --import` passed. The checked quick run ended with SIGTERM during its native build. On the rebuilt release library, `FAST=1 NO_BUILD=1 tools/test/run_all.sh -q -j 4` passed 17/17 and the same command with `-k treetest` in place of `-q` passed 1/1.
- Final import, geometry checks, unchanged giant checks, release quick tier (17/17) and treetest (1/1) passed again. Compared 932 × 1005 shots at fixed 60 using `--showcase --nohud --shots=...` with camera JSON in the capture folders. See `compare-0.jpg` (Low), `compare-1.jpg` (Medium), their `-gold` versions, the `fp` and `top` sheets, and `distant.png`. Each pair reads left to right. The new canopy masses stand out in the overhead exhibit shot. The fig and magnolia have distinct silhouettes. The forked cycad and the fuller stone pine are especially clear in the low views.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 117/117 on the checked library in 8 min 36 s at `927c942`. Logs in `$TMPDIR/dinopark-tests/run.Gj8wzx/`.

## Left

- Some layer edges are visible looking up into the pine or down onto crowns. A walkway partly obscures the magnolia in the detail shots. The first cycad is in deep shade on Medium. See the alternate angles in `after/0/` and `after/1/` too.
