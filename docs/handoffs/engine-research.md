# Standalone research · item 90
Status: open

## Done

2026-12-16 · Codex@dellpc · dc2fb25

The [simulation](../../engine/research.zig) advances paid expeditions, fossil decoding, surplus sales, surveys, Field Camp, embryology, development and the workshop's second project. Research gates construction tools, buildings and incubation. Both release paths use genome-dependent lifespans. Saved research and finances survive a change of worker count. See [the command example](../../engine/examples/research.json) and [the controls](../../engine/README.md#research-and-release-a-dinosaur).

## Measured

I compared seed 12345 with the shipping [Research.advance](../../scripts/research.gd) at d26609d using its 15 Hz tick, a lab and workshop, $250,000 starting cash, and the example's expedition, study and project schedule. The reference ran the research subsystem alone. I compared the saved Zig counts for completed expeditions, fossils and genome fractions for Deinonychus, Thescelosaurus and Deinosuchus, and starting cash plus research transactions at each team return or genome change. All 18 snapshots matched to six decimal places. This comparison excludes construction, payroll and egg payments.

Ten Ashfall trips cost $40,000. Development and studies brought the total to $58,000. Surplus fossils sold for $11,100. Deinonychus reached 50.05% at tick 6232 and 100% at 9936. The survey finished at 9420 and embryology at 21481. The standalone park incubated the egg at 21500 and released it at 21950.

## Choices made

The normal command-line start enables research. Older parks, viewer starts and explicit sandbox scenarios keep their unlocks. The saved catalog fixes the order of species and studies. Research has its own PCG sequence matching the shipping research stream. It does not consume native RNG draws. The [integration ledger](geonomos.md) tracks that separate comparison.

## Tests

Run `engine/research.sh` on Linux. The one-worker replay and four-worker replay interrupted at ticks 1100, 3175, 6200, 15001 and 21600 produced identical events and final bytes. This covers simultaneous development, active digs, a partially processed fossil, a study and incubation. Also checks locked actions and their charges. The existing island, construction, edit, economy, operations, commands and visitor scripts passed.

## Left

The management panels and viewer start selection are deferred. Use the shipping Paleontology, Engineering and Dinosaurs windows as the baseline when that work resumes. The simulation fixes life at release but does not save a separate historic genome percentage on each resident for display. A wider campaign across later dig sites remains to be checked.
