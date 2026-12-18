# Compile-time checks, records, rendering and profiles
Status: open

## Done

The [audit](../comptime-audit.md) gives the numbering. The baseline is `83879a3c`. Item 128 was closed before the item 131 claim. The two implementation agents worked in this claim. They coordinated the shared map edits, CLI changes and offline note conversion.

| Work | Commits |
| --- | --- |
| A1–A5 replay, saved bits, conversation capacity, pools and staffing | `a7a48c35`, `e7a51be8` |
| A6–A8 model keys, outpost notes and tree families | `6314613a`, `0036006e`, `bf704b0e` |
| B1–B6 advice, HUD, geometry, bus probes and Showcase | `a91abb5c`, `c092d017`, `6b550afb`, `6314613a` |
| C1–C3 finance, hatchery and command records | `29fafb7f`, `1134e3b7`, `2c2d9365` |
| C4–C6 traffic, log flags and pack lengths | `e7a51be8`, `7ba0e623`, `706e9a52` |
| C7–C9 map offsets, preferences and offline import | `7b08d2e3`, `35965859`, `bf704b0e` |
| D1–D4 vertex inputs, shader layouts, Clay and keys | `faac7aae`, `e3aef403`, `5e61bc14` |
| D5–D9 audio, scenario rules, camp projects, unlocks and livestock | `a9e0b140`, `dc26030d`, `9d512c06` |
| D10 positional arguments and usage | `f8fd3b59`, `71555fc2` |
| E4 staff questions | `8db86ce8` |

## Measured

Dinosaur Park 0.4.0-beta.1, Zig 0.17.1, Linux x86_64 on dellpc. Benchmarks and instrumented variants are in disposable copies under the isolated codex-comptime user directory, item131. The initial E4 and E5 comparison used 11 alternating ReleaseFast pairs after warmup, repeated three times. E4 won all 33 pairs on 40,000 complete calls to staff. E5 varied from a 1.3% improvement to a small regression on 500,000 calls across 135 points in live room layouts.

## Choices made

- Keep digest order independent of file order. The optional replay sections after progress run from advisers through gates.
- Preserve wire versions, custom content, guard vacancies, unique Showcase names and cast JSON validation. The model index consumes generated profiles without modifying the exporter.
- Preserve f32 operation order and the final endpoint. Tread variation, position, growth, lighting, camera and live simulation inputs stay dynamic.
- Preserve first-match payroll order in questions. Continue using the learned vocabulary at runtime.

## Tests

- Focused Zig tests for A through D and E4. `zig build test-core -j2` passed 18/18.
- Differential record checks ran the same fixtures against the previous and revised code. 50 unit checks, one kernel check, six queue and 12 pack tests agreed. The 160-byte guest vehicle capture matched independent little-endian packing. All 80 payload truncations and ten invalid lanes were rejected. Eleven malformed schemas failed compilation.
- `python3 -B tools/import_park.py` with the old and new offline helpers reproduced the same upgraded v2 park with 23 buildings and five dinosaurs. Missing, short and invalidly encoded planes retained their errors.
- `node tests/web_input.mjs "$(src/viewer/setup.sh)"` checked 121 translations. `node tests/web_renderer.mjs "$(src/viewer/setup.sh)"` checked WebGL calls with a recording context and compiled shader layouts. Six field swaps, an invalid livestock field and five malformed usage strings failed compilation. All 158 CLI comparisons agreed on output, error text and exit status. All 53 cue traces agreed across native and wasm32-wasi on synthetic input, including PCM bytes.

## Left

Complete full builds, replay, visual comparisons, final profiling and independent review.
