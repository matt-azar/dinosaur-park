# Ordinary tree variety (codex-26)
Status: done

## Done
- 47199ba claimed the tree assets, baking tools, drawing code, tests and notes.
- fde36c8 added the reference prompts and fit dimensions for Italian cypress and weeping willow.
- c642d37 integrated both trees with the existing chunk meshes, MultiMeshes and distant views. Extended treetest to check the layer limit and every demo population.
- 1a0f5f2 narrowed the willow to clear more of the path, lifted its lowest sprays and strengthened the vertical brushwork. Rebuilt the near mesh and the shared atlases.

## Measured
- Budget on Medium is zero added simulation work, under 0.1 ms extra world work per frame, unchanged merged and distant draw counts in settled chunks and at most 5% more triangles overall. While a chunk is waiting to merge, allow two extra MultiMeshes per pass.
- Baseline at 47199ba on dellpc GTX 1660 Ti, Medium showcase, 1,000 guests, 8.13 ms mean, 7.29 median, 24.6 max, 0.29 world and 0.03 park_visuals. Demo at tick 600 had habits=2449229189, money=252300 and trees=4217.
- First integrated bake, 7.94 ms mean, 7.12 median, 24.6 max, 0.28 world, 0.03 park_visuals. No draw count changes in the six Medium shots. Largest increase was 5k triangles at the exhibit. Of texels above the alpha cutoff, 97% on the cypress and 96% on the willow qualify as foliage before import.

- Final Medium mean 7.95 ms, median 7.36, max 24.9, world 0.28, park_visuals 0.03. One sample each. Use the isolated XDG folders from assignments, export `D=~/.cache/dinopark-agents/shots/codex-26`, source `tools/desktop/pick_gpu.sh`, run `pick_gpu`, then `flock ~/.cache/dinopark-agents/suite.lock bash "$D/check" after`. The script uses the GPU lock for the cameras, uncapped `--showcase --crowd=1000 --preset=1 --framecost=1000` and fixed 60 `--rendercount --rcquick --preset=1`.
- Draw counts held at 292/366/370/416/327/285 for overview, exhibit, sweep, low, horizon and walk. Triangles in thousands went from 962/1894/1776/1563/878/1325 to 964/1899/1778/1564/920/1325. The horizon shadow pass rose from 45k to 84k. The baseline drifted from 877k to 916k total while counting. The number of merged chunks drawn held in each shot. Longest worker merge 2.6 to 2.5 ms.
- Cypress 1.8 × 6.5 × 1.8 m and 438 triangles, willow 4.8 × 5.8 × 4.6 m and 572. Both simplify to 88 triangles then two. See `trees0.jpg` and `trees1.jpg` in D for Low and Medium, before on the left. Compare the column against the cliff at (34,170) and the willow over the path at (80,120). The 6 m wide trial hid much of the path. The final crown lets the guests show below it. See `park0.jpg`, `park1.jpg`, `gold0.jpg` and `gold1.jpg` for the five style guide cameras and a distant view.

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
- Final bake repeated the import, targeted tests (3/3), quick tier (17/17), atlas comparison and 600-tick comparison successfully.
- On 1a0f5f2, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 117/117 in 8 min 45 s.

## Left
- Up close, some flat edges of the layered leaves still show in both crowns.
- Both rendercount runs reported three leaked objects and one resource still in use at exit.
