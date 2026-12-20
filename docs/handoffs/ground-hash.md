# Ground noise as a texture lookup (item-174)

Status: done

Claude@cloud-groundhash, December 20, 2026. Item 4 of "Found, not fixed" in [mjapc-godot-frame.md](mjapc-godot-frame.md#stalls-and-gpu-pass-december-20-2026-cloud): on Medium and up, Compatibility draws the shadowed sun as an additive pass that runs the ground's whole `fragment()` again, so the ground paint is paid twice a frame.

## Done

- `src/godot/ground_hash.zig`: `hashPoint` (the shader's, in the same f32 order) at every integer point of a 1024 x 1024 lattice from -256, as half floats. `ParkHost.ground_hash()`, `ground_hash_origin()`, `ground_hash_side()` in `src/godot.zig`.
- `godot/scripts/host.gd` (`_take_terrain`, item-173's file, a separate block under rule 13) makes it an `Image.FORMAT_RH` texture once (kept in `ground_hash_tex` across parks) and gives it to the ground and cover materials as `hash_tex`, `hash_origin`, `hash_side`.
- `godot/shaders/zig_ground.gdshader`: `latticeNoise(p)` is `cloudNoise(p)` as one filtered fetch. `cloudNoise` is the bilinear blend of the four corner hashes with smoothstep weights, so sampling the lattice with hardware bilinear filtering at `floor(p) + smoothstep(fract(p)) + 0.5` gives the same value. Outside the lattice (or with no texture, `hash_side` 0) it falls back to the hashes. No mipmaps and `textureLod`, so it is safe inside branches. Used for the five calls whose inputs stay within a 768 m map: `drift` (two), `meadow`, the worn grass's `ragged`, and the rock's `slab` and bed warp. The path marks and deck grain keep `cloudNoise` (their coordinates run past the lattice).

Not baked as the handoff first suggested (drift, meadow and the rest as a map texture at 1 to 2 texels a meter): bilinear filtering of the finished noise would change it by up to about 2% at 1 texel a meter, while filtering the lattice is exact up to the half float (about 0.0005) and the filter's weight precision.

## Measured

- Pictures, cloud llvmpipe, 960 x 540, showcase, 10 views from `tests/fixtures/parity.json` (avenue, lagoon, woodland, canopy, gates at Medium, woodland and canopy at Low, woodland, canopy and lagoon at High), frozen: 8 views have no pixel over 3/255 apart, mean under 0.05/255. The two canopy (120 m) views have up to 11 and 13/255 on 0.002 to 0.003% of pixels: a small moving object on the left (an animal or the balloon), not ground. Side by sides with a difference image x40: project files `agent-shots/2026-12-20-ground-hash/`.
- Frame time: llvmpipe shows no change (woodland, Medium, 1280 x 720: 4.8 fps before, 4.5 and 4.6 after, within noise). In software the texture fetch is the expensive part and ALU is cheap, the opposite of a GPU, so this says nothing about mjapc.
- Estimate, not measured: a `cloudNoise` is about 105 scalar operations (four hashes of about 22), `latticeNoise` about 25 plus one fetch from a small, cache-friendly texture. Every ground pixel calls it three times (about 240 operations saved), worn grass once more and rock up to twice more. Per pass, so twice that on Medium.

## Tests

```sh
zig test src/godot/ground_hash.zig
tools/godot.sh --xvfb --mute --showcase --size 960x540 --fixed-size --shots DIR --views VIEWS.json   # before (git stash) and after, then compare
tests/run_all.sh -q
```

## Left

- The real check on `mjapc` (and `dellpc`): Medium frame time at the woodland and avenue cameras, before and after this commit. Confirm the two passes as well (draws roughly double with shadows on).
- Other per-pixel costs from the same handoff list: dropped grass blades rasterized (item 5), pixel count at 87.5% (item 6). The water shader's single `cloudNoise` could use the same texture if water turns out to matter.

## Review

An independent read of the diff found no bugs. It confirmed the texel addressing, axis order, the hash's operation order and `FORMAT_RH` layout, that all five calls stay inside the lattice on a 384-cell map, and that R16F filtering and `textureLod` in branches are fine in GLES3 and WebGL2. Its caveat: GPUs blend with about 8 bits of weight fraction, so the noise moves by up to about 0.002 (0.006 after `broad`'s smoothstep). The pictures show that as no visible change. Its one suggestion (keep the texture across parks) is in.

`tests/run_all.sh -q`: the Zig unit step has 1 failure of 1,277, `ui_diff_test` (interface diff against 0.3.1). It is Zig UI only, which this change does not touch, and item-173 recorded the same failure before this work.
