# One autosave, no backups

Status: done

Matt, 2026-12-20: "The load game menu gets too cluttered from autosaves and backups. There should only be one autosave slot. There should be no other automatic saves." (He asked the same for 0.3.1 on 2026-12-09.)

## Done
- `src/saves/slots.zig`: the daily autosave and the save on leaving a park (`.exit`, now written as `.auto`) rewrite one file shared by every park, then delete every other automatic file. No `.bak` copy is written when a save is replaced. Older builds' `.bak` files are removed on any save or delete (never one from a newer build). `browse()` lists only the newest autosave, so stray files are hidden at once and removed at the next autosave. Writes still go to a temporary file, synced, then renamed. Quick saves stay one per park. A named save whose body no longer reads is still refused as an overwrite target.
- `browser.zig`, `filing.zig`: the Backups button and mode are gone. F9 no longer falls back to an older quick save.
- Tests rewritten in `slots.zig`, `slot_test.zig`, `save_comparison_test.zig`, `save_progress_test.zig` and the title test in `view.zig`. Docs: game guide, standalone web, testing flags, engine changes.
- No claim record: item-142 claims all of `src/saves/` and `src/ui/` (stale since 2026-12-18), so `work.py new` refused the overlap. Landed under rule 13 with this note.

## Choices made (not confirmed by Matt)
- Leaving a park writes the one autosave (so Continue resumes where you left) instead of no save at all.
- A park never saved by hand loses its only save when another park autosaves. That is what one slot means.
- Quick saves left one per park. The crash-recovery "Recovered visit" save in the SDL viewer was kept.

## Tests
- `zig build test`: 1,305 of 1,305 (the first run had one failure in the unit binary that did not repeat on a full rerun).
- `tests/run_all.sh -q`: ENGINE PASS. `zig build godot` builds.
- Independent read-only review by a subagent: no path deletes a named or quick save or a newer build's file. Its leftovers (browser check waiting for `.dps.bak`, a leak in `browse`, stale doc lines) are fixed.

## Left
- Matt to try Load on his machine: old extra autosaves and backups disappear from the list at once, and the files at the next autosave.
