# The route search's open queue

Dinosaur Park 0.5.0-dev at `12a43ad`, Zig 0.17.1, December 20, 2026. Work record: [optimization sweep](../godot.md#sending-only-what-changed). Earlier route work: [integer keys](../route-keys/README.md) and the [A\* lab](../route-keys/pell-lab/README.md).

## What was slow

A long dinosaur route on the 768-cell Huge island expands up to 150,000 cells. With the integer keys in place, each expansion cost about 105 ns, and 44% of a dinosaur search's instructions (callgrind) were in `Scratch.pop`: sifting a four-way heap of 16-byte entries that holds thousands of cells. Two per-neighbor divisions (`i % n`, `i / n` in `builtAt` and the row of the expanded cell) were the next largest part for vehicles.

## Why the queue can change and routes cannot

An entry is 128 bits: the key `f` (cost so far plus the estimate, an exact integer) in the high half, the tie-breakers and the cell in the low half. A cell is pushed again only with a lower `g`, so **no two entries in the queue are ever equal**. Any structure that hands back the least entry first therefore pops the same sequence, expands the same cells and returns the same route as the heap. `find` reports the count of expanded cells (`Scratch.expanded`), so "same route" and "same work" can both be checked.

## What changed (`src/kernels/route.zig`)

1. **Front slot** (all kinds). The least entry pushed since the last pop waits outside the queue (`Scratch.front`). The estimate never overestimates a step, so the best neighbor of the cell just expanded is very often the next cell to expand: it is taken straight from the slot and the queue is not touched. About 15 to 19% by itself.
2. **Entries grouped by cost** (a dinosaur's search once it holds 64 open entries, `Queue`, `GROUP_FROM`). A dinosaur's steps cost one of a few amounts, so thousands of open cells share a few dozen keys. Entries of one key wait in a linked list. Only the least key's entries are kept as a heap, and of their 64-bit low halves alone. A small heap of the waiting keys says which list is next. The heap that is sifted on every pop is a few hundred words instead of thousands of double words. A key below the one being served (the estimate guarantees there is none, the code does not rely on it) sends the served entries back to wait and takes over. A search starts on the heap and its entries move over when it grows (`Scratch.group`): the order entries leave in is the same in either, so the switch changes nothing, and the short searches of ordinary play (below) never pay for the lists and the lookup.
3. **One heap for vehicles and buses**, as before, plus the front slot. Off the road nearly every entry has a key of its own (weight 12 and up), and a group for each entry measured 10 to 13% slower than the plain heap on the Showcase.
4. **No division per neighbor.** The row of the expanded cell is `(i * ceil(2^40 / n)) >> 40` (exact for every cell of a map up to 1,024 cells a side, checked at compile time), and the neighbor's built flags are read with the column and row already at hand (`weightAt`).

## Measured

Cloud container (four Xeon threads), ReleaseFast, `-mcpu x86_64` (what `tools/godot-native.sh` ships), 600 routes at least a third of the map apart in the largest walkable region, one run each (after: `56e1706`, before the switch at 64 entries, which measured the same within the run-to-run spread: 353 and 387 for the two Huge dinosaur columns). Mean microseconds a route, before to after. The same routes were found: every `hash` (all route cells and expansion counts) is equal before and after, for all five cases on all three maps.

| Map (seed 7) | Dinosaur | Wader | Swimmer | Vehicle (weight 12) | Bus |
| --- | ---: | ---: | ---: | ---: | ---: |
| Huge reserve, 768 | 545 to 370 | 608 to 426 | 43 to 32 | 676 to 516 | 676 to 506 |
| Huge park, 768 | 580 to 442 | 628 to 498 | 41 to 38 | 726 to 567 | 721 to 556 |
| Showcase, 192 | 124 to 115 | 133 to 128 | 112 to 106 | 200 to 182 | 188 to 171 |

The longest dinosaur route on the Huge reserve (150,326 cells expanded): 22.3 ms to 13.2 ms. On the Huge park (85,731): 11.9 ms to 7.9 ms. The 95th percentile on the Huge reserve: 3.0 ms to 2.2 ms. Runs vary by about 10% with other work on the machine. Earlier runs of the same pairs gave 523 to 390 and 548 to 367 for the two Huge dinosaur columns.

### Short routes and routes in play

Long routes are the tail. A Tracy capture of the Huge reserve at 1x (376 dinosaurs, 2,030 ticks, the `Route search` zone, [capture script](../../profiling.md#checking-it-without-the-window)) recorded 3,941 searches: median 3.4 µs, 99th percentile 23 µs, longest 0.12 ms, 0.01 ms a tick in all. No long route was asked for in those 135 seconds, and the longest tick was 2.8 ms. So routes do not hitch a Huge reserve left to itself. A cross-island route (a ranger sent across the map on foot, an animal with a far goal) is where the 22 ms above would have been one late frame.

With grouping from the first entry, routes of at most 6 and 20 cells (20,000 each, best of five runs) took 0.8 and 1.7 µs against 0.7 and 1.6 µs on the heap. With the switch at 64 entries they take 0.8 and 1.6 µs, and routes of at most 60 and 150 cells 4.1 and 23.8 µs against 4.0 and 24.0 µs. The in-play capture with the new code: 3,946 searches, median 3.5 µs.

`find` with `.vehicle` or `.bus` is used by the tests, `park route` and `routes.verify`. The game's vehicles follow `src/game/vehicles/vehicle_route.zig`. Dinosaurs and staff on foot use `.dinosaur`.

## Run it again

```sh
docs/perf/route-queue/run.sh                 # this checkout
docs/perf/route-queue/run.sh /path/to/src    # another tree, for example `git archive <rev> src`
```

It builds `routes.zig` (and `checkpoint.zig`, see [what the sweep changed](../godot.md#sending-only-what-changed)) against the tree, generates the three parks (`park new 7 768`, `park new 7 768 --mode reserve`, `park showcase`) and prints one `ROUTES` line a case. `CPU=native`, `PAIRS=2000` and `PARK=/path/to/park` (skip building the CLI) change the run. `routes FILE PAIRS WEIGHT` times another save or weight, and `routes FILE PAIRS WEIGHT REACH` routes of at most REACH cells.

## Tried and dropped

- **Grouping for every kind.** Slower for wheels (item 3 above).
- **Landmark estimates** (ALT: exact distances from a few far cells give a better lower bound than the straight line). A probe on the Huge reserve expanded only about 10% fewer cells. The cost of a long route is wide plateaus of equal `f` across open ground, which a better estimate does not narrow.
- **Pruning cells that cannot be on a best route.** The route returned is fixed by the search over any set of cells that contains every best route, so such pruning would be exact. No cheap test for "not on any best route" was found. Jump points (the lab's next step) do not apply as they are: terrain costs vary by cell.
