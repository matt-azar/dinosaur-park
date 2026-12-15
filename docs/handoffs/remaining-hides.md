# Living Paleoart · remaining dinosaur hides · item-17
Status: done

Codex@dellpc · 2026-12-15

## Done

- `f0759b5` claimed item-17.
- `dc6f267` extended `tools/rigging/hides.py` and installed four albedos. The seven-species recipe in `docs/models.md` starts from `96e0d7a`, before either paint pass. No fal use. Estimated total stays at $24.69 of $50.

## Measured

Codex@dellpc on the GTX 1660 Ti. Budget of zero new runtime work. Only four 1536 × 1536 RGB textures change in the game. Meshes, rigs, hit shapes, normal maps, ORM and shaders stay untouched.

- Four PNGs grew by 210,956 bytes combined. At fixed 60 fps with headless Godot and `--showcase --preset=1 --crowd=1000 --framecost=900`, mean frame cost went from 6.07 to 5.57 ms, median from 4.99 to 4.48 ms and animals from 1.33 to 1.24 ms. Treat this as run variation.
- At fixed 60 with `--showcase --preset=1 --speed=0 --nohud --rendercount --rckinds=dinosaurs`, the overview went from 13 to 14 dinosaur draws and back to 13 on repeat. All six dinosaur rows in `repeat.csv` match `before.csv` including triangles. Whole-scene triangles varied slightly and the counter reported drift on the walk. No measured speedup claimed.

## Choices made

- Compared all seven at walking height and from above. The earlier Edmontosaurus stripe, Allosaurus bars and Brachiosaurus patches survive the change of scale. Of the four remaining animals, Spinosaurus had the plainest flank. Keep the sail dominant and let the pale belly break into a darker band from the tail to the shoulder. The first preview's regular spots looked too uniform.
- Keep the banded arms and fine feather edges on Deinonychus. Group the back feathers into darker fans with warm tips. Wrap a scalloped olive mantle above the Thescelosaurus stripes, breaking it with small cream dashes. On Tyrannosaurus group the slate mottles across the tail root and hip and stop short of the shoulder.
- Evaluate marks on the rest mesh using the same rasterizer and padding as item-16. Share the tilted patch calculation with Brachiosaurus.

## Tests

- Pictures and logs in `~/.cache/dinopark-agents/shots/item-17/` on dellpc. The JSON shot files use the item-16 cameras. Run with the GPU lock and the agent's XDG folders, fixed 30 fps, `--demo --nohud --models=walk --only=edmontosaurus,deinonychus,thescelosaurus,allosaurus,brachiosaurus,spinosaurus,tyrannosaurus --turn=1.42 --shots=FILE`. For the park files use `--showcase --nohud --shots=FILE` instead.
- `walk`, `high`, `close`, `step` and `late` sheets end in 0 for Low and 1 for Medium. Before on the left and after on the right, in the order Deinonychus, Thescelosaurus, Spinosaurus and Tyrannosaurus. Compare `audit0.jpg` and `audit1.jpg` for all seven in camera order. No new breaks visible in close views eight frames apart. The dark lines across the Spinosaurus leg were there before (see `leg.jpg`). The feather grouping is subtle from overhead. The five park cameras in morning and evening light show little of the animals.
- Repeated the documented bake into a new directory. All seven installed PNGs matched with `cmp`. Clean `godot --headless --path . --import`.
- `tools/test/run_all.sh -q -j 3` passed 18/18 before and after. `tools/test/run_all.sh -j 3 -k "rigtest|icontest"` passed 2/2.
- At `dc6f267`, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 125 of 126 in 9 min 8 s. Reimported the four original albedos and ran `tools/test/run_all.sh -j 1 -k busfencetest`. The failure matched byte for byte (`source-line` and `paint-line`). Restored and reimported the painted textures and verified a clean asset diff.

## Left

- The existing ranger jeep issue in `bus_fence_test.gd` belongs to Grok Build@dellpc’s vehicle claim. Both runs reported 39 fence or closed-gate crossings during treatment. The gate opened fully and the animal was cured in 40 seconds.
- Queued item-19 for the Quetzalcoatlus crest, goat and pig legs and pig tail.
