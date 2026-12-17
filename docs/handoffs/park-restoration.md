# Park presentation and driving (item-122)
Status: open

## Done
Reproduced the blocked maintenance windshield, vanishing trees, cash formatting and frame rate display on Dinosaur Park v0.4.0-beta.1+g0f5eb36e. Restored the small outlined speed readout and compact cash badge. Changed the shared ambient and vehicle mix in 4fc6c25c.

- 0d7dc082 covers fixed steering, gates, garage headings, four contact points for suspension, the tree brush and path overlap, mission HUD and combat, and the development console.
- 13eeb57c covers interior and exterior poses, steering, wheels, sight lines and tree occlusion.
- cf892578 restores save names in the list, suggestions and export dialog.

- 2fc30c77 restores eye-level foliage, grass, painted land, bank colors, water, minimap dragging, terrain clearance, notices and High defaults for recognized gaming GPUs.
- f407fa00 corrects the cover, spread, stopped clock, camera and station truck cases found during integration. The [recovery plan](../parity-recovery.md) maps follow-up comparisons to the two engines.

## Measured
Six 16-second offline scenes at default volumes. The strongest persistent 25–400 Hz tone fell 11.4 dB on the showcase street and 9.4 dB overhead. The nearby animal scene stayed within 0.5 dB RMS. Starter landing motors went from six to zero.

A two-second ranger launch covered 6.05 m at 1×, 2×, 4× and with park time paused. A sweep over 441 fresh giant planting sites exercised all three silhouettes, including the sequoia.

## Choices made
Use Godot 0.3.1 on shipping/godot as reference. Keep exact values where the ledger has space. Retain the park's recordings.

## Workarounds
Disposable scene fixture for repeatable views at ten seats with a fixed street, sun and heading. The fixture uses a borrowed vehicle and checks repeat draws and tick stability. Normal shot lists check full simulation digests.

## Tests
- `zig build test -j3 --summary all` for the HUD, plus focused audio checks and offline renders.
- GPU screenshots under the shared lock, isolated profiles and supplied preview saves.

- 35 focused slot/session checks, 28 audio checks with the dummy SDL device, 88 vehicle checks, 26 survival checks and 7 forest checks.
- The compositor resized the window to a tile. The isolated X11 resize test reached the requested 736×464 and passed.

## Left
Finish the packaged High and Ultra runs and record independent review.
