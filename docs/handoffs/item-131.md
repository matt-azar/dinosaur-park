# Compile-time checks, records, rendering and profiles
Status: done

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

The independent review approved `c0ecc477`, including the housing correction in `469a1778`, all seven save comparisons, visual evidence and profile decisions.

## Measured

Dinosaur Park 0.4.0-beta.1 on dellpc, Linux x86_64, Zig 0.17.1. Disposable profiles and logs live under the isolated codex-comptime user directory, item131. No instrumentation is in the game.

### Implemented lookups and geometry

ReleaseFast medians in milliseconds over 11 alternating pairs after warmup. These CPU timings exclude GPU submission.

| Exercise | Baseline | Revised | Verification |
| --- | ---: | ---: | --- |
| 50,000 calls to Index.advice | 18.65 | 10.24 | Exact line IDs and voices from the shipped speech index for 61 keys across 17 days |
| 1,000 selection and measurement draws | 25.38 | 24.92 | Six wins in 11 pairs. No clear whole-draw gain |
| 1,000 fresh trunk, bough, root and two wheel mesh builds | 34.14 | 23.34 | All 11 pairs faster, same vertex and index hashes |

All 26 speech and geometry checks agreed across all runs. Geometry checks included a seeded meadow with stone rims, an off-screen selection, stars and progress of 0, 0.37 and 1 at four scales. The bus fit and link masks agreed on 128- and 192-cell islands. In the native non-LLVM ReleaseSafe build, `objdump` showed the previous call to atan2 in Roads.init and no such call in the revised initializer.

### Six additional experiments

For each simulation trial a single ReleaseFast binary selected the original path or one prototype at launch. The campaign used Showcase at tick 90226 with three-day family and senior campaigns starting at ticks 90227 and 90228. The reserve used seed 12345, size 128 and full stock. The comparisons include one worker, CLI startup and park loading. Simulated ticks, per-path counters and byte checks are more informative here than small changes in elapsed time.

| ID | Results | Decision |
| --- | --- | --- |
| E1 | On the GTX 1660 Ti at High 1280×720, each frame prepared 1,103 hide tints. Three sets of 120 frames per path gave CPU medians of 2.307 to 2.297, 1.941 to 1.950 and 1.950 to 1.894 ms for the complete dinosaur loop. | Leave unchanged. Five of nine captures favored the table, with the direction changing across runs. |
| E2 | 40 weighted draws in 1,800 campaign ticks. Nine runs per path gave 723.33 to 716.89 ms. The repeat gave 861.19 to 878.78 ms with two wins in 11 pairs. | Leave unchanged. The isolated selector win did not carry through to busy play. |
| E3 | 1,708 guest fallbacks in the campaign. Median time rose from 723.33 to 730.67 ms. The full reserve took 818.75 and 818.45 ms for 600 ticks. | Leave unchanged. No repeatable return for another 10,048 bytes. |
| E4 | 40,000 complete staff answers to 18 question patterns, including competing roles. Medians were 31.27 to 24.37, 30.89 to 24.05 and 30.85 to 24.13 ms across three sets of 11 alternating pairs. All answer text matched. | Keep the role-keyed token lists. Faster in all 33 pairs. |
| E5 | 500,000 room targets at 135 positions, including employee posts, action points and open floor. Three sets of 11 pairs gave 22.64 to 22.36, 22.15 to 22.04 and 22.10 to 22.19 ms. All targets matched. | Leave unchanged. Small, inconsistent changes. |
| E6 | Three full heading searches and one retreat in the campaign. Five 2,000-tick tight-pen sauropod runs per trial exercised 125 heading loops and 15 retreat loops. Across 11 pairs the median went from 300.55 to 301.19 ms. All per-tick position and heading hashes agreed. | Leave unchanged. No reliable benefit from the two candidate lists. |

The hide trial alternated the two formulas in pairs across three captures per set. Each capture kept the last 80 samples after discarding the first five. I used the native shot list after stopping an initial software-rendered probe. The other simulation timings use one measurement per park run.

The campaign and reserve prototypes reproduced the original checkpoints and output. Separate 1,800-tick traces saw 3,073 guest fallbacks in unadvertised Showcase, 49 animal fallbacks in the reserve and 34 guest fallbacks in the active Fence Down challenge. The challenge began with a scenario command at tick zero. Its status reported 1,800 elapsed ticks. An initial trace that stayed on the ready screen was discarded.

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
- `zig build test -j2 --summary all` passed. The first run executed 717 tests plus 18 cached from `test-core`. `tests/run_all.sh` ran 735 ReleaseSafe tests and four Python tests and reached ENGINE PASS, including checkpoint round trips, interrupted work and all island sizes.
- `park starter` on the old build, then `park run` for 900 ticks with one worker, compared to two 450-tick segments with four workers and a process restart. The old and new saves all hash to `13972717b49dee24d19241bc3509d0a0a56d3a4a28e02344f3c90bfae1414cbf`. `park verify` passed. The tick 4220 replay digest is `dd5d16ee29247a6bbff67c9f5b6bc10064f4bf06e8b7f355a71acf42a1427237`.
- Fresh Showcase and full reserve saves matched byte for byte. Resuming each for 1,800 ticks matched the previous build across one and four workers, as did the running Fence Down mission. The 30 authored residents include species with several individuals. Removing the only tyrannosaurus or introducing an unknown resident produced the original errors and no output saves.
- Sixteen deliberately broken inputs failed compilation, including a duplicate or omitted digest field, sparse and oversized flags, excessive cast and line limits, a guard split beyond staffing, unknown and duplicate model mappings, duplicate note roles, duplicate advice aliases, invalid tree dimensions, duplicate Showcase species and a route without a reverse. Review found a missing compile-time housing priority check. `469a1778` added it. Swapping advisers with drivers or carts with medics failed compilation in two further trials.
- `zig build-exe -target wasm32-wasi -OReleaseSmall` using the browser entry point and the package flags produced a valid 34,676,774-byte module, up 5,796 bytes from the previous build. The non-LLVM ReleaseSafe CLI grew from 143,210,325 to 143,386,666 bytes. Two fresh source trees took 4.63 and 4.84 seconds respectively for a native build with shared compiler caches. Those single timings and debug information sizes are descriptive only.
- Chromium WebGL2 using SwiftShader ran the previous and new renderers with nonempty terrain, HUD and skinned draws. All 13 vertex locations matched, including integer joint inputs, offsets, strides and normalization. No GL errors. The stored Node tests use a recording context and compare actual uploaded data.
- `./play --shot-list` at tick 4220 on a GTX 1660 Ti produced byte-identical High, Ultra and low-camera Ultra PNGs at 1440×810. `./play --title-test --threads 4 --quality High --size 1280x720` checked movement, first person, office entry, saving, reloading and damaged-slot recovery. Of 38 PNGs, 37 matched exactly. The remaining backup-list comparison differed only in the minute digits on the two save timestamps. I checked both images and localized the difference to an 8 × 75 pixel region.
- The final housing guard changes compilation only. After adding it, the 698 affected Debug tests passed again with the other suites cached. The native replay and five scenario byte comparisons passed again. I rebuilt the browser module. Its SHA-256 was identical to the earlier build. The full ReleaseSafe headless run and viewer captures were made at `8db86ce8` before this assertion. No macOS, Windows or mobile device checks were run.

## Left

No outstanding implementation or verification work for this assignment. E1, E2, E3, E5 and E6 remain unchanged based on the measurements above.
