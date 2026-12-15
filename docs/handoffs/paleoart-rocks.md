# Placed rocks at walking distance (codex-19)
Status: open

## Done

- fb4f0df claimed placed rocks.
- Captured the five original shapes. Low shows smooth gradients over angular silhouettes. Medium stretches the masonry speckles over the slab edge.

## Measured

Codex on dellpc, GTX 1660 Ti. Cache S is `~/.cache/dinopark-agents/shots/codex-19`. Use isolated Codex XDG folders per assignments. Run `bash "$S/run" before` on the demo path for a controlled comparison and `bash "$S/field" before` for the in-game `--rocks` grid. Both use a 932 × 1005 window, a 1.65 m camera for the close-ups and a raised camera for the last view. The grid skips occupied cells. The demo fixture calls Rocks.add directly and measures construction of 200 mixed rocks across all eight sizes four times per preset.

Before, the boulder, slab, standing stone, outcrop and crag use 42, 28, 36, 72 and 20 triangles respectively. All five together use one surface. Building 200 took 25.6–28.5 ms excluding mesh upload.

## Choices made

- Budget the same triangles, draws and shader reads, no per-frame work and one 128 px paint layer in the existing array. Keep masonry separate. Use the palette’s violet stone at the foot and warm stone above.
- Use the existing GPU lock and pick_gpu for all pictures and performance runs. No fal spend.

## Tests

- Before changes, `tools/test/run_all.sh -q -j 4` passed 17/17.

## Left

- Implement and check the stone, compare both presets and run the full suite.
