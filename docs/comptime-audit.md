# Zig comptime audit of Dinosaur Park

Audit of `de1f9b2b` on dev, Dinosaur Park 0.4.0-beta.1, Zig 0.17.1, December 17, 2026.

## Implementation and measurements

[Item 131](handoffs/item-131.md) implemented all 33 findings in A through D and profiled all six experiments in E against the engine at `83879a3c`. E4 also landed. Resolving staff question aliases by payroll role cut the median for 40,000 complete answers from about 31 ms to 24 ms in three runs. The other experiments showed no consistent benefit in the calling code. See [the results](handoffs/item-131.md#six-additional-experiments) for timings, counters and decisions.

The engine preserved the original replay digest and save bytes across a four-worker restart. HUD, mesh and speech checks also matched. The [verification record](handoffs/item-131.md#tests) covers desktop and browser behavior, invalid input, and the offline importer.

## Original findings

The tables below describe the code as audited, before item 131. Links point to the updated files. Use the revision at the top for the original implementations. Earlier proposals from [item 130](handoffs/item-130.md) are separate.

### A. Prevent silent mistakes

| ID | Where the assumption lives | Change and acceptance test |
| --- | --- | --- |
| A1 | [Simulation.digest](../src/game/simulation/simulation.zig) and [optional_fields](../src/saves/format.zig) | Declare the digest's own ordered list. Check that it covers the 13 optional capture fields exactly once and use an inline loop to hash them. The last seven run from advisers to gates in the digest and from gates to advisers in the file. Keep the five length-prefixed sections, commands, catalog, clock exclusions and visitor-only path intact. Pin a populated digest, then deliberately omit one field. |
| A2 | [Visitor thoughts and services](../src/game/visitors/visitor_mood.zig), [incident flags](../src/game/visitors/visitor_feedback.zig) and [progress goals](../src/game/progression/progress.zig) | Check the largest assigned tag against the width of the stored mask. Check dense numbering where masks depend on the number of tags. There are 55 thoughts in 64 bits, 14 incidents in 16 bits and 12 goals in 16 bits. Keep saved ordinals stable with fixtures. Test an out-of-range tag and a gap. |
| A3 | [Conversation.Memory](../src/game/player/conversation.zig) | The 64 lines per character exactly fill a u64. Assert that max_lines fits the heard mask and the line count stored in Character, and that max_cast fits the assigned character indices. Test the last line, one over the limit and a saved conversation. Continue validating JSON files at load. |
| A4 | [Entity pools](../src/game/simulation/entities.zig) | Replace positional limits 32768, 8192, 32768, 8192 with an exhaustive table keyed by Kind. Keep the persisted pool order explicit. Derive the eight-byte generation and next prefix used by the preflight length check. Test pool limits, stale handles and corrupt free lists. |
| A5 | [Staff posts](../src/game/staff/staff_posts.zig) and [payroll](../src/game/economy/economy_payroll.zig) | Check every configured crew slot through worker and Group.of at compile time. Verify that crew sizes fit the packed slot, that the guard split fits security staffing and that the generated group order agrees with the allocation pass. Include medics and helicopters separately. Compare the ordered posts and housing assignment with vacancies. |
| A6 | [Model rules](../data/rules.zig), [dinosaur rigs](../src/presentation/animation/dino_rig.zig) and [calls](../src/presentation/audio/scene.zig) | The 12 built-in model names match across these three sources and the default catalog. Generate a single model-key index in the independent content module. Check the rig and call keys against it from the presentation side, allowing explicit silent exceptions. Retain runtime bone and clip checks and the existing unknown-model behavior. Test renamed and duplicate keys. |
| A7 | [Outpost notes](../src/game/survival/survival_outpost.zig) and [stories](../src/game/survival/survival_notes.zig) | The garage and relay depend on the last two table positions. Give those entries explicit roles, derive their indices and check that each occurs once and that indices and counts fit storage. Preserve existing indices for saved notes. Test a reordered special entry and a partially read outpost. |
| A8 | [Tree families](../src/world/generation/forest.zig) | Bind each silhouette list and foliage tint to the same family. Check nonempty variants, positive dimensions and matching family counts. Preserve family order, selection thresholds and random draw order. Compare scenery bytes on normal and giant-tree islands. |

### B. Remove repeated fixed work

| ID | Where to implement it | What remains dynamic and how to check it |
| --- | --- | --- |
| B1 | [Index.advice and thoughtFor](../src/game/advisers/speech.zig) | Split the 49 fixed Dave aliases in 17 groups at compile time. Generate a static map from alias to phrase group, rejecting duplicate aliases. Preserve the preceding Paula, fee, start and build branches, unknown-key behavior and daily voice selection. Keep the separate thought translation rules distinct, including intentional nulls. Compare every alias, unknowns, prefix cases and actual spoken line IDs. |
| B2 | [Selection and measuring rings](../src/ui/hud/ruler.zig) | Generate directions for 24, 72 and 16 divisions using the current f32 expression. Keep the original closing sample at i = n. Reuse each direction at both radii. Projection, thickness, clipping and distance stay live. Compare emitted vertices including an off-screen selection and measure a full HUD draw. |
| B3 | [Paleo progress](../src/ui/management/paleo.zig) and [guest stars](../src/ui/management/guests_feedback.zig) | Generate the 49 endpoints of the 48-step progress ring and the ten star points. Preserve each formula's order of operations, radius, winding, dynamic fill and color. Check zero, fractional and complete progress at multiple UI scales. |
| B4 | [Bus road probes](../src/game/vehicles/bus_map.zig) and [route steps](../src/kernels/route.zig) | Generate four symmetric road probes with yaw and paired masks from STEP_X and STEP_Z. Check that all eight directions have one reverse. Roads.init currently evaluates atan2 inside the road-cell loop. Compare the exact fit masks, route order and tight fence cases. Check generated code first in case the compiler has already moved the work. |
| B5 | [Weathered trunks and limbs](../src/presentation/near_trees.zig), [stones](../src/presentation/meadow.zig) and [wheel meshes](../src/presentation/vehicle_wheels.zig) | Precompute the fixed 32-side trunk and six-side limb samples, stone rim and 10 or 36 wheel angles. Keep height variation, terrain sampling, local axes, tread phase, grooves and dynamic transforms live. Reuse existing directions only where the floating-point expression matches. Compare all vertex and index bytes, then time cold construction. |
| B6 | [Showcase installation](../src/game/openings/showcase_animals.zig) | Build a static index into the species table for genome and first-name selection. Reuse the model index from A6 for life profiles. Keep the active catalog lookup and the runtime seen array. Compare missing, unknown and repeated residents as well as the saved Showcase. This is a startup simplification. |

### What was measured

The following are disposable ReleaseFast experiments on dellpc. Each timing is the median of 11 alternating trials of 50,000 inputs. They measure the indicated operation alone. The renderer, audio decoder and simulation were outside the timed loops.

| Operation | Before | Prototype | Equivalence |
| --- | ---: | ---: | --- |
| Dave alias group lookup | 10.75 ms | 1.11 ms | 49 aliases and three misses, identical phrase groups |
| Building the 73 relative points of the measuring ring | 30.48 ms | 0.92 ms | All three division counts at 200 radii, identical f32 bytes |

The ring experiment reused a scratch buffer and excluded projection, draw submission and GPU work. Treat the numbers as a way to choose experiments. Shipping acceptance still requires checking the real caller. No frame rate estimate follows from either measurement.

### C. Consolidate fixed records

These are maintenance and compatibility improvements. Use a small ordered field list local to each owner. Keep input bounds, semantic checks, error order and allocation behavior explicit. Never copy the native bytes of a Zig struct into a portable file. Each change needs an independent fixture from the earlier writer, since a reader and writer can agree on the same mistake.

| ID | Where to implement it | Contract and test |
| --- | --- | --- |
| C1 | [Totals.write and read](../src/game/economy/finance.zig) | Describe INCIDENT, SCIENCE1 and GRANTS01 once with their ordered categories. Check eight-byte tags, uniqueness and separation from valid amounts. Verify the fixed legacy prefix and that every optional category occurs exactly once. Test all eight group subsets, zero groups, excessive amounts and trailing bytes. |
| C2 | [Building records](../src/game/buildings/building_records.zig) | Share the fixed lot fields and egg payload between write and restoreMode. Preserve the byte-sized rotation, nested site coordinates, optional eggs and separate waiting, flight and disabled sections. Test a populated hatchery, missing partner, bad site, future times and truncations. |
| C3 | [Queue.writeState and restore](../src/core/simulation/command_queue.zig) | Derive the 12-byte CMD1 header and 20-byte record prefix from their integer fields. Keep the core independent. Verify pending order, same-tick IDs, payload budget, duplicate IDs and a truncated final command. |
| C4 | [Traffic writer](../src/game/simulation/entities.zig), [guest capture](../src/game/visitors/guests.zig) and [Traffic.set](../src/kernels/guests.zig) | Give the five f64 lanes one named layout owned by the kernel. Use its width for buffer counts and byte lengths. Keep x, z, vx, vz, half_width in that order. Test five distinct sentinel values, hidden vehicles and guest avoidance beside moving buses. |
| C5 | [Park log entries](../src/game/simulation/park_log.zig) | Check that every possible text length fits below handled_bit. Share the fixed entry fields and isolate the combined size and history flag. Check UTF-8, full-length text, unknown event styles, invalid handles and both flag values. |
| C6 | [Resource writer](../src/integration/pack.zig) and [Store.initOwned](../src/integration/resources.zig) | Derive the eight-byte entry prefix, fixed store header and minimum entry length used before allocation. Retain explicit reserved-byte, name, sort, length and hash checks. Test an exact old pack and malformed entries with recalculated checksums. |
| C7 | [Editing](../src/world/edit.zig), [gates](../src/world/edit_fence.zig), [staff fences](../src/game/staff/operation_fence.zig) and [grass upkeep](../src/game/visitors/services.zig) | Expose named offsets from the new [MAP1 layer list](../src/world/world.zig) for both health arrays, both fence-kind arrays, grass cuts and the end of the fixed layers. Replace the remaining hand-calculated offsets in direct byte edits. Compare each edited byte range with a fresh bake, including both edge directions and partial grass blocks. |
| C8 | [Preferences.loadForDevice and save](../src/ui/management/preferences.zig) | The same 20 ordinary settings are copied in both directions. Use one explicit allowlist with field-type checks. Require every persisted field to be classified, including deliberate exceptions. Leave versions, old binding migration, duplicate shortcuts, preset application and validation explicit. Compare v1, v2, custom settings and a malformed file in isolated profiles. |
| C9 | [Offline importer](../src/import_park.zig) and [map declarations](../src/world/world.zig) | The importer already inlines 14 named layers. Check that these and the three exceptions water, built and cuts partition the 17 current layers. Test missing base64 data, wrong decoded lengths and a grown map. Keep the old importer offline and outside live loading. |

### D. Align boundaries between modules

| ID | Boundary | Change and acceptance test |
| --- | --- | --- |
| D1 | [Desktop terrain](../src/presentation/rendering/gpu.zig), [models](../src/presentation/rendering/model_gpu.zig) and [WebGL](../src/web/gpu.zig) | Put location, Zig type, offset and component interpretation in one target-neutral declaration. Generate SDL attributes and consume the existing WebGL checks from it. Check [JavaScript](../src/web/renderer.mjs) and the shaders independently with nonempty terrain, HUD and skinned draws. Include integer joints, normalized flags and swapped UVs. |
| D2 | [Render types](../src/presentation/rendering/types.zig), [instance and draw parameters](../src/presentation/rendering/model_gpu.zig) and [model shader](../src/viewer/shaders/model.vert) | Extend partial size and offset assertions to every shader-visible member of Camera, Lights, Instance, Params and Draw. Include matrix stride. Test against the compiled shader layout and the browser uploader. A same-size field swap must fail. |
| D3 | [Clay wrapper](../src/ui/clay.zig) and [C adapter](../src/ui/clay/layout.c) | Assert Rect size, field order, alignment and Align values on the Zig side. Add matching C static assertions for Clay_BoundingBox and the alignment mapping. Check the 256-child limit in boundary tests. Keep dynamic flow and screen dimensions at runtime. |
| D4 | [Browser keys](../src/web/sdl.zig), [physical input](../src/web/input.mjs) and [binding names](../src/ui/bindings.zig) | Generate a fixture of supported key codes and expected normalized names from the Zig declarations. Compare with actual browser translation and desktop constants in tests. Include keypad, modifiers on both sides, Escape, function keys and the browser Ctrl exception. Keep current overrides live. |
| D5 | [Sound cues](../src/presentation/audio/sound.zig), [Bank.load](../src/presentation/audio/library.zig) and [mixer](../src/presentation/audio/mixer.zig) | Generate the 53 sound stems and fixed base amplitudes, and check that UI sounds resolve to the UI bus. All 53 converted levels matched the native runtime calculation in a disposable test. Check missing clips, bus routing and PCM samples on both targets. Keep user volume, distance, pitch and decoding live. |
| D6 | [Scenario conditions](../src/game/missions/scenarios/criteria.zig) | Use an exhaustive map from Check to argument shape and win or loss category. Share it between the JSON reader and writer. Keep per-condition numeric limits explicit. Round-trip each condition and reject wrong arities, invalid species and conditions on the wrong side. |
| D7 | [Camp construction](../src/game/survival/camp_supplies.zig) and [project tiles](../src/ui/management/camp_inventory.zig) | Key the positional projects array by Build, including the tower to pack_lookout mapping. Generate the hint from the actual fiber cost. Check UI coverage and preserve display order, including the lookout name and snare fiber requirement. Test each recipe with exact materials and one unit short. |
| D8 | [Content unlock validation](../data/research.zig) and [terrain commands](../src/world/edit.zig) | Give the fixed tool unlock IDs one definition in content. Verify the mapping to actual game tools from the game side, including bridge variants and deliberate aliases. Test the built-in catalog and custom unlocks. Keep building IDs and prerequisite graphs data-driven. |
| D9 | [Livestock records](../src/game/wildlife/stock.zig) and [kernel Stock](../src/kernels/animals.zig) | The stock checker views a row as a flat f64 array. In addition to the existing record size checks, assert every field's type and offset and that the last field ends at STOCK_W times eight bytes. Use the dinosaur checks as a precedent. Deliberately replace a field with u64 to catch equal-size changes. |
| D10 | [Simulator options and help](../src/main.zig) | Generate positional arity sets and usage checks for the Command enum. Cover inspect's zero-or-two and route's three-or-four cases. Keep separate entry points such as new park creation and asset packing outside this table. Compare accepted arguments, help text, invalid options and exit codes. |

### E. Experiments with a stop condition

These were the six hypotheses and acceptance criteria for the follow-up profiles.

| ID | Hypothesis | Keep only if |
| --- | --- | --- |
| E1 | [Dinosaur hideTint](../src/presentation/models.zig) has four warmth overrides plus a default and three variants. Generate the 15 possible colors and select by the loaded model and animal number. | Every component matches, including the neutral fallback, and an animal-heavy frame spends less CPU time preparing instances. |
| E2 | [Campaign arrivals](../src/game/visitors/visitor_arrivals.zig) repeatedly test fixed party ages. Generate child-present and senior-leader flags per composition. | A busy campaign run improves. Grandparents must receive both modifiers. Preserve the exact accumulation order, random draw and plain-ticket shortcut. |
| E3 | [Guest separation](../src/kernels/guests.zig) and [animal separation](../src/kernels/animals.zig) share 628 possible fallback directions at near-zero distances. | All 628 f64 pairs matched the native experiment. Only keep the 10,048 bytes if overlap counters and crowd benchmarks justify them. Verify browser rounding and identical replay hashes first. |
| E4 | [Staff question aliases](../src/game/advisers/dave_park.zig) are static, positional and tokenized repeatedly. Group synonyms and displayed names by payroll role. | Repeated questions benefit and ambiguous synonyms still choose the original first match. Keep the learned vocabulary in the runtime [question model](../src/game/advisers/questions.zig). |
| E5 | [Room targets](../src/game/buildings/rooms.zig) mix three special window actions with ordinary Use names. Resolve those aliases once through a checked mapping. | A room inspection trace justifies the cost. Check the manager, journal, awards, unknown actions and active employees. Ordinary stringToEnum calls already have compiler help. |
| E6 | [Body routing](../src/kernels/body_route.zig) searches 16 headings and restricts openings to quarter turns. Precompute the two candidate lists only. | A route benchmark shows a gain and every chosen heading and tie break matches. Preserve relative heading wrapping, contact tests and live fence geometry. |

I also tested E1 and E2 with 200,000 calls per trial, 11 alternating ReleaseFast trials on dellpc. For E2 the median fell from 13.29 to 7.35 ms. All 262,144 draws across 64 combinations of family, senior and thrill weights matched. For E1 the median went from 2.99 to 2.89 ms, with all 1,275 color cases matching. Two repeat runs kept the large difference for E2. E1's smaller gain varied. Measure real arrival frequency and instance preparation before changing either caller.

### Work to leave alone

- **Ambient shoreline scans.** The [sound observer](../src/presentation/audio/scene.zig) scans every 0.4 seconds. A previous isolated trial at 40,000 samples went from 3.23 to 3.60 ms with a 36-offset table. Repeats were also slower. Keep the existing formula.
- **Floating-point shortcuts.** The [terrain gradient](../src/world/generation/terrain.zig) combines coordinates before diagonal scaling. Changing it to a dot product can change rounding. The [map clearance search](../src/kernels/map.zig) also depends on the starting heading. Avoid approximate rotations in deterministic code.
- **Live data.** Research prerequisites, building prices, player dialogue files, edited islands, seeds, weather, animation clocks and camera projection are runtime inputs. If profiling identifies repeated string searches in a particular content pack, build an index when that pack loads. Preserve validation and invalidation when the pack changes.
- **Already static.** Keep the [pinball rails](../src/ui/office/pinball.zig), [fish geometry](../src/presentation/shoals.zig), [hit circle](../src/ui/hud/hit_marker.zig), [route specializations](../src/kernels/route.zig), [worker callbacks](../src/kernels/jobs.zig), [owner rig name checks](../src/presentation/animation/owner_rig.zig) and [GLB accessor checks](../src/core/assets/glb.zig). Additional inline loops in these areas risk increasing code size.
- **Earlier work.** [Item 125](handoffs/item-125.md), [item 127](handoffs/item-127.md), [item 129](handoffs/item-129.md) and [item 130](handoffs/item-130.md) cover slot headers, capture sections, icon and map geometry, meshes, landscape inputs, fonts, controls, staff details, tickets, calls, awards and map layers. The proposals above address remaining callers and independent assumptions.

## Coverage and execution plan

At the audited commit, `git ls-files '*.zig'` returned 434 files and 137,272 lines. This included all 421 Zig files under src, seven content files, the build script, four experiment files and one benchmark under docs. I scanned the complete inventory for repeated name searches, loops over fixed sets, math with finite inputs, identical wire fields, enum strides, fixed capacities and existing compile-time code. I then inspected the relevant definitions, callers and tests. This is a source audit with selected experiments. It does not claim a line-by-line review or a performance trace of every file.

| Area | Zig files | Result |
| --- | ---: | --- |
| Core, integration and saves | 22 | A1, C3, C6. Keep runtime parser, store integrity, backup and recovery checks. |
| World and kernels | 43 | A8, B4, C4, C7, D9, E3, E6. Keep spatial data, jobs, erosion and RNG dynamic. |
| Simulation, progression, economy and research | 20 | A1, A2, A4, C1, C4, C5, D8. Keep external catalogs and price overrides live. |
| Advisers and player | 23 | A3, B1, E4. Keep asset files, assignments and conversation state live. |
| Buildings, staff and vehicles | 45 | A5, B4, C2, C7, E5. Preserve changing roads, beds, staffing and motor state. |
| Visitors, dinosaurs and wildlife | 61 | A2, A6, C4, D9, E2, E3. Keep live feedback, hunt decisions and movement in simulation order. |
| Missions, openings and survival | 38 | A7, B6, D6, D7. Keep custom scenarios and loaded mission state dynamic. |
| Presentation, animation, rendering, audio and platform | 79 | A6, B5, D1, D2, D5, E1. Device capabilities, loaded models and audio streams stay dynamic. |
| Interface and office | 72 | B2, B3, C8, D3, D4, D7. Preserve Clay layout and dynamic keyboard prompts. |
| Entry files, viewer and browser | 12 | C9, D1, D2, D4, D10. Validate target-specific behavior with actual builds. |
| Data and build | 8 | A6, D8. Keep the generated catalog under the existing export and check process. |
| Test, benchmark and experiment sources | 11 | Use these as fixtures and comparative baselines. Keep their independent expectations. |

The non-Zig review was limited to the C, shader, JavaScript, build and content boundaries relevant to the findings. Third-party library internals and binary assets were outside the search for Zig changes.

### Original execution plan

1. **Checks and lookups.** Run A1–A8 and B1–B6 under one coordinated assignment. Implement A6 before B6. Keep the B4 route probe change isolated within the batch for replay comparison. Start measurements with B1 and B2. Compare native and browser program size, clean build time and the complete caller before retaining a lookup solely for speed.
2. **Records.** Group C1–C9 under one save review, with separately reversible commits per format. Keep C3 inside the portable core. Use the current MAP1 layout for C7 and C9. Compare the original writer with each replacement and feed the same invalid inputs to both readers. Include one-worker runs, four-worker restarts, old slots and interrupted writes. Preserve unknown-version and corruption errors.
3. **Interfaces.** Pair D1 and D2 with desktop and WebGL checks, D3 and D4 with UI interaction tests, and D5–D10 with the owning systems. Test deliberately inconsistent inputs as well as the normal build. Keep platform-specific dependencies out of the local core.
4. **Profile before extending scope.** Log invocation counts in busy parks, reserve play and an active mission for E1–E6. Drop a candidate if the full caller does not improve, or if a binary size, compile time or determinism regression outweighs the gain.

Run the focused tests for each batch, then `zig build test-core`, `zig build test`, `tests/run_all.sh` and a [WebAssembly build](../tools/standalone/web/package.py) using the [isolated profile](testing-flags.md). For visible changes compare the same scenes at High and Ultra and inspect the on-foot view where relevant. For interface contracts, compare actual rendered output or decoded data as well as the Zig layout. Record results using the [assignment procedures](handoffs/assignments.md).
