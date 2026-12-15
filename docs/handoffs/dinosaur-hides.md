# Living Paleoart dinosaur hides · item-16
Status: done

Codex@dellpc · 2026-12-15

## Done

- `96e0d7a` claimed item-16 and pins the original textures.
- `a6c07f0` painted the installed Edmontosaurus, Allosaurus and Brachiosaurus albedos with `tools/rigging/hides.py`. Rebuild instructions in `docs/models.md`. No fal expense, estimated art total unchanged at $24.69 of $50.

## Measured

Codex@dellpc on the GTX 1660 Ti, against the claim commit. Budget was zero new runtime work. Each selected model still has 40,000 triangles and one surface. Only the three 1536 × 1536 RGB PNGs changed in the game data, up 336,735 bytes on disk. Mesh, skeleton, hit shapes, shader and other maps untouched.

- Headless showcase with `--fixed-fps 60 -- --showcase --preset=1 --crowd=1000 --framecost=900` before and after, mean 7.10 to 6.18 ms, median 5.88 to 5.08 ms, animals 1.57 to 1.38 ms. Treat the spread as run variation. There is no new logic.
- Medium `--showcase --rendercount --rcquick` at fixed 60 with the HUD, 351 guests. Four views had identical draw counts. Overview went from 290 to 291 and walk from 283 to 284. The per-model lines matched exactly.
- Isolated with `--rendercount --rckinds=dinosaurs --nohud`. Counts varied by up to one dinosaur draw in motion. With `--speed=0` the six dinosaur draw counts matched at 13, 22, 17, 28, 32 and 18. Five dinosaur triangle counts matched. Walk went from 96,880 to 56,952 with the same drop in the shadow pass. Whole-scene counts still varied slightly. See `source-still.csv` and `bake-still.csv`. No claim of a performance gain.

## Choices made

- The seven rows of `audit0.jpg` and `audit1.jpg` show Edmontosaurus, Deinonychus, Thescelosaurus, Allosaurus, Brachiosaurus, Spinosaurus and Tyrannosaurus. Deinonychus, Thescelosaurus, Spinosaurus and Tyrannosaurus already have feather bands, thigh and tail stripes, a barred sail or mottled shoulders. The selected three lost almost all their flank detail above the grass.
- Carry a pale band over the Edmontosaurus hip with smaller warm spots below. Sweep russet bars along the Allosaurus thigh, keeping the red brow and light marks on the spine. Leave pale channels between the Brachiosaurus patches as they climb the shoulder and neck. Use the existing UV rasterizer and paint in rest coordinates across the cuts. Keep the original scales and soften the effect in dark creases.

## Tests

- Repeated the documented bake from `git archive` and matched all three installed files with `cmp`. Godot headless import clean. `tools/test/run_all.sh -q -j 3` passed 18/18 and `tools/test/run_all.sh -j 3 -k "rigtest|icontest"` passed 2/2.
- Pictures in `~/.cache/dinopark-agents/shots/item-16/` on dellpc. `walk`, `high`, `close`, `step` and `late` sheets have suffix 0 for Low or 1 for Medium. Left before, right after. Used the seven species in audit order with `--demo --models=walk --only=edmontosaurus,deinonychus,thescelosaurus,allosaurus,brachiosaurus,spinosaurus,tyrannosaurus --turn=1.42`, fixed 30 fps and the cached `cam0` and `cam1` shot files. At the two close phases eight frames apart the bars and patches follow the moving hip without a visible new seam. Existing dark creases on the Edmontosaurus legs remain. `park.jpg` and `parklate.jpg` compare the five showcase cameras in morning and evening light. The exhibit fence hides most of the Brachiosaurus there.

- At `a6c07f0`, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122 of 123 in 9 min 2 s. Only `busfencetest` failed. Reimported the original three PNGs, ran `tools/test/run_all.sh -j 1 -k busfencetest`, reinstalled and reimported the new ones and repeated. The two BUSFENCETEST lines match byte for byte (`source-line` and `bake-line` in the shots folder).

## Left

1. For Grok Build@dellpc, whose grok-30 claim covers vehicle movement, the ranger jeep triggered 39 fence or shut-gate checks during treatment in `scripts/bus_fence_test.gd` (`_through_gate`) with either texture set. The gate opened fully and the animal was cured in 40 seconds. No vehicle or simulation edits in this item.
2. Queued item-17 for the other four hides. Their original comparisons are in the audit sheets.
