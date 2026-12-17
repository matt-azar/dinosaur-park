# Compile-time checks and HUD icon lookup
Status: done

## Done

- `177d38ff` claimed the three files after item-124 landed manual save replacement in `7472c257` and narrowed its scope in `e2313f97`.
- `d635a751` implemented the shared slot header field list, collision dimension checks and static HUD rectangle map in Dinosaur Park 0.4.0-beta.1 with Zig 0.17.1.
- `d4dfbe10` recorded independent review of the integrated commit. The reviewer reproduced both header checksums and found no issues with backup handling, interrupted writes or the new overwrite protections.

## Measured

- On dellpc the same starter save reached tick 4,220 with byte-identical checkpoints on `5ba17183` and `d635a751`. The single-worker run matched a four-worker restart at the halfway point. SHA-256 was `a91d1e34f7da62d043b0326cf631b8dd7ef576398144380b8846c1e6e04c0ad9`.
- Both codecs agreed on all 264 bytes across two versions, four save kinds and three label layouts. The new reader rejected a single-bit change at each byte position. Both rejected invalid magic, tag, label length and reserved bytes with recomputed checksums.
- The desktop HUD emitted identical vertex data for all 101 icons and three unknown names. The 606 vertices occupied 24,240 bytes. No frame rate measurement was made.

## Choices made

Keep the explicit tag, label and reserved word validation in the slot reader. Check fixed headers with known checksums, since a shared field list could reorder two equally sized fields and still round-trip successfully. Keep unknown HUD icons blank.

## Tests

- `zig build test -j2 --summary all` passed 655 tests including imports, slot recovery, confirmed overwrite, growth, HUD drawing and every named icon. The focused run passed 52 checks.
- After item-124 added another shoreline fix in `eac98a89`, all 61 focused checks passed together, including its new swimmer regression, the Save As confirmation flow, slot checksums, growth and the HUD atlas.
- Using the [isolated profile](../testing-flags.md), run `park starter --save start.save` once. Use `park run start.save 900 --threads 1 --save one.save` with each build in separate output directories. Compare with two successive 450-tick runs using `--threads 4`, resuming the first output. Check with `cmp` and `park verify`.
- In disposable source copies, swapping head and tail widths, changing trunk back to a 64-bit integer and widening the nanosecond field all failed compilation at the intended checks. Local comparison harnesses and logs are under `~/.cache/dinopark/agent-user/codex-comptime/` on dellpc.
- Built the Linux viewer in ReleaseSafe. Inspected `./play --shot-list` with the starter save at tick 3,320, HUD on, 1440 × 810, High and Ultra, NVIDIA GeForce GTX 1660 Ti. Both views showed the correct menus, artwork and controls. The test used the Recovery model pack.
- Compiled the full WASI game with the [web builder's flags](../../tools/standalone/web/package.py) in ReleaseSmall and validated the resulting module in Node. Rebuilt item-124's isolated overwrite test with the previous and current stores. Chromium ran the real [profile and file adapter](../../src/web/files.mjs) with IndexedDB and a temporary profile. Creation, confirmed overwrite and reload recovered both parks across two page reloads using current/current/current, previous/current/previous and current/previous/current. See `wasm-store/idb.py` and `wasm-store/idb.log` in the local evidence.

## Left

No outstanding changes for this item. Browser coverage tested persistence directly. The full WebGL interface and frame rate were outside these checks.
