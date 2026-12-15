# Placed rocks at walking distance (codex-19)
Status: done

## Done

- fb4f0df claimed placed rocks.
- 6dab0ef captured the five original shapes. Low shows smooth gradients over angular silhouettes. Medium stretches the masonry speckles over the slab edge.

- b5c9bcb rebuilt all five profiles and painted a tiled stone layer. Updated the art audit.

## Measured

Codex on dellpc, GTX 1660 Ti. Cache S is `~/.cache/dinopark-agents/shots/codex-19`. Use isolated Codex XDG folders per assignments. Run `bash "$S/run" before` on the demo path for a controlled comparison and `bash "$S/field" before` for the in-game `--rocks` grid. Both use a 932 × 1005 window, a 1.65 m camera for the close-ups and a raised camera for the last view. The grid includes an outcrop partly hidden by a tree. The demo path shows it clear of foliage. The demo fixture calls Rocks.add directly and measures construction of 200 mixed rocks across all eight sizes four times per preset.

Before, the boulder, slab, standing stone, outcrop and crag use 42, 28, 36, 72 and 20 triangles respectively. All five together use one surface. Building 200 took 25.6–28.5 ms excluding mesh upload.

After, all five counts and the merged surface count match exactly. Building 200 took 26.7–32.3 ms. This is a stress sample for a dirty chunk, about 0.14 ms per stone, paid at construction. The new 128 × 128 L8 layer adds about 21 KiB with mipmaps.

Repeat both picture commands with `after`, then `bash "$S/sheets" after`. The sheets `after0.jpg` and `after1.jpg` show Low and Medium, originals above replacements, in shape order with strategy last. The `fieldafter` pair shows the same comparison on the hillside.

Run `bash "$S/check" before` and `bash "$S/check" after` on the respective revisions. One run each of `--showcase --crowd=1000 --framecost=1000` with vsync off, and `--rendercount --nohud --rckinds=rocks` on all six shots, by preset. Times in ms. Totals include everything in the shot.

| Preset | Mean before → after | Max | Walk draws / triangles | Overview draws / triangles |
|---|---:|---:|---|---|
| Low | 7.41 → 7.24 | 21.9 → 21.3 | 108 / 622k both | 136 / 586k both |
| Medium | 8.18 → 8.11 | 22.4 → 24.0 | 207 / 1384k → 206 / 1382k | 181 / 985k both |

ParkVisuals stayed at 0.03 ms in all four runs. Rock draws for overview, exhibit, sweep, low, horizon and walk were 3/2/3/5/2/3 on Low both times and 3/2/4/7/5/3 → 2/3/4/7/5/3 on Medium. The removal estimates fluctuate on Medium (even −44k triangles for rocks in the original exhibit). Use the direct mesh counts for geometry. No measurable frame cost change.

## Choices made

- Budget the same triangles, draws and shader reads, no per-frame work and one 128 px paint layer in the existing array. Keep masonry separate. Use the palette’s violet stone at the foot and warm stone above.
- Keep the original cell seed, transforms, radii, burial and crown height. Vary the widths of aligned tiers to form new silhouettes. Blend the triangle normals toward the rounded shape more on the boulder. Wrap the sides twice and paint the caps separately to avoid stretching strokes into the center of the slab.
- Use the existing GPU lock and pick_gpu for all pictures and performance runs. No fal spend.

## Tests

- Before changes, `tools/test/run_all.sh -q -j 4` passed 17/17.
- After changes, `tools/test/run_all.sh -q -j 4` passed 17/17 and `tools/test/run_all.sh -j 4 -k "terraintest|maptest|brushtest|scenerytest|icontest"` passed 5/5.
- Clean `godot --headless --path . --import`. The full `TICKS 600` lines from `godot --headless --path . --fixed-fps 60 -- --demo --ticks=600` match byte for byte (habits=2449229189, money=252300).
- `godot --headless --path . "$S/verify.tscn"` passed 800 checks of preview geometry, tint, normals, layer selection, triangle counts and builder material across all shapes and sizes. The picture harness checked triangle area and winding.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 117/117 in 8 min 42 s on b5c9bcb.

## Left

- The field grid places a tree through an outcrop in both versions. Placement is unchanged. Deep tree shadows obscure fine detail.
- Rendercount reports one resource still in use at exit before and after. No errors in the capture runs.
- The map note still names S_STONE for placed rocks. Update it to S_STRATA when folding this handoff. The baked build icon also predates this change. Both are outside the assigned files.
