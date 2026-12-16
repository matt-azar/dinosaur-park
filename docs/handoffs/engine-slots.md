# Native player saves · item-86
Status: done

## Done
Codex@dellpc · 2026-12-16. Claimed in 0d78b8d. 8e4c774 added the slot service. 1092f3f checks a visitor restart. c89b5ee added the save browser. de139ec integrated loading and portable import and export with a running park. The profile has a stable ID for each park and a separate ID for each slot.

## Measured
264 bytes per slot beyond the checkpoint. The header carries a SHA-256 digest and the checkpoint retains its own. Listing reads just the headers and file lengths.

## Choices made
Each park normally keeps one automatic save of each kind, independently of its manual saves. With fe8682f a truncated slot survives for recovery and a fresh save takes over. If an unreadable slot becomes readable again, the newest intact header of that kind wins. Bad permissions on one file no longer block all saves. Unknown DPSLOT versions stay off the list and cannot be deleted through the store. Copies of the same seed get independent identities. Atomic file replacement and a profile writer lock keep competing writes separate. Manual slots require the matching park and exact header seen by the player. Display names never determine identity.

## Tests
30 targeted Zig checks including a generated 128-cell island and an admitted family mid-walk. After a full shutdown the party record matched and after 120 ticks its location had changed and the complete digest matched the uninterrupted simulation. A second park using the same name kept its own quick save. Also tested stale deletion, foreign overwrite, truncation, corrupt payload and UTF-8 name collisions. No changes to the simulation, Godot, native library or portable checkpoint format. Used focused checks per Matt.

The GPU interface check exercised 30 steps in an isolated profile, including typing a UTF-8 name, saving, exporting, importing, advancing, then loading with F9 and comparing the complete simulation digest. ReleaseSafe, four workers with the model pack, 1440 × 810. Pictures in ~/.cache/dinopark-agents/shots/item-86. The packaged launcher saved at tick 3356. A new process used Continue and updated the same slot at tick 3393.

Item 88 also limits confirmation of an unsaved exit to repeating the same action during the same warning. With save-on-exit enabled, an error returned by the play loop attempts a separate manual “Recovered visit” before propagating the error. A crash or a failed disk write can still lose progress. The focused slot test covered truncated and future-version slots. The ReleaseSafe viewer loaded matching manual and exit saves. No forced GPU failure was tested.

## Left
87 connects the title. 96 owns Godot JSON migration. 82 will need to gate saving in scenarios. 84 covers browser storage.
