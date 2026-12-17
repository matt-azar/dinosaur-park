# Park presentation and driving (item-122)
Status: open

## Done
Reproduced the blocked maintenance windshield, vanishing trees, cash formatting and frame rate display on Dinosaur Park v0.4.0-beta.1+g0f5eb36e. Restored the small outlined speed readout and compact cash badge. Changed the shared ambient and vehicle mix.

## Measured
Six 16-second offline scenes at default volumes. The strongest persistent 25–400 Hz tone fell 11.4 dB on the showcase street and 9.4 dB overhead. The nearby animal scene stayed within 0.5 dB RMS. Starter landing motors went from six to zero.

## Choices made
Use Godot 0.3.1 on shipping/godot as reference. Keep exact values where the ledger has space. Retain the park's recordings.

## Workarounds
Disposable scene fixture for repeatable views at ten seats with a fixed street, sun and heading. The fixture uses a borrowed vehicle and checks repeat draws and tick stability. Normal shot lists check full simulation digests.

## Tests
- `zig build test -j3 --summary all` for the HUD, plus focused audio checks and offline renders.
- GPU screenshots under the shared lock, isolated profiles and supplied preview saves.

## Left
Integrate and verify driving, vehicle interiors, vegetation, land and water. Compare High and Ultra, run the combined checks and independent review.
