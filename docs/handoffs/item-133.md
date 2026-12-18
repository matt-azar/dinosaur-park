# Distant scenery on Low and Medium
Status: open

## Done

Codex@cloud-b024 on Dinosaur Park 0.4.0-beta.1. Claims f447d455, e984d713, 451af188 and ad2222f7. Inspected the distant model path in Godot 0.3.1 at 0ac406c5. Reused the standalone renderer's indexed instance batches, including the web path. See [the rebuild and selection notes](../perf/standalone.md#distant-buildings-and-fence-posts).

## Measured

Matt reported 9.7 to 29.6 fps at 1710 × 1030 on Intel UHD CML GT2 in map view, Low, starting from a park at tick 121817. The cloud comparison uses the supplied Showcase recipe at tick 90226 with 161 lots, 30 animals and 212 guests. The cloud Vulkan driver runs in software. No laptop timings or hardware qualification here.

## Choices made

The bake covers all 60 building meshes and the two fence posts. Together the distinct full models have 405,130 triangles, the distant versions have 131,330. The added data takes 618 KiB compressed and up to 1.50 MiB of extra GPU indices across all 62 models. The shared vertex buffers stay intact. Offscreen shadow casters stay at full detail. The existing custom Model detail setting controls eligibility.

## Tests

- Used Zig 0.17.1 and the software SDK from `src/viewer/setup.sh --software` with isolated cache, profile and save. Ran `zig build test`, focused tests of the level reader and screen thresholds, and `node tests/web_renderer.mjs "$sdk"` with spirv-dis.
- Built the WebAssembly game with the flags from `tools/standalone/web/package.py`. Ran `python3 -B -m unittest discover -s tools/standalone -p test_release.py`.
- Regenerated `data/scenery.dpz` with meshoptimizer a225a57 and checked with `python3 -B tools/standalone/art/scenery_lods.py --park "$park" --check`. Verified the hashes and 88 surface ranges against the original pack and checked small parts and glass for identical indices.

## Left

Complete the comparison, clean source check and independent review. Measure frame times on the Intel laptop when Matt runs the game there. The existing hardware qualification assignments remain open.
