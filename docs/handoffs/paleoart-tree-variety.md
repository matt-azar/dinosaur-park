# Ordinary tree variety (codex-26)
Status: open

## Done
- 47199ba claimed the tree assets, baking tools, drawing code, tests and notes.
- fde36c8 added the reference prompts and fit dimensions for Italian cypress and weeping willow.
- Integrated both trees with the existing chunk meshes, MultiMeshes and distant views. Extended treetest to check the layer limit and every demo population.

## Measured
- Budget on Medium is zero added simulation work, under 0.1 ms extra world work per frame, unchanged merged and distant draw counts in settled chunks and at most 5% more triangles overall. While a chunk is waiting to merge, allow two extra MultiMeshes per pass.
- Baseline at 47199ba on dellpc GTX 1660 Ti, Medium showcase, 1,000 guests, 8.13 ms mean, 7.29 median, 24.6 max, 0.29 world and 0.03 park_visuals. Demo at tick 600 had habits=2449229189, money=252300 and trees=4217.
- First integrated bake, 7.94 ms mean, 7.12 median, 24.6 max, 0.28 world, 0.03 park_visuals. No draw count changes in the six Medium shots. Largest increase was 5k triangles at the exhibit. Of texels above the alpha cutoff, 97% on the cypress and 96% on the willow qualify as foliage before import.

## Choices made
- Give the two most common families a third silhouette each. The cypress has a narrow flame of needles and the willow has long hanging sprays. Keep both cycads. This fills the eight texture layers that TreeKernel can encode without changing the native interface.
- Use the middle third of the existing model hash in each family. Keep the old models on the outer thirds and keep the stand mix, rotation, size variation and location in every cell.
- The first willow mesh dropped almost all the hanging leaves, so I ordered a denser crown after inspecting a new reference. Saved the rejected pair in the stage’s first/ folder. Three Nano Banana 2 references and up to four Hunyuan 3D 3.1 Pro meshes cost an estimated $1.74 including a retry after the first dense willow request ended locally with SIGTERM. This brings Living Paleoart to about $24.69 counting both requests.
- Taper the cypress mesh’s flat collar into its lowest branches. Pin just the bottom row of the vertical slices to keep the crown closed at oblique angles. Use a 4 by 4 grid on horizontal slices. In the first bake only 42% of opaque texels passed the green test for browsing, so include blue-green needles in the same moss adjustment as the sequoia.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.
- Integrated quick tier passed 17/17. The demo draws 638 cypresses and 492 willows. The three giant counts remain 21, 13 and 12.
- Inspected both fal references before ordering meshes. The willow shows open forks through olive curtains and the cypress has ascending sprays in a narrow column. Sources live in `~/.cache/dinopark/fal-stage/codex-26/` on dellpc.
- Clean `godot --headless --path . --import`, `tools/test/run_all.sh -j 4 -k "treetest|scenerytest|icontest"` passed 3/3. The two `--demo --ticks=600` lines matched byte for byte. Each new tree has coverage in all 24 distant views. Removing the two sets of rows leaves the old color atlas pixel for pixel.

## Left
- The first dense willow obscures the path beside the fence in the showcase. Narrow the crown and refine the brushwork, then repeat checks and run the locked suite.
