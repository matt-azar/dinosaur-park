# Standalone save recovery · item 103
Status: open

## Done

Codex@dellpc · December 17, 2026. In e257315 each named, quick, automatic and exit slot keeps the last verified checkpoint when it is replaced. In 09e4a4e Continue searches those versions, F9 can use the previous quick save and Load has a Backups button. Recovering a backup starts a separate park. Import rejects mission and editor checkpoints.

## Measured

The title run used a private profile at 1280 × 720 on dellpc. The park at tick 1,100 kept its digest through Continue and Load. The reserve had 94 dinosaurs and 36 livestock. After another full save, the exercise changed one byte in the latest checkpoint while leaving its header and length intact. Continue and Load → Backups each opened the earlier reserve with digest `c264f3048d690497aeebd50a903d4237715269c9fb0e10abcabaf7094b17d64b` and an independent park ID.

## Choices made

The writer finishes and syncs the new slot in temporary storage first, then publishes a copy of the verified primary as `.dps.bak`, then replaces the primary. Both publications use same-directory atomic operations. A failed backup leaves the previous primary alone. A broken automatic slot stays on disk and the next save gets another ID. Confirming deletion of a healthy slot also removes its backup. Deleting a damaged slot preserves its backup. Unknown slot and checkpoint versions cannot be replaced or deleted. No simulation format, native module or shipping save changes.

## Tests

- Run `park-view --title-test --models none --size 1280x720` for the checks above. Recovery runs only in the temporary test profile.
- Focused slot tests passed for duplicate names, version protection, damaged data, stale backup selection, a failed backup write and resumed family movement. The profile used a new directory for each test.

- Stopped the writer at the first `fsync` and again just before the second `renameat` on dellpc, after backup publication. The original park at tick 1,100 reopened byte for byte both times. Temporary files never appeared as slots. This exercises process interruption. It does not simulate drive failure.
- Replaced an autosave 27 ticks later, flipped the last byte of the primary and restored the backup. In each row below the restored bytes matched the original. After a further 750 ticks with four workers, every byte still matched the uninterrupted one-worker run.

| Checkpoint | Tick | Work in progress |
|---|---:|---|
| Park | 1,100 | Research and two expeditions |
| Sandbox | 1,590 | 18 posts, nine vehicles, three service requests |
| Transit | 105 | Official exercise running |
| Reserve | 120 | 94 dinosaurs and 36 livestock |

Mission and editor saves were rejected by the normal import path. A profile stores the earliest unlock dates and best mission times in both `achievements.json` and `achievements.json.bak`. Writers merge under a profile lock before saving. A missing or truncated copy can use the other one. Unknown medals, missions or schema fields keep the profile read-only. The focused test covers two windows, a truncated document, an unknown medal and damage to both copies.

## Left

Check the independent showcase after reload. Repeat the install, upgrade and cross-platform exercises in milestone 6.
