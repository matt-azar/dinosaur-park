# Dinosaur Park comparison inventory

Godot 0.3.1 at [0ac406c5](https://github.com/matt-azar/dinosaur-park/tree/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1) and Dinosaur Park v0.4.0-beta.1 at [194c93c3](https://github.com/matt-azar/dinosaur-park/tree/194c93c3fdd7f61005e2612fb2c6563da621c0b9). This is a source review. **All 12 end-to-end journeys remain open.**

## Open the inventory

From a full clone with both commits available, build the offline report and JSON index. The index reads Git objects from both pins. Generating it does not launch either game or touch a player profile.

```sh
mkdir -p .zig-cache/comparison
python3 -B tools/standalone/parity_inventory.py --html .zig-cache/comparison/index.html --json .zig-cache/comparison/index.json
```

Open `.zig-cache/comparison/index.html` in a browser. It starts on **70 review leads**. Reset to see all 647 checks. Select a workflow, search by feature ID, player action or source file, and export the filtered cases as CSV. The export leaves fixture, outcomes, evidence and observer blank and the verdict unverified. Source links require access to the repository. Use `git show REV:PATH` for offline inspection. The two revision fields identify the sources reviewed. Record the actual builds played with the evidence.

The [feature files](../tests/fixtures/parity/) are plain text. Each line holds an ID, workflow, feature, shipping source locations, standalone source locations, classification and replay instructions. Use the IDs in bug reports and captures. A dash in the standalone field means the implementation was not located. A reference to a room or menu for a later addition identifies where that addition fits.

| Workflow | Checks | Different | Unlocated | Deliberate | Mapped | Godot runner entries |
|---|---:|---:|---:|---:|---:|---:|
| save-return | 34 | 4 | 0 | 7 | 23 | 12 |
| construct | 75 | 7 | 0 | 11 | 57 | 16 |
| drive-ride | 38 | 3 | 0 | 2 | 33 | 11 |
| hunt-survive | 55 | 8 | 0 | 2 | 45 | 7 |
| win-retry | 33 | 2 | 0 | 4 | 27 | 9 |
| herd | 69 | 6 | 4 | 4 | 55 | 14 |
| camera-hud | 50 | 4 | 3 | 3 | 40 | 9 |
| living-paleoart | 99 | 5 | 3 | 10 | 81 | 6 |
| open-operate | 60 | 6 | 0 | 1 | 53 | 13 |
| staff-emergency | 46 | 3 | 1 | 5 | 37 | 6 |
| research-story | 69 | 8 | 1 | 2 | 58 | 10 |
| soak-platform | 19 | 1 | 1 | 2 | 15 | 17 |
| **Total** | **647** | **57** | **13** | **53** | **524** | **130** |

- **Different** records a specific discrepancy in source. Verify its reachability, impact and intended behavior before treating it as a regression.
- **Unlocated** records an unsuccessful search. Another subsystem, platform or different name might provide the behavior.
- **Deliberate** covers intended changes and additions, including [documented improvements](engine-changes.md). Check the benefit and adjacent behaviors. This classification cannot authorize a feature removal.
- **Mapped** means both sides have a relevant implementation. Quality, timing, accessibility and correct behavior remain open.

## What to play first

The order below prioritizes progression, unsafe edits, lost player control and recurring reports. Related cases can expose the same cause. Do not count review leads as independent bugs.

| Where | Start here | What would settle it |
|---|---|---|
| [Park operations](../tests/fixtures/parity/operations.psv) | `staff-order-clock`, `staff-breach`, `staff-curb`, `staff-exhibit-care`, `staff-stale-offer` | Simultaneous repair, patient and escape on a busy path. Remove and restore access across a shift and restart. Record order age, reservations, actual care, alert withdrawal and exactly one bill. Verify no $600 contractor option while a mechanic is assigned. |
| [Construction](../tests/fixtures/parity/world.psv) | `grade-pond-actors`, `plant-footprint`, `plant-funds`, `fence-mixed`, `lot-garage` | Compare previews to actual cells and cash for an occupied shoreline, four corners of a wide stroke, five trees with $50, a fence crossing a path and a blocked garage. Preserve intentional dry grading around residents. |
| [Field actions](../tests/fixtures/parity/field.psv) | `exercise-credit`, `rifle-lift`, `rifle-cycle`, `axe-timing`, `camp-snare-yield` | Test borrowing around the loss threshold. Capture sight alignment and impact halfway through aiming and while swinging. Time reload at varying speeds. Leave full snares overnight and check aging and theft. |
| [Animal behavior](../tests/fixtures/parity/field.psv) | `herd-fence-squeeze`, `herd-wait-for-ranger`, `herd-play`, `herd-sentinel`, `herd-carcass-rank` | Follow named animals for days in Showcase Park. Compare actual decisions as well as poses, recovery at water, social interactions, sight lines, turns, swimming, collapse and steep banks. A state label alone is insufficient. |
| [Interface and saves](../tests/fixtures/parity/interface.psv) | `save-export`, `save-label`, `input-prompts`, `map-views`, `menu-water`, `menu-effects`, `hud-stats` | Compare a round trip between devices, punctuation and duplicate labels, remapped controls, all map layers and access to independent graphics settings. Keep whole dollars, the rating trend and left-aligned actionable alerts. |
| [Guests and advisers](../tests/fixtures/parity/operations.psv) | `guest-bus-estimate`, `guest-cutoff`, `ask-rebindings`, `ask-food-stand`, `adviser-eggs`, `story-journal-limit` | Follow one family through a full shuttle and closing. Rebind keys before asking Dave, order from the outdoor counter, hold hatchlings for Paula and exceed 256 journal entries. Check spoken answers too. |
| [Pictures and sound](../tests/fixtures/parity/world.psv) | `art-ocean-rim`, `art-passage`, `art-lightning`, `art-tree-wind`, `person-indoor`, `sound-drone` | Repeat the reported waterline, walk through a tunnel, capture a strike and its sound, watch crowns in changing weather, measure steps per meter at doors and listen to the mix in motion. Check close, cab and overview cameras. |
| [Platforms and timing](../tests/fixtures/parity/platform.psv) | `host-browser`, `host-loaded`, `host-frames`, `host-year`, `clock-workers` | Repeat packaged sessions, compare a year with a restart, and vary worker count. Match actual views, sizes, devices and workloads. Include High and Ultra on dellpc. Check [the earlier web findings](handoffs/items/item-119.json) on current packages. |

The 13 unlocated probes cover separate graphics effects control, trackpad gestures, low-frame-rate advice, visible litter, ambient bird flocks, mud on the player, dinosaur wallowing, morning basking, dusk calls, stepping clear for treatment, overflowing-bin warnings, Dave’s arithmetic and the survival danger probe. The last is a development tool. Evaluate warning behavior against the current player-attention policy.

## What the index accounts for

- All **249** files under `scripts/` ending in `.gd` at the reference. All 66 dedicated test files retain their [primary workflow](../tests/fixtures/parity.json). The other 183 have feature links, including helpers, the 41 methods in `guest_tests.gd` and the 24 test-related methods identified in `main.gd`. The [embedded assignments](../tests/fixtures/parity/embedded.txt) also include checks in the title, loader, people, player, audio, exercises and achievements.
- Both scenes, 30 shader and include files, 31 files under `native/src/`, the launcher, project and export configuration. Each has a direct feature link. The old experimental native spike and the parallel standalone tree under `engine/` are outside the shipping runtime. Links show file coverage, never branch coverage.
- The report lists 4,581 other top-level methods, 780 test and helper methods, and 2,587 candidate check or failure lines. It recognizes common assertion calls, failure lists and FAIL messages, with continued expressions where possible. These overlap, include helpers and may miss custom checks. The Zig index lists 729 named tests, 31 anonymous blocks, eight viewer entry points and 16 integration or browser scripts. Compiled, executed and equivalent tests are separate questions.
- All 233 normalized data rows agree with [the authored catalog](../data/source.json). These cover 12 species, 56 buildings, seven dig sites, 18 paleontology projects, 13 technologies, 12 objectives, 21 mode rules, 43 settings, 29 simulation constants, ten staff posts and 12 lifespan and body profiles. Other ecology and decision rules live in code.
- All 66 original binding IDs exist. Keyboard defaults and scopes agree on 64. Zoom adds a plus alias and browser descent omits Ctrl. The 14 additional Zig actions are indexed. The 30 achievement IDs and titles match. Actual inputs, mouse alternatives, award triggers and unlock persistence require play checks.
- The speech index agrees on all 1,122 entries. All 3,662 referenced recordings exist and have identical Git blobs. Across 4,518 asset paths excluding Godot import and UID sidecars, 4,376 blobs match, two text files changed (credits and the standalone README), and 140 paths occur only at the reference (139 engine-specific resources and a Godot ignore marker). A packed model, absent draw path, new mix or broken cue is invisible to a file hash.

## Where the old evidence stops

The [item-123 results](parity-recovery.md#results-of-the-three-batch-pass) describe bounded observations. The report's Journeys rows read that handoff's route table from the pinned revision, so they do not change when the docs do. The [runner map](../tests/fixtures/parity/commands.txt) covers 129 regular entries plus the conditional rotating seed. [Log digests](../tests/fixtures/parity/item-123.sha256) were checked against 115 archived originals. **15 runner entries lacked a corresponding log in that archive.** Some invoke packaging, shell or deterministic comparisons. This is not a count of failed tests.

- Map and migration checks include `maptest` and `migratetest`.
- Clock, threads and presets include `tickrates`, `tickreserve`, `tickrest`, `tickguests`, `threadguests`, `threadreserve`, `presetpark`, `presetreserve` and `seedcheck`.
- Tool and host checks include `engine`, `refuse`, `rigtest` and `playgputest`.

Use the [runner](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/tools/test/run_all.sh#L293) to interpret special entries. Compare the player outcome in each engine using the [paired procedure](parity-recovery.md#how-to-run-a-comparison). Save setup, versions, inputs, elapsed time, actual outcomes, evidence and observer per case. A case can have multiple species, modes or device rows. Keep every unobserved variation open. Neither a green unit suite nor the inventory tool grades gameplay.

## Maintaining the inventory

```sh
python3 -B tools/standalone/parity_inventory.py --drift
python3 -B tools/standalone/parity.py
python3 -B -m unittest discover -s tools/standalone -p 'test_*.py'
python3 -B data/export.py --check
```

The [generator](../tools/standalone/parity_inventory.py) validates IDs, classifications, route ownership, addresses at both revisions, test assignments and unlinked reference files. The [tests](../tools/standalone/test_parity_inventory.py) check the observed counts and deliberately perturb data, commands and feature links. The optional drift check compares tracked game and selected host paths with the [snapshot](../tests/fixtures/parity/revision.txt). Review new untracked content separately. To advance the snapshot, inspect the diff and update line links and affected classifications before changing the pin. Repeat the source checks and replay changed cases. Keep old evidence attached to the build that produced it.
