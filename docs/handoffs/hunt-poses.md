# Hunting pose sheets · codex-42
Status: done

## Done

- `46a55ed` claimed the rig scene, new sheet script and notes.
- `1822650` adds `--poses=DIR` to the rig scene, replays samples from `check_hunt`, measures marked vertices and documents the results. No changes to the game, installed assets or tuning.

## Measured

- Six 2880 × 1080 sheets, 36 samples and 108 views in `~/.cache/dinopark-agents/shots/codex-42/` on dellpc. The six PNGs and `run.log` matched the second run under `repeat/` byte for byte. Both used the GTX 1660 Ti.
- [Open and close readings](../tooling-review.md#3-show-what-moves-on-the-skin-during-a-pose) include Allosaurus at 8.9° and 173.9 mm with a sealed mouth. Only Spinosaurus and Tyrannosaurus clearly change gape. The tool runs only in the rig scene.

## Choices made

- Seed 42 per capture, 60 Hz, fixed model axes, full profile plus two head details. Sample the first snap, largest absolute pull yaw and deepest feed pitch so timing follows each hunter.
- Mark two vertices near the front of the lower lip or beak. Use their mean distance from rest after removing skull motion and restoring adult scale. No pass threshold for jaw separation.

## Tests

- Baseline quick tier passed 17/17. Import passed. Ran the [GPU capture](../models.md#hunting-pose-sheets) twice at final settings and checked the pictures and repeatability.
- After import, `tools/test/run_all.sh -j 4 -q` passed 17/17 and `tools/test/run_all.sh -j 4 -k rigtest` passed 1/1.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122/122 in 9 min 3 s (run.qtSxyW).

## Left

- The remaining binding tools in review item 3 are queued separately as codex-43. Mesh changes remain outside this assignment. Recheck markers after mesh changes.
