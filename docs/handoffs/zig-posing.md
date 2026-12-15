# Dinosaur posing in Zig

Status: open

Codex@mjapc · item-14 · 2026-12-15

## Done

- `291d8a21` claimed the pure port. The animation overhaul entry says no agent is active and reserves changes to the look for Matt. The overlap reported by the claim checker is on that entry.
- `d826e51b` added a test-only copy of the current animation and a paired skeleton comparison before switching the live implementation.

## Measured

On mjapc, headless at fixed 60, 1,500 walking poses per species without foot placement or fence queries. During the baseline quick suite, the original averaged 53.31 µs per pose across all twelve species. Replaying just the bone setters with constant arguments took 3.44 µs including loops and dispatch. That leaves about 49.87 µs for everything else including clip sampling. Target under half the original total cost with unchanged bone transforms.

An isolated repeat with the full comparison enabled measured 32.99 µs for animation and 2.24 µs for the setter loop. Use that run for comparison with Zig.

## Choices made

- Keep Godot's interpolation of the imported clips and use its quaternion operations from Zig. Batch the writes for each skeleton. Preserve the script callbacks for ground and fence queries, the shared foot placement pass and the drawing-only random stream.
- Compare every local transform including scale, with a limit of 0.00001 on the length of each basis column difference and origin difference. The reference runs only in the test.

## Tests

- Before the port, clean headless import, `tools/test/run_all.sh -j 3 -q` 18/18, `tools/test/run_all.sh -j 2 -k posetest` 1/1. All 20,160 paired poses matched exactly.
- `godot --headless --path . --fixed-fps 60 -- --demo --posetest --posecost` for the timing split.

## Left

1. Integrate the native path and verify transforms, tick checksums and headless frame costs.
2. GPU comparison of the hunting pose sheets on dellpc. GPU runs on mjapc require Matt's approval.
