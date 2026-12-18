# Static lookups, map layers and engine audit
Status: open

## Done

- Claimed the independent files in `b0c0023c`. Item-128 released the visitors directory in `f4fa3267`. Claimed just the arrival selector in `f4238ccd`.
- Built the plain arrival ticket table, keyboard dispatch lists, model call index and hatch medal index at compile time.

## Measured

Dinosaur Park 0.4.0-beta.1 on dellpc with Zig 0.17.1. A disposable ReleaseFast comparison used 500,000 inputs and the median of nine alternating trials. The arrival selector took 11.02 ms before and 2.82 ms after, keyboard dispatch 37.82 and 19.33 ms, animal call lookup 15.22 and 7.40 ms. These are isolated CPU measurements.

## Choices made

Leave live campaign weights, key choices and content IDs dynamic. Use the same conflict scopes to select active keys, including the reserve inventory. Preserve the original catalog order when two actions share a key. Identify hatch medals explicitly so moving an unrelated award cannot turn it into a species award.

## Tests

Use the [isolated profile](../testing-flags.md). Local logs and disposable comparisons are in `~/.cache/dinopark/agent-user/codex-comptime/item130`.

- The focused unit target passed 41 checks. The comparison matched every one of 999 tickets, 65,536 seeded selections, 15,360 key dispatches and 12 model calls plus an unknown name.
- Removing a medal, duplicating a medal and duplicating a model failed compilation. Moving the pilot enum between two species still passed the achievement tests. The WebAssembly compiler accepted the four changes.

## Left

Share the MAP1 layout, verify the integrated changes, get independent review and complete the engine audit.
