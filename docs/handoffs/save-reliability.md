# Dinosaur Park 0.4.0-beta.1 save recovery
Status: done

## Done

- Compared Godot 0.3.1 SaveSystem's manual slot, autosave, temporary write and backup path. Kept one-click saving and the independent park and slot identities. A visit remembers which manual checkpoint it opened. If another visit replaces that checkpoint, the next save creates a separate park. This includes quick, automatic and exit saves.
- Loading a quick, daily or exit save older than its changed manual parent no longer targets the later manual generation. Backups still open independently.
- `e0e183a7` preserves visits and covers interrupted writes. `521456d9` adds DPSLOT02 so the older slot reader skips newer progress. DPSLOT01 remains readable and the first backup retains its original header.
- Review found that an unchanged manual file could still allow two visits to rotate each other’s automatic saves. Track the most recent loaded or written generation for each kind. Treat tied timestamps with differing content as separate visits. The backup list now uses singular nouns for a single animal or guest.
- The independent reviewer verified both fixes at `1c49dc45`. Refreshing the list does not authorize an overwrite.

## Measured

- Isolated Linux profile on dellpc. At tick 1100, two paid digs were in flight in the seed 12345 research plan. Simulated a full drive at sync and denied the final primary rename at 1350. The previous generation remained byte-identical. Truncated the test primary, restarted from backup and resumed to tick 2999. Exactly two expeditions had returned. The digest matched uninterrupted play.
- Exercised separate progress folders with the pre-routines `5cf6f870` CLI and `33888b7a`. Loaded a day-21 reserve in the new game, advanced 300 ticks, kept the new file apart and continued the original with the older binary. The new file's hash was unchanged. Another 300 ticks on the new version matched a continuous 600 ticks with four workers. The older reader rejected the new ECO4 records.
- Rehearsed a downgrade in one disposable profile using the slot code from `5cf6f870` and the revised writer. Started with an old auto slot, upgraded that same ID, then reopened with the old reader. It skipped the upgraded primary, loaded the byte-identical previous generation and wrote to a separate ID. SHA-256 of the newer slot was unchanged.
- On Linux, started two processes on the same autosave at tick 226800, then released both writers together. The two primary files matched their respective continuations at 227100 and 227400 byte for byte. The backup matched the original at 226800. Used a temporary harness with the slot code from `1c49dc45` and the reserve checkpoints above.
- Transferred the ordinary park from `tests/park.sh` on Linux to the Chromium package at `1c49dc45`. Importing and exporting `digs.save` at tick 1100 preserved the original bytes. Loaded it, pressed F5, reloaded the page and exported the quick save at tick 1107. Both expeditions were still underway. On Linux both completed once. At tick 3500 all game sections and the simulation digest matched uninterrupted play. Only the saved fraction of a tick in `CLK1` differed, as expected for an interactive save.

## Choices made

- Compare the selected checkpoint digest while holding the slot lock. A conflicting writer gets a fresh park ID only after a successful write. Confirmed Save as overwrites keep the existing stale-row check. No extra buttons.
- Inject failures through the test's private I/O table. No runtime test switches or player profile changes.

## Tests

- Focused Zig checks in `src/saves/slot_test.zig` and `src/saves/slots.zig` passed for both paid digs, older quick saves and two stale visits.
- `zig build test --summary all` passed 519 main checks at `521456d9`, with 35 others cached. The focused slot tests including the follow-up passed for competing autosaves without a manual parent, repeated writes on the separate branch, and tied timestamps.
- At `1c49dc45`, `zig build test --summary all` passed 520 main tests. Three other test steps were cached. Repeated the rollback with the final writer, comparing the retained and upgraded files byte for byte.
- On dellpc, `./play --title-test --models none --size 1280x720 --mute --quality high --output "$out/title"` passed with temporary saves. Continue and Load matched the original park, including its single dinosaur. Both recovered a damaged Last visit as independent parks. Checked Continue and the backup list visually after sharing their count labels. This run did not assess art or performance.
- With both example parks included, `tools/web.sh check "$package" --play` passed in Chromium with software WebGL. Opened the showcase, quick-saved, reloaded the page, continued and wrote a backup. This is one local pass. The intermittent cloud report remains with item 119.
- To repeat the transfer, open **Load park**, import the paid park and export once before opening it. After playing, quick-save, reload the browser and export the newest row. Check the download with `tools/run.sh verify` and `tools/run.sh research`. Run both files to the same tick with `tools/run.sh run`. The control ran for 2400 ticks on one worker. The other visit ran for seven ticks in the browser and 2393 ticks with four workers on Linux.

## Left

- Full installer rollback and exchanging saves on native Windows and macOS remain unverified. Repeat the Linux and Chromium checks on the final package. Keep the previous profile separately. A second successful save can rotate the older compatible backup.
