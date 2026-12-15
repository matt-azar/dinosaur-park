# Ordinary trees (codex-13)
Status: done

## Done

- `6151ed5` claimed ordinary trees. `afc8a7e` added the bake instructions to the claim.
- `c215bd2` built six meshes with solid trunks, curved sprays and separate simple index lists in `tools/environment/foliage.py`. The giant meshes, all runtime code and shader settings stay as they were.
- `9db88c2` tuned leaf color, normals and branch shapes, restored the original culling bounds and rebaked the near and distant assets.

## Measured

- Budget before editing was zero added calls, shader samples or tick work, at most 5 ms for Low near trees and the same 512 px merged layers. Keep the LOD errors and the existing view count.
- Codex on dellpc, 2026-12-14 local. Pictures, camera JSON, CSVs and logs in `~/.cache/dinopark-agents/shots/codex-13/`. Isolated XDG directories, GPU lock and `./play` on the GTX 1660 Ti. Shot order for counts is overview, exhibit, sweep, low, horizon, walk.
- The original ordinary surfaces sampled four slices on each of three axes. The 6 by 6 grid bent to median depths. Per slice, 192 px became 128 by 171 px in the merged array, or 128 square for cycads. The original radial normals pointed down near the roots. Bare gaps, detached trunk sections, dark slabs at forks and a mostly bare broadleaf A were visible at eye height. The giants keep 320 px tiles and horizontal trunk normals.
- Summed triangle area before alpha testing over the six full meshes fell from 987 to 431 square meters (one of each, model space, before projection). This estimates how much cutout geometry is submitted, independent of camera angle.
- Medium `--rendercount --preset=1 --nohud` gave identical scene calls (181, 256, 263, 310, 222, 207) and merged tree calls (10, 20, 19, 13, 14, 13). Near and far MultiMesh calls also matched. Merged triangles fell from 149922, 666534, 514356, 284224, 96332, 303698 to 142848, 648070, 499790, 274786, 91912, 291954. Both runs logged drift in overview, exhibit and walk during group hiding and a resource warning on exit after writing the CSV.
- An intermediate Medium sweep drew one extra distant chunk. The camera-facing quad and chunk bounds come from the near mesh box. Fit each side independently about the root to restore the installed dimensions. All six boxes now match within 0.051 mm.
- In the shots folder, `compare-0.jpg` (Low) and `compare-1.jpg` (Medium) show street, first person, exhibit, above, overview and park at 0.30, with `-gold` sheets at 0.15. The `fp` and `top` sheets pair each variant before and after in conifer, cycad, broadleaf and giant rows. The views use `--showcase --nohud --shots=...` at fixed 60 with the camera JSON beside each set. Some close cameras have a walkway across the tree, particularly broadleaf B. The `distant.png` sheet compares side silhouettes.
- Final GPU runs used the same 932 × 1005 window as `before/bench0.log` and `before/repeat1.log`. Excluded the 1584-wide Medium baseline. In `./play --benchmark=0`, overall fps went 153.8 → 159.7 and walk 136.2 → 139.9. The baseline had an 876 ms outlier, so avoid attributing the difference to trees. At `--benchmark=1`, overall 134.2 → 135.5, walk 125.9 → 124.5, walk GPU 2.28 → 2.27 ms, walk 1% low 67.2 → 55.9 fps. The slowest final Medium walk frame took 26.6 ms. Benchmark averages include a varying crowd. Low averaged 250 → 251 calls, Medium 353 → 353.
- Low `--rendercount --rctime --rckinds=trees,nothing --preset=0 --nohud` gave peak merged time 0.113 → 0.049 ms, walk 0.045 → 0.023 ms. All near, merged and far tree call counts matched. See `docs/perf/rendering.md` for the six shots. The Medium and Low counter logged the same exit leak before and after.
- Headless fixed 60, `--showcase --preset=1 --crowd=1000 --framecost=1200` gave mean 5.90 → 6.01 ms, drawing 0.22 → 0.23, ParkVisuals 0.02 both. Guests led both worst spikes (21.1 → 23.9 ms). The entire `TICKS` line matched byte for byte using `--ticks=600` instead of framecost.

## Choices made

- Codex, pending Matt's review. Dense source GLBs and original reference JPGs are absent from this clone. Used the installed meshes, albedo layers, silhouettes, original fitter and both giants as references. Kept the six forms and nominal heights. No fal spend, project total still $19.30.
- Use the same geometry for all presets and store the artwork at the merged array's native size. Each 384 by 256 spray is painted with 3x supersampling and color extended through clear pixels. Leave alpha thresholds, two-sided lighting, life and browsing, wind and chunk switching alone. The new normals follow the wood and round the leaf clumps. Bark stays brown even where browsers strip green leaves.
- See `tools/environment/README.md` for the rebuild and `docs/perf/rendering.md` for geometry costs.

## Tests

- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Checked finite positions, unit normals, UV bounds, both index lists and positive triangle areas for each generated model.
- First bake passed import, 17/17 quick tests and `tools/test/run_all.sh -j 4 -k treetest`. All six LOD errors matched the originals. The exported giant meshes matched byte for byte. Decoded giant rows matched in both atlases.
- First sheets (`first-fp-0.jpg`, `first-fp-1.jpg`, and the corresponding `top` sheets) showed too much skylight across the lower sprays compared with both giants. The second bake turns those normals out, darkens the conifers, varies the cycad scars, and fills gaps at branch forks.
- After tuning, import, 17/17 quick and `treetest` passed. Two picture starts during a native rebuild missed the shared library. Repeated import and the affected captures successfully. After fitting the bounds, clean import and `FAST=1 NO_BUILD=1 tools/test/run_all.sh -q -j 4` passed 17/17, then `-k treetest -j 4` passed on the same release library. Verified the original giant geometry, color and normal rows again.
- Final `tools/test/run_all.sh -j 4` passed 117/117 in 8 min 33 s. Logs in `$TMPDIR/dinopark-tests/run.4sRp9B`.

## Left

- No ordinary tree work outstanding. The Low timing on mjapc is Matt’s check. The existing render counter drift and exit leak are outside this task.
