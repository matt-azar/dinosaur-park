# What a load drops (grok-6)

Status: open

## Done

- `a1338dd` claimed the area.
- The owner's body in a reserve is saved with the camp and restored on a load: hunger, thirst, bladder, energy, health, position, heading, stance, held item, the item Q swaps back to, torch, and half-felled trees. The first walk after a load puts him back; a later walk follows the camera.

## Measured

- `--savedroptest` (a park, then a reserve, save to the hidden `test` slot, load, read the body back, including the first walk) passed in 6 s, and again in 7 s inside the filtered run.

## Choices made

- The body lives on the camp's dict (`body`, and `chopping` when he has started on something), not a new top-level save key and not on the axe. `axe.gd` holds only the swing in progress, so it is unchanged.
- `last_held` is saved with `held`. Without it, Q after a load would not return to the tool he had set aside.
- Entering walk mode stands him where the camera looks (`CameraRig._set_mode`, which this task does not change). `Player.keep_where` puts the saved place and facing back on the first `walk_changed` after a load, then forgets them.
- A building in `chopping` is saved by its origin, the same id the building's own dict uses (`x`, `z`). If that building is gone on load, that row is skipped. Two buildings on one origin would keep the first.
- A park save includes `body` when the owner exists. Only a reserve (or a mission, which has the kit) applies it, because `Camp.restore` runs from the owner's ready. A park load still starts him where the camera looks.
- His height is saved. While he is on foot the next frame stands him on the ground, which is where a saved height on foot already was.
- No `SaveSystem.VERSION` bump. A save without `body` or `chopping` loads as it did (`migratetest`).

## Tests

- Import (the runner, class cache was stale): 8 s, then `--savedroptest` passed.
- Quick tier, `TMPDIR=$HOME/.cache/dinopark-agents/tmp/grok`, `tools/test/run_all.sh -q -j 4`: 17 of 17 passed in 1 min 46 s.
- `tools/test/run_all.sh -k 'savedrop|save|migrate|camp|reserve' -j 4`: 13 of 13 passed in 1 min 41 s (savedroptest, animaltest, rifletest, swimpreyres, tickreserve, savetest, stagedsave, outposttest, reservetest, migratetest, camptest, wildtest, threadreserve).

## Left

- The camera (item 5). Whether a load should aim it where it was is Matt's call. Left unsaved.
- Carcasses, a loose dinosaur already in the papers, what a dinosaur was doing, and the manager's badge (items 2, 3, 4 and 6).
- None of these new fields are in `_checksum()` yet. The owner's needs, and his position while he walks, must stay out, or `tickrates` breaks. The camera stays out for the same reason. Which of the later fields should go in is listed as those items land.
- `--savedroptest` is not in `docs/testing-flags.md` (that file is outside this task). It should be folded in when the docs are reviewed.
