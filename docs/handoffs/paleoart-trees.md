# Ordinary trees (codex-13)
Status: open

## Done

- `6151ed5` claimed ordinary trees. `afc8a7e` added the bake instructions to the claim.
- Built six meshes with solid trunks, curved sprays and separate simple index lists in `tools/environment/foliage.py`. The giant meshes, all runtime code and shader settings stay as they were.

## Measured

- Budget before editing was zero added calls, shader samples or tick work, at most 5 ms for Low near trees and the same 512 px merged layers. Keep the LOD errors and the existing view count.
- Codex on dellpc, 2026-12-14 local. Pictures, camera JSON, CSVs and logs in `~/.cache/dinopark-agents/shots/codex-13/`. Isolated XDG directories, GPU lock and `./play` on the GTX 1660 Ti. Shot order for counts is overview, exhibit, sweep, low, horizon, walk.
- The original ordinary surfaces sampled four slices on each of three axes. The 6 by 6 grid bent to median depths. Per slice, 192 px became 128 by 171 px in the merged array, or 128 square for cycads. The original radial normals pointed down near the roots. Bare gaps, detached trunk sections, dark slabs at forks and a mostly bare broadleaf A were visible at eye height. The giants keep 320 px tiles and horizontal trunk normals.
- Summed triangle area before alpha testing over the six full meshes fell from 987 to 449 square meters (one of each, model space, before projection). This estimates how much cutout geometry is submitted, independent of camera angle.

## Choices made

- Codex, pending Matt's review. Dense source GLBs and original reference JPGs are absent from this clone. Used the installed meshes, albedo layers, silhouettes, original fitter and both giants as references. Kept the six forms and nominal heights. No fal spend, project total still $19.30.
- Use the same geometry for all presets and store the artwork at the merged array's native size. Each 384 by 256 spray is painted with 3x supersampling and color extended through clear pixels. Leave alpha thresholds, two-sided lighting, life and browsing, wind and chunk switching alone. The new normals follow the wood and round the leaf clumps. Bark stays brown even where browsers strip green leaves.
- See `tools/environment/README.md` for the rebuild and `docs/perf/rendering.md` for geometry costs.

## Tests

- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Checked finite positions, unit normals, UV bounds, both index lists and positive triangle areas for each generated model.

- First bake passed import, 17/17 quick tests and `tools/test/run_all.sh -j 4 -k treetest`. All six LOD errors matched the originals. The exported giant meshes matched byte for byte. Decoded giant rows matched in both atlases.

## Left

- The first Medium sheet shows too much skylight on the lower sprays. Tune the color and normals, repeat comparisons and finish regression checks.
