# Static lookups, map layers and engine audit
Status: done

## Done

- Claimed the independent files in `b0c0023c`. Item-128 released the visitors directory in `f4fa3267`. Claimed just the arrival selector in `f4238ccd`.
- `594e5440` built the plain arrival ticket table, keyboard dispatch lists, model call index and hatch medal index at compile time.
- `de1f9b2b` shared the 17 fixed MAP1 layers between the native validator, byte counts, fence offset, editable map allocation, restoration and writing. Pinned the original writer's layer checksum in a test.
- Independent review approved all five changes, including replay equivalence, map validation, contextual controls and hatch rules.
- [The engine audit](../comptime-audit.md) in `ea5d4e1a` covers 434 tracked Zig files, with 33 implementation candidates and six experiments. The new prototypes stayed in disposable copies. Independent review confirmed the integrated revision and the evidence.

## Measured

Dinosaur Park 0.4.0-beta.1 on dellpc with Zig 0.17.1. A disposable ReleaseFast comparison used 500,000 inputs and the median of nine alternating trials. The arrival selector took 11.02 ms before and 2.82 ms after, keyboard dispatch 37.82 and 19.33 ms, animal call lookup 15.22 and 7.40 ms. These are isolated CPU measurements.

## Choices made

Leave live campaign weights, key choices and content IDs dynamic. Use the same conflict scopes to select active keys, including the reserve inventory. Preserve the original catalog order when two actions share a key. Identify hatch medals explicitly so moving an unrelated award cannot turn it into a species award.

Preserve the order of MAP1 validation. Check real bridge codes before the next layer and retain the separate gate, link and probe checks. Keep variable-length lists outside the fixed layer definitions.

## Tests

Use the [isolated profile](../testing-flags.md). Local logs and disposable comparisons are in `~/.cache/dinopark/agent-user/codex-comptime/item130`.

- The focused unit target passed 41 checks. The comparison matched every one of 999 tickets, 65,536 seeded selections, 15,360 key dispatches and 12 model calls plus an unknown name.
- Removing a medal, duplicating a medal and duplicating a model failed compilation. Moving the pilot enum between two species still passed the achievement tests. The WebAssembly compiler accepted the four changes.
- In the disposable comparison against `b0c0023c`, checked offsets and lengths across all side lengths 1 through 1,024 at seven block sizes. Matched 11 maps totaling 712,246 bytes and all 1,608 single-byte mutation or truncation outcomes. The focused target with the MAP1 fixture passed all 42 tests.
- Used `park starter --save start.save`, then `park run start.save 900 --threads 1 --save after.save` with both ReleaseSafe builds from the project root using separate files. Compared with two runs of 450 ticks using four workers, resuming at the middle checkpoint. At tick 4,220 all three saves had SHA-256 `13972717b49dee24d19241bc3509d0a0a56d3a4a28e02344f3c90bfae1414cbf`. Both `cmp` and `park verify` passed.
- With a fresh cache `zig build test -j2 --summary all` passed all 707 tests. Repeated in ReleaseSafe. Compiled with the [WebAssembly flags](../../tools/standalone/web/package.py) and validated the 34,670,978-byte module with Node.
- `tests/run_all.sh` passed, including the four island sizes, command ordering, construction, interrupted work, research, visitor, staffing, edit and economy checks. The keyboard comparison also matched all 15,360 dispatches in a WebAssembly test module running under Node.
- Scanned the Zig files returned by `git ls-files '*.zig'` at `de1f9b2b`. Local audit evidence includes `inventory.tsv`, `guards.txt`, `audit.log` and `extra-bench.log`. Checked 90 report links and all 39 unique finding IDs.

## Left

All five changes and the audit are complete. Future candidates are grouped by implementation and verification needs in the report. Browser checks covered compilation, module validation and keyboard dispatch. No graphical playthrough or whole-game frame rate measurement.
