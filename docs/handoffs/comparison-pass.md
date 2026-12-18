# Paired comparisons (item-142)
Status: open

## Done

- Claimed in eaf844ca. Compare the game at Godot 0.3.1 (0ac406c5) to Dinosaur Park 0.4.0-beta.1 on dev. Keep the frozen 647-case [inventory](../parity-inventory.md) and the original 12 play procedures intact.
- Started with the 58 behavior differences and 13 missing features. The first four areas are construction, herd behavior, field play and research/story. Results for other cases remain open until observed.
- 75dda377 restores the fence endpoints, mixed sections, path crossings, circular bulldozing and turf, affordable tree sites and garage warnings. cc29b626 restores the first ten [herd behaviors](comparison/herd.md). 5f721535 restores field controls, catch records, adviser choices and the growing journal.
- Added an isolated reference scene runner. It substitutes the test entry point in a scratch project. The shipping gameplay methods remain unchanged.

## Measured

- 0.3.1 brush probes on 128 cells. Radius four reaches 69 cells. A $50 balance buys the first two of nine clear ordinary tree sites. Five fence panels crossing a path cost $300 with 400 HP on the middle edge. A footbridge instead leaves four panels costing $240. Five bank vertices at heights 1 through 5 become level at 3.
- Three isolated staged runs passed 55, 47 and 91 tests. An existing adviser test treated a path as an obstruction. The updated check includes a blocked building interior and a repairable path edge in the same quote.
- Focused Zig runs checked the two-tree prefix, clipped circles, path and bridge prices, guest path separation, broken fences and the dry-cell rules around people and stock. The reference has no animal veto on grading.

## Choices made

Preserve intentional changes requested by Matt. In particular the dinosaur follows the changed surface. Keep the full batch API atomic and submit the affordable and usable subset from interactive brushes. Keep a single-cell drag safe around buildings.

## Workarounds

The two engines use separate profiles and scratch projects. The Godot probes run alongside the original tests in separate projects so the shipping test runner never sees substituted methods.

## Tests

- In an isolated archive of 0ac406c5 with Zig 0.17.1 and Godot 4.7, run `native/build.sh`, `godot --headless --import`, then `FAST=1 NO_BUILD=1 ROTATING_SEED=142731 tools/test/run_all.sh -j 2`.
- From dev, run `python3 tools/comparison/reference.py "$R"` with R pointing at the imported archive.
- Run the construction, visitor and repair cases in `zig build test`. Exercise the construction UI through `./play --play-test`.
- Store per-route evidence outside Git in the item-142 capture directory. Keep reproducible probes and compact findings in Git.

## Left

Finish the twelve paired journeys, disposition each case against the actual results, rerun after integration and obtain independent review. A passing test count on its own does not close a journey.
