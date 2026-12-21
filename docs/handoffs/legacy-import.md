# Open 0.3 saves from the Load screen

Status: done

Matt, 2026-12-21: asked why 0.3.0 saves do not open in 0.5.0 and said yes to building the import into the game (item-206). The rules are in [importing 0.3 saves](../import-saves.md).

## Done
- `src/import_park.zig`: the Python half of the old two-step converter (`tools/import_park.py` `normalize`) is ported to Zig (`normalize`, `convert`). `convert(gpa, json)` returns the verified checkpoint, the save's 0.3 name and its slot summary. The `importer` binary now reads 0.3 JSON directly. `tools/import_park.py` keeps its command line for `tools/comparison/save_route.py`, `tools/paritydiff/make_parks.py` and release packaging, and only runs the helper.
- Port checked byte for byte: the showcase, `tests/fixtures/v2_park.json`, `assets/parks/mission_summit.json` and Matt's three 0.3 saves the old tool read give identical checkpoints.
- Fixes for Matt's real saves, three of six refused before: viewing towers and dome entrances across exhibit fences (`clearFootprints`), retired buildings such as the egg sculpture (unhidden in that park's own catalog, as `_small` lots already were; cabins, lookouts and ruins stay hidden), `camp_hut` as `camp_cabin`, studies whose prerequisites came later (now restored in every park, not only pre-study ones), a six-egg clutch and out-of-range nest genes or days (clamped).
- Load park at the title: **Bring over 0.3 saves (N)** (`browser.zig` `oldButton`, `Action.import_old`; `filing.zig` `oldParks`, `importOld`, `bringOver`). host.gd passes `old_saves` = `OS.get_user_data_dir()/saves` (godot.zig `Config.old_saves`, `Scene.legacy`). Each file becomes a manual save "<name> (0.3)". `imported-0.3.txt` in the profile records name and size.
- `src/tests/old_saves_test.zig`: offered, hidden test saves skipped, a broken file counted, brought over once, offered again when rewritten, loads at the title, each opens and steps.
- AGENTS.md's "Keep legacy save conversion offline" rule replaced by Matt's decision. README, orientation, zig-engine, engine-mechanics, standalone-roadmap and import-saves docs updated.

## Measured
- Converting in a debug build: 0.2 to 0.8 s a park on the cloud container. Matt's 0.3 saves: autosave (v10, day 14), new-showcase (v9, day 24), park-2 (v10, day 25), park-1 (v8, day 86, 53 dinosaurs), backup-1 (v8, day 47), slot1 (v8 reserve, 653 dinosaurs). All pass `tools/run.sh verify` and run 900 ticks with guests and staff arriving.

## Choices made (not confirmed by Matt)
- One button converts every waiting 0.3 save, rather than a row each. It shows only when there is something new.
- Names get " (0.3)", the 0.3 name cut to 34 characters so the suffix fits. A save the converter refuses is recorded, so the button does not come back for it. A save that could not be written (a full drive) is not, and stays on offer. Each file is recorded as soon as it is done.
- Title only. In a park the conversion would have to suspend the running world and its workers.
- Dropping fence edges under a building, instead of refusing the park or dropping the building. An edge between two open cells of a footprint is kept and the park refused.
- No 0.3 import in the SDL viewer (its profile is elsewhere) or the browser build.

## Tests
- `zig build importer` and the comparison loop in this file's history (old helper + Python vs new binary, `cmp`).
- `zig build test`: pass (13 min on the cloud container; includes `old_saves_test.zig` and import_park.zig's own test). `tests/run_all.sh -q`: ENGINE PASS. `zig build godot`. `tools/godot.sh --xvfb --mute --flow-check -- --old_saves DIR`: FLOW_CHECK PASS. After the review fixes, the filtered unit tests (0.3 saves, title single click, offline planes) pass.

## Left
- Matt to click **Bring over 0.3 saves** on his machine and open a park. Windows path untested.
- Reviewed: independent read-only review (Claude subagent) of 034be85f. Fixed after it: a passing write failure no longer hides a save for good, the record is written after each file, an out-of-range dinosaur number is refused instead of crashing, and names are cut on a character. Left as is: the import runs in the frame with no progress shown (a few seconds for several big parks), a large animal may clip into a tower where the fence was, and parks with studies now get prerequisite studies they skipped.
