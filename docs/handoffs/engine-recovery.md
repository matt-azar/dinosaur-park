# Standalone save recovery · item 103
Status: done

## Done

Codex@dellpc · December 17, 2026. In e257315 each named, quick, automatic and exit slot keeps the last verified checkpoint when it is replaced. In 09e4a4e Continue searches those versions, F9 can use the previous quick save and Load has a Backups button. Recovering a backup starts a separate park. Import rejects mission and editor checkpoints. In `0ab83222` the profile keeps two copies of achievements and best times. `9687f1f8` supplied the operating Day 13 park used for the final recovery check.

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
| [Showcase](engine-showcase.md) | 90,226 | Paid park, 161 buildings, 215 guests, three digs, 30 animals and active transport |

For the showcase the corrupt primary was at tick 90,253. Its backup reproduced the initial 1,621,066 bytes. After 750 ticks the direct, restored and separately resumed runs with one, four and two workers all produced SHA-256 `5293bc5e7b606596762ddeefbf5f4acb033cb22a6008e7e898cb591016b2261d`. At that point the park had 253 visitors, 30 residents and 13 vehicles.

### Reinstall rehearsal

On dellpc the previous Linux preview (binary SHA-256 prefix `8498ac1c`) saved a park at 41,238 ticks, including F5 and Last visit. Copy that test profile before the upgrade. Install the newer preview (`a85f3491`) in a separate test directory, Continue the copy, press F5 and close the window. The newer park reached 41,277 ticks. Record the checksums of the two primary slots, their backups and the awards file. Replace only the executable with the previous one, and launch it against the original profile. That reached 41,279. All five files of the newer profile were byte-identical before and after the rollback. Reinstalling the newer binary and resuming the newer profile reached 41,316. Its backup matched the earlier visit's raw save at 41,277. Each launch used a private X11 display and `PARK_PROFILE` under the GPU lock. This check used the two previews and isolated profiles.

Mission and editor saves were rejected by the normal import path. A profile stores the earliest unlock dates and best mission times in both `achievements.json` and `achievements.json.bak`. Writers merge under a profile lock before saving. A missing or truncated copy can use the other one. Unknown medals, missions or schema fields keep the profile read-only. The focused test covers two windows, a truncated document, an unknown medal and damage to both copies.

## Left

Milestone 6 tracks the corresponding packaged builds and target-specific storage checks. Keep a separate profile for each side of a rollback.
