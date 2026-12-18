# Full 0.3.1 comparison inventory
Status: done

## Done

- 56f1883a added the [source probes](../../tests/fixtures/parity/), two pinned source indexes, archived log hashes and an offline comparison report.
- f4619c10 added keyboard and context comparisons, embedded test ownership, the [inventory guide](../parity-inventory.md) and links from the earlier recovery records.
- This closes the inventory assignment only. **All 12 end-to-end journeys remain open.** No simulation, runtime UI or asset edits were made.

## Measured

Compared Godot 0.3.1 at 0ac406c5 with Dinosaur Park v0.4.0-beta.1+g194c93c3. Of 647 probes, 58 describe source differences, 13 lack an identified counterpart, 53 document intended changes and 523 locate both sides. The 315 reference files have either a feature or test assignment. The 130 runner entries include 15 without logs in the item-123 archive.

The 233 normalized catalog rows, 30 award titles and 1,122 speech entries agree. All 3,662 indexed clips exist in both trees and match byte for byte. The 66 original action IDs exist. The extra zoom alias and web descent restriction account for two keyboard differences.

## Choices made

Use permanent feature IDs and source links. Keep evidence blank for new observations. Index declarations and candidate checks separately from actual runs. Reviewed the source changes for roadside crews, Low render scale and helicopter pickup that landed during the inventory. Pinned the report after the airborne takeover changes.

## Workarounds

The generator reads committed Git objects and needs both pins. The offline report is searchable without repository access. Linked sources require a clone or GitHub access.

## Tests

- `python3 -B tools/standalone/parity_inventory.py --drift --html .zig-cache/check.html --json .zig-cache/check.json` passed on f4619c10.
- `python3 -B -m unittest discover -s tools/standalone -p 'test_*.py'` passed all ten tests, including eight for the inventory.
- `python3 -B tools/standalone/parity.py` and `python3 -B data/export.py --check` passed. Reporting against the old dashboard correctly marked all 12 earlier builds open.
- Verified all 115 SHA-256 digests against the archived reference logs. Checked route counts, local links, source anchor bounds and CSV readback. Exercised tabs, pagination, source URL, search, filters and CSV in isolated headless Chromium at 1400×980 and 390×830.

## Left

Reproduce the 71 leads, evaluate intended changes and play the mapped cases using the [paired procedure](../parity-recovery.md#how-to-run-a-comparison). Platform, GPU, audio and live gameplay comparisons were outside this source inventory. Keep the original comparisons open until their evidence is reviewed.
