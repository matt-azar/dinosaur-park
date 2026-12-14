# What a load drops (grok-6)

Status: done

## Done

- `a1338dd` claimed the area.
- `aefbc0b` saves the owner's body with the camp and restores it on a load: hunger, thirst, bladder, energy, health, position, heading, stance, held item, the item Q swaps back to, torch, and half-felled trees. The first walk after a load puts him back; a later walk follows the camera.
- `852d9c9` saves dead goats and pigs under `carcasses`, never in `animals`, and brings them back dead with their meat, so vultures, carnivores and the owner can still eat them.
- `4fca724` saves a dinosaur the papers have already reported (`Marketing._loose_seen`) as an array of numbers (`loose_seen`) and restores int keys, so a load does not print the story again or take the reputation.
- `9894994` saves what a dinosaur was doing: `fight_cool`, `_hunt_rest` (set after `_fill_row()`), `dart_dose`, `dart_in`, `_dart_sleep`, `darted` and `water_habitat.mode`. A darted sleeper stays darted. `dart()` is not called on load.
- `5e5e2b4` saves advice already read on the adviser (`seen`), so the manager's badge and the paleontologist's stay dark for it. Dave's last answers are saved as `asked`, and a "Show me" cell is two numbers because a save cannot hold a Vector2i.

## Measured

- `--savedroptest` passed in 8 s: a dead goat, a loose Deinonychus the papers had already reported, that same animal's fight, hunt rest, dart and wade, advice already read (the badge stays dark), Dave's last answer with its cell, and the owner's body in the reserve. Logs: `run.Vfmhs2`.

## Choices made

- The body lives on the camp's dict (`body`, and `chopping` when he has started on something), not a new top-level save key and not on the axe. `axe.gd` holds only the swing in progress, so it is unchanged.
- `last_held` is saved with `held`. Without it, Q after a load would not return to the tool he had set aside.
- Entering walk mode stands him where the camera looks (`CameraRig._set_mode`, which this task does not change). `Player.keep_where` puts the saved place and facing back on the first `walk_changed` after a load, then forgets them.
- A building in `chopping` is saved by its origin, the same id the building's own dict uses (`x`, `z`). If that building is gone on load, that row is skipped. Two buildings on one origin would keep the first.
- A park save includes `body` when the owner exists. Only a reserve (or a mission, which has the kit) applies it, because `Camp.restore` runs from the owner's ready. A park load still starts him where the camera looks.
- His height is saved. While he is on foot the next frame stands him on the ground, which is where a saved height on foot already was.
- No `SaveSystem.VERSION` bump. A save without `body`, `chopping` or `carcasses` loads as it did (`migratetest`).
- A carcass is the animal's living row plus the meat left, the cause, the vultures' time and how long it has lain. It is restored with `Stock.new` and `from_row`, then marked dead (`stock_die`), and the meat is set after `from_row`, which would otherwise fill it. No `setup`, so the load draws no random number it did not draw before. Carcasses are added after the living animals and their mothers, and a carcass is not linked to a mother.
- The carcass's number bumps the livestock counter when it is higher, so the next birth does not reuse it.
- `_loose_seen` is saved as an array of ints. A JSON object would turn the keys into strings, and the papers would not recognize them. A save without the key still reports a loose dinosaur once. `_deaths` is left unsaved: the first look after a load only records the current toll.
- `water_habitat.mode` is saved from the dinosaur's own dict. `water_habitat.gd` did not need a change. The bank was already saved. The path and the chase target are not part of this task, so a chase with no target still ends on its own.
- `fight_cool` and `_hunt_rest` are written after `_fill_row()`, which rebuilds the row and would otherwise leave them at zero. An old save leaves them at zero, `dart_in` at -1 and the water mode empty, which is how a fresh animal behaves.
- `seen` is saved on `Advisor`, so Paula's read advice is kept by the same path as Dave's. It is a dict of string ids, like `dismissed`. A save without the key leaves the badge as it did.
- `asked` is saved only when Dave has answered something, and a load keeps at most the three the window shows, newest last. Each answer is the dict `dave.answer` already returns. `show.cell` is `[x, y]`. The window name, the tool and the map overlay are copied as they are. Any other Vector2i in `show` is encoded the same way, and a two-number array comes back as a Vector2i. A tool is strings, so it stays an array. `dave.answer()` is not called on load, so the model is not loaded and no random number is drawn.

## Tests

- Import when the class cache was stale (9 s), then `--savedroptest` passed in 8 s: the goat, the papers, the dinosaur's fight, rest, dart and wade, advice already read, Dave's last answer with its cell, and the body. Logs: `run.Vfmhs2`.
- After that change, `TMPDIR=$HOME/.cache/dinopark-agents/tmp/grok`, `tools/test/run_all.sh -q -j 4`: 17 of 17 passed in 1 min 34 s. Logs: `run.YQwBpA`.
- `tools/test/run_all.sh -k 'savedrop|save|migrate|camp|reserve' -j 4`: 13 of 13 passed in 1 min 32 s (`savedroptest` 7 s). Logs: `run.2dZ9pz`.
- Full suite before the close, `TMPDIR=$HOME/.cache/dinopark-agents/tmp/grok`, `tools/test/run_all.sh -j 4`: import 7 s (class cache was stale), then 117 of 117 passed in 8 min 59 s. Logs: `run.6uPF6h`.

## Left

- The camera (item 5). Whether a load should aim it where it was is Matt's call. Left unsaved.
- None of these new fields are in `_checksum()` yet. The owner's needs, and his position while he walks, must stay out, or `tickrates` breaks. The camera stays out for the same reason. Later, the checksum should see a carcass (that a goat or pig is dead, and the meat left), which loose dinosaurs the papers have already reported, a dinosaur's fight cooldown, hunt rest, dart and water mode, which advice the manager and the paleontologist have already shown, and Dave's recent answers. It should not see the owner's needs.
- `--savedroptest` is not in `docs/testing-flags.md` (that file is outside this task). It should be folded in when the docs are reviewed.
