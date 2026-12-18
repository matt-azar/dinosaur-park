# Full 0.3.1 comparison inventory
Status: open

## Done
Built a source-pinned feature list, data checks, reference file and method indexes, runner coverage and an offline report. Scope is a new inventory. No gameplay was changed.

## Measured
Compared Godot 0.3.1 at 0ac406c5 with Dinosaur Park v0.4.0-beta.1+g194c93c3. All 12 journeys still need paired play. The 647 probes include 58 source differences and 13 cases where no counterpart was located.

## Choices made
Use permanent feature IDs, file and line links and separate fields for later evidence. Preserve historical observations and hashes for the 115 archived Godot logs from item-123. No historical result is promoted to current parity.

## Workarounds
No player profile, GPU or installed game required for this source comparison.

## Tests
Ran the inventory with --drift, the six focused Python tests, the existing route validator and the generated data check. Exercised filtering, pagination, links and CSV output in isolated headless Chromium at desktop and narrow sizes.

## Left
Finish the inventory guide, cross-links and final checks. Play verification, fixes and release qualification remain separate work.
