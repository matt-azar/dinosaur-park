# Ordinary tree variety (codex-26)
Status: open

## Done
- 47199ba claimed the tree assets, baking tools, drawing code, tests and notes.
- Added the reference prompts and fit dimensions for Italian cypress and weeping willow.

## Measured
- Budget on Medium is zero added simulation work, under 0.1 ms extra world work per frame, unchanged merged and distant draw counts in settled chunks and at most 5% more triangles overall. While a chunk is waiting to merge, allow two extra MultiMeshes per pass.

## Choices made
- Give the two most common families a third silhouette each. The cypress has a narrow flame of needles and the willow has long hanging sprays. Keep both cycads. This fills the eight texture layers that TreeKernel can encode without changing the native interface.
- Use the middle third of the existing model hash in each family. Keep the old models on the outer thirds and keep the stand mix, rotation, size variation and location in every cell.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.
- Inspected both fal references before ordering meshes. The willow shows open forks through olive curtains and the cypress has ascending sprays in a narrow column. Sources live in `~/.cache/dinopark/fal-stage/codex-26/` on dellpc.

## Left
- Pack and integrate the trees, compare the pictures and costs and run the final tests.
