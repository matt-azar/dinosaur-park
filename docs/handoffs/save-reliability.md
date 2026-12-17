# Dinosaur Park 0.4.0-beta.1 save recovery
Status: open

## Done

- Compared Godot 0.3.1 SaveSystem's manual slot, autosave, temporary write and backup path. Kept one-click saving and the independent park and slot identities. A visit remembers which manual checkpoint it opened. Saving after another visit replaces that checkpoint now branches automatically, including for quick, automatic and exit saves.
- Loading a quick, daily or exit save older than its changed manual parent no longer targets the later manual generation. Backups still open independently.

- `e0e183a7` preserves visits and covers interrupted writes. `521456d9` adds DPSLOT02 so the older slot reader skips newer progress. DPSLOT01 remains readable and the first backup retains its original header.

- Review found that an unchanged manual file could still allow two visits to rotate each other’s automatic saves. Track the most recent loaded or written generation for each kind. Treat tied timestamps with differing content as separate visits. The backup list now uses singular nouns for a single animal or guest.

## Measured

- Isolated Linux profile on dellpc. At tick 1100, two paid digs were in flight in the seed 12345 research plan. Simulated a full drive at sync and denied the final primary rename at 1350. The previous generation remained byte-identical. Truncated the test primary, restarted from backup and resumed to tick 2999. Exactly two expeditions had returned. The digest matched uninterrupted play.
- Exercised separate progress folders with the pre-routines `5cf6f870` CLI and `33888b7a`. Loaded a day-21 reserve in the new game, advanced 300 ticks, kept the new file apart and continued the original with the older binary. The new file's hash was unchanged. Another 300 ticks on the new version matched a continuous 600 ticks with four workers. The older reader rejected the new ECO4 records.

- Rehearsed a downgrade in one disposable profile using the slot code from `5cf6f870` and the revised writer. Started with an old auto slot, upgraded that same ID, then reopened with the old reader. It skipped the upgraded primary, loaded the byte-identical previous generation and wrote to a separate ID. SHA-256 of the newer slot was unchanged.

## Choices made

- Compare the selected checkpoint digest while holding the slot lock. A conflicting writer gets a fresh park ID only after a successful write. Confirmed Save as overwrites keep the existing stale-row check. No extra buttons.
- Inject failures through the test's private I/O table. No runtime test switches or player profile changes.

## Tests

- Focused Zig checks in `src/saves/slot_test.zig` and `src/saves/slots.zig` passed for both paid digs, older quick saves and two stale visits.

- `zig build test --summary all` passed 519 main checks at `521456d9`, with 35 others cached. The focused slot tests including the follow-up passed for competing autosaves without a manual parent, repeated writes on the separate branch, and tied timestamps.

## Left

- Complete viewer and independent review. Full installer rollback and native Windows, macOS and browser exchange still need release qualification.
