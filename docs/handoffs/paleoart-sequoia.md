# Giant sequoia (codex-25)
Status: open

## Done
- 1ad9a05 claimed the tree, its tools, atlas, menu picture, tests and docs.
- Added the giant_c prompt and fit dimensions. The fitter reads the same tree set as the reference generator.

## Measured
- Before on dellpc GTX 1660 Ti, Medium showcase with 1,000 guests averaged 8.14 ms, median 7.30, max 23.6, world 0.29. Demo at 600 ticks had habits=2449229189 and money=252300.
- Budget on Medium is zero tick work, under 0.1 ms extra world work per frame, at most one more near MultiMesh per visible chunk per pass, no additional far calls or triangles, and under 420 triangles per close sequoia.

## Choices made
- Keep the single Giant Trees brush. Use the middle third of the existing cell hash for sequoias so only those trees change shape. The outer thirds keep the araucaria and redwood.
- Use an 18 m Sierra Nevada giant sequoia with a broad cinnamon trunk and a weathered top. The 9:16 painted reference has separated boughs, an open lower trunk and muted jade sprays. Sources stay in `~/.cache/dinopark/fal-stage/codex-25/` on dellpc.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.

## Left
- Check the bake, near and distant views, shared menu picture, performance and test suite.
