# Dinosaur Park 0.4.0-beta.1 save recovery
Status: open

## Done

- Compared Godot 0.3.1 SaveSystem's manual slot, autosave, temporary write and backup path. Kept one-click saving and the independent park and slot identities. A visit remembers which manual checkpoint it opened. Saving after another visit replaces that checkpoint now branches automatically, including for quick, automatic and exit saves.
- Loading a quick, daily or exit save older than its changed manual parent no longer targets the later manual generation. Backups still open independently.

## Measured

- Isolated Linux profile on dellpc. At tick 1100, two paid digs were in flight in the seed 12345 research plan. Simulated a full drive at sync and denied the final primary rename at 1350. The previous generation remained byte-identical. Truncated the test primary, restarted from backup and resumed to tick 2999. Exactly two expeditions had returned. The digest matched uninterrupted play.
- Exercised separate progress folders with the pre-routines `5cf6f870` CLI and `33888b7a`. Loaded a day-21 reserve in the new game, advanced 300 ticks, kept the new file apart and continued the original with the older binary. The new file's hash was unchanged. Another 300 ticks on the new version matched a continuous 600 ticks with four workers. The older reader rejected the new ECO4 records.

## Choices made

- Compare the selected checkpoint digest while holding the slot lock. A conflicting writer gets a fresh park ID only after a successful write. Confirmed Save as overwrites keep the existing stale-row check. No extra buttons.
- Inject failures through the test's private I/O table. No runtime test switches or player profile changes.

## Tests

- Focused Zig checks in `src/saves/slot_test.zig` and `src/saves/slots.zig` passed for both paid digs, older quick saves and two stale visits.

## Left

- Protect newer slots from older builds. Complete viewer and independent review. Full installer rollback and native Windows, macOS and browser exchange still need release qualification.
