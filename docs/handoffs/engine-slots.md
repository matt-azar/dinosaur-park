# Native player saves · item-86
Status: open

## Done
Codex@dellpc · 2026-12-16. Claimed in 0d78b8d. Added the slot service and a visitor restart check. The profile has a stable ID for each park and a separate ID for each slot.

## Measured
264 bytes per slot beyond the checkpoint. The header carries a SHA-256 digest and the checkpoint retains its own. Listing reads just the headers and file lengths.

## Choices made
Each park keeps at most one automatic save of each kind, independently of its manual saves. Copies of the same seed get independent identities. Atomic file replacement and a profile writer lock keep competing writes separate. Manual slots require the matching park and exact header seen by the player. Display names never determine identity.

## Tests
30 targeted Zig checks including a generated 128-cell island and an admitted family mid-walk. After a full shutdown the party record matched and after 120 ticks its location had changed and the complete digest matched the uninterrupted simulation. A second park using the same name kept its own quick save. Also tested stale deletion, foreign overwrite, truncation, corrupt payload and UTF-8 name collisions. No changes to the simulation, Godot, native library or portable checkpoint format. Used focused checks per Matt.

## Left
Connect the menu, import, export and Continue.
