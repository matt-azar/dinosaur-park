# Park presentation and driving (item-122)
Status: done

## Done

Started at Dinosaur Park v0.4.0-beta.1+g0f5eb36e. Reproduced the blocked maintenance windshield, vanishing trees, cash formatting and frame rate display. The reviewed source is Dinosaur Park v0.4.0-beta.1+gc7887e14.

- 4fc6c25c restores the small outlined frame rate and compact cash display, stops idle motors and quiets the shared background mix.
- 0d7dc082 covers steering, gates, garage headings, suspension, tree radius, path overlap, mission HUD, combat and the development console. Default development output includes graphics, park, event and timing data. Use `PARK_CONSOLE=0` to disable it.
- 13eeb57c covers interior and exterior poses, steering, wheels, sight lines and tree occlusion.
- cf892578 restores save names in lists, suggestions and exports.
- 2fc30c77 restores eye-level foliage, grass, painted land, bank colors, water, minimap dragging, terrain clearance, notices and High defaults for recognized gaming GPUs.
- f407fa00 corrects the cover, spread, stopped clock, camera and station truck cases found during integration.
- eea62754 adds the [recovery plan](../parity-recovery.md), source and test inventory, paired camera lists and evidence records.
- c7887e14 separates chase view, eye level and sighted aim. An opponent in The Tables Turn uses the chosen target elevation. The player can fire during a camera transition. The regular test run now includes eleven scenario tests. The native sound check uses the SDL dummy device.

## Measured

Six 16-second offline scenes at default volumes. The strongest persistent 25–400 Hz tone fell 11.4 dB on the showcase street and 9.4 dB overhead. The nearby animal scene stayed within 0.5 dB RMS. Starter landing motors went from six to zero.

A two-second ranger launch covered 6.05 m at pause, 1×, 2× and 4×. A sweep over 441 fresh giant planting sites exercised araucaria, sequoia and redwood with one tool.

Live Linux package measurements on dellpc, GeForce GTX 1660 Ti, four workers, 932×1005, 4× clock, four seconds of warm-up and twelve seconds sampled per route. These used the item-122 renderer with the f407fa00 gameplay fixes, before the final aiming change. Other build jobs were active. Compare the [earlier package](graphics-pass.md) on the same saves. Figures below show mean fps and 1% low.

| Scene | High | Ultra |
|---|---:|---:|
| Park, 1,000 guests, overview | 87.0 / 58.15 | 71.5 / 48.53 |
| Park, walk | 129.1 / 64.94 | 98.3 / 61.47 |
| Reserve, 1,500 animals, overview | 59.1 / 42.26 | 42.0 / 30.92 |
| Reserve, walk | 145.8 / 68.27 | 119.2 / 50.54 |

Zero dropped simulation ticks. No frame over 33 ms on High. Ultra had one per reserve view, worst 41.3 ms overhead and 36.3 ms walking. The High reserve walk averaged 160.8 fps in the earlier package and 145.8 here. Check the cost of visible vegetation and water under quiet conditions. The reserve overview had already been below 60 fps at 59.4 on High and 42.3 on Ultra.

## Choices made

Use the playable Godot 0.3.1 build (0ac406c5) for the reference. Keep exact balances where the ledger has space. Retain the park's recordings. Keep binary exports distinguishable as .dinopark.save with the shipping stem. Importing a title from a filename can lose capitalization and punctuation. Saved graphics choices take precedence over first-run defaults.

## Workarounds

A temporary scene put eight drivers and two passengers on the same street. It uses a borrowed vehicle slot for the station truck, checking repeat draws and tick stability. Forward and side glances through all ten seats have an open sight line. Normal shot lists also check simulation digests. Two extra fixed tree probes intersected a mountain. Neither was used to judge trees. A guest obscures the standalone avenue in one of seven paired showcase views. Keep the image and repeat on foot. Static reflection colors represent terrain and trees, excluding moving animals.

## Tests

- `zig build test -j3 --summary all` passed, with 568 in the rebuilt test step. Targeted aim checks included the runner, camera retraction against a wall, raising sights and hip alignment. `tools/standalone/art/sound.sh` passed all 34 filtered harness entries including seven sound cases.
- Earlier focused runs covered 35 slot and session checks, 88 vehicle checks, 26 survival checks and 7 forest checks. The axe test places livestock 1 mm behind a fence, then removes it. A tiled compositor changed the requested window dimensions. The isolated X11 window test reached 736×464 and passed.
- `python3 -B tools/standalone/parity.py` assigns 66 reference test files to 12 workflows. Checked missing, stale, partial, matched and deliberate-change records, invalid routes and overwrite refusal. Both emitted view files reproduce the seven camera definitions. Follow the [pilot steps](../parity-recovery.md) for the six passing original Godot checks and the captured High showcase.
- `tools/desktop.sh check` validated the Linux archive, 53 cues and 3,662 voices. `tools/web.sh check` with `--play` passed Chromium rendering, save, reload and backup with software WebGL. The driver reported readback stalls.
- `python3 -B tools/standalone/measure.py "$LINUX" "$STRESS" "$REPORT" --size 932x1005 --quality high` and the corresponding Ultra run produced per-frame records. Keep separate report folders.
- `tests/run_all.sh -q` returned ENGINE PASS. The extracted Linux build passed `--title-test`, `--play-test` and `--challenge-test` with High, four threads and 1280×720. This included a damaged Last visit, two parks, a paid dig, hatching, construction, all six exercises and five missions, retry and record isolation. The seven final Linux frames from `--views` matched the earlier updated renderer byte for byte.
- Independent review by park_review at c7887e14 rechecked the previous findings and logs. No outstanding blocker from that review.

## Left

Full paired journeys are open. Start with save and return, then construction. Prioritize actual controls and audio transitions alongside the stills. Check live boarding and driving in every vehicle, the bus step near its front wheel, hardware listening, full-screen pacing, native Windows and macOS and Low on mjapc when available. The populated reserve overview is still below the frame target. This preview is not release qualification.
