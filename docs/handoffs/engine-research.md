# Standalone research · item 90
Status: done

## Done

2026-12-16 · Codex@dellpc · dc2fb25

The [simulation](../../engine/src/game/research/research.zig) advances paid expeditions, fossil decoding, surplus sales, surveys, Field Camp, embryology, development and the workshop's second project. Research gates construction tools, buildings and incubation. Both release paths use genome-dependent lifespans. Saved research and finances survive a change of worker count. See [the command example](../../engine/examples/research.json) and [the controls](../../engine/README.md#research-and-release-a-dinosaur).

## Measured

I compared seed 12345 with the shipping [Research.advance](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/research.gd) at d26609d using its 15 Hz tick, a lab and workshop, $250,000 starting cash, and the example's expedition, study and project schedule. The reference ran the research subsystem alone. I compared the saved Zig counts for completed expeditions, fossils and genome fractions for Deinonychus, Thescelosaurus and Deinosuchus, and starting cash plus research transactions at each team return or genome change. All 18 snapshots matched to six decimal places. This comparison excludes construction, payroll and egg payments.

Ten Ashfall trips cost $40,000. Development and studies brought the total to $58,000. Surplus fossils sold for $11,100. Deinonychus reached 50.05% at tick 6232 and 100% at 9936. The survey finished at 9420 and embryology at 21481. The standalone park incubated the egg at 21500 and released it at 21950.

## Choices made

Normal islands created at the title or on the command line enable research. Earlier unrestricted parks and explicit sandbox games keep their unlocks. The saved catalog fixes the order of species and studies. Research has its own PCG sequence matching the shipping research stream. It does not consume native RNG draws. The [integration ledger](geonomos.md) tracks that separate comparison.

## Tests

Run `engine/research.sh` on Linux. The one-worker replay and four-worker replay interrupted at ticks 1100, 3175, 6200, 15001 and 21600 produced identical events and final bytes. This covers simultaneous development, active digs, a partially processed fossil, a study and incubation. Also checks locked actions and their charges. The existing island, construction, edit, economy, operations, commands and visitor scripts passed.

## In a paying park · December 17

The [normal opening](../../engine/park.sh) and [play guide](../../engine/README.md#open-a-normal-paying-park) build a regular park with multiple expeditions, surveys and engineering. Edmontosaurus arrived at tick 495. The park opened at 615. Released Deinonychus at 16,560 with 70.07% and Thescelosaurus at 40,500 with 50.02%. The former genome later reached 80.08%. A resident retains its own release fraction, shown on the animal card. Field Camp expanded the team count to three. At tick 41,200 ten expeditions were complete. The park had spent $90,000 on research and taken $1,000 in surplus sales.

A one-worker run and a four-worker restart at 1,100 and 16,700 produced identical events and final bytes. In a separate branch the lab and workshop were demolished at 1,100. The early egg order was refused for insufficient genome. Kestrel survey and the second project stayed paused until the facilities were rebuilt.

The [viewer check](../../engine/src/tests/park_play_test.zig) builds its own island through the title, visits the locked egg, opens the genome, orders digs, pays for embryology and releases the second species at 60.06%. See [the management handoff](engine-management.md) for controls, the restart and the full year.

## Left

Use active expeditions, both workshop slots and a waiting hatchling as recovery cases for milestone 5. The research system still uses the local modules documented in the integration ledger.
