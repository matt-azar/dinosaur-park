# Recovering Dinosaur Park after the engine change

Use **Godot 0.3.1 as the playable specification**. The job is to recover what a player can do, what happens next, and how it looks, feels and sounds. The [feature list](engine-parity.md) tells us where a capability exists. It cannot tell us whether a driver sees through the windshield, a mission plays the wrong alert, or a park keeps its name on the next visit. Check those at the moment a player would notice.

## What runs today

The [new inventory](parity-inventory.md) expands the twelve workflows into 647 source-linked checks. It covers the full reference script list, scenes, shaders, native code, menus, assets and runner entries. Use its searchable report to select checks and export a blank evidence sheet. The prior comparisons below remain historical observations.

- The [workflow manifest](../tests/fixtures/parity.json) assigns each of the 66 `scripts/**/*_test.gd` files in the reference to one of 12 player workflows. Each entry gives actions, observations, source paths in both games and the test names. The [comparison tool](../tools/standalone/parity.py) checks those assignments, writes blank records, summarizes filled ones and exports seven paired views. It does **not** run both games or grade the pictures.
- The first field check (item-122) and the three-batch follow-up (item-123) on 0.4.0-beta.1 compared a real 0.3.1 showcase with standalone views, audio measurements, vehicle fixtures and packaged play. Their results and the remaining comparisons for each route are below. The twelve journeys still have open observations.
- There are 249 GDScript files under `scripts/` at the reference. Test file counts omit checks inside `scripts/main.gd`, actions in `tools/test/run_all.sh`, scenes, resources, hardware behavior and interactions Godot never tested. A test can check an entire day yet miss a single wrong click. Keep finding cases outside this list.

## Results of the three-batch pass

Item-123 compared Dinosaur Park v0.4.0-beta.1 with Godot 0.3.1 at `0ac406c5`. Use the case records to tell a matched observation from a whole journey. A count of passing tests measures only the assertions they exercise.

| Route | Restored | Still to compare |
| --- | --- | --- |
| save-return | Cards, dates, duplicate names, backup and export actions, same-profile title recovery (`00c95016`). Save as overwrite with its own confirmation and a verified backup (`7472c257`). | Export to a second device and compare backups after concurrent saves. File names alone cannot restore a title's punctuation and case. |
| construct | Partial path and road work, quoted costs and dry brush edits around people, animals and foundations (`91f9e952`, `b13398d7`). The view stays put while editing (`dc1018a2`). | Repeat around each structure, cliff and occupied shoreline. |
| drive-ride | Stops, safari exits, springs, chase clearance and instruments (`6386c3c8`). Steering, gates, garage headings and sight lines (item-122). | Hands-on braking, engine transitions and controller timing in every role. |
| hunt-survive | Reload during bolt cycling, axe reach, mission feedback (`881a4915`). Separate chase view, eye level and sighted aim (`c7887e14`). Ammunition timer under the slot without instruction strips (`335b69ce`). | The full foray, injuries and the return to the park with real sound. |
| win-retry | A brief tap completes a flipper stroke (`881a4915`). | Every mission retry, its controls and scores after restart. |
| herd | Fence approach, turning room, attack sweep and retreat (`81110477`), pivot steps, targeting, grazing and swimming (`1c735e71`), shore exits (`8a45ef6b`, `eac98a89`). | More fence layouts through long escapes. Transitions and contact on steep slopes. |
| camera-hud | Orbit direction and ground drag (`d8914891`), whole dollars (`c07ea230`), actionable alerts on the left (`e60847d1`), the opening and credits (`7816d261`), Finances no longer traps the guest and staff panels (`3aba6ec8`), the rating trend in one Feedback button (`ed930f31`). | All menus at unusual scales and on touch. |
| living-paleoart | Rooted forks, folded sprays, leaf cutouts in both lighting passes and closer distant contours (`66559407`, `0c52ee81`, `ef196e7f`). Eye-level foliage, painted land, bank colors and water (`2fc30c77`). Opaque water past the grid edge (`d9f14607`). | The wooded bank, wind, foam and audio on real hardware in several weathers. |
| open-operate | Age, attraction, souvenir and marketing decisions (`acdccbf3`). | Follow single families from entry to exit on matched schedules. |
| staff-emergency | Coverage, dispatch and which warnings interrupt play (`acdccbf3`, `e60847d1`), named guests and crew (`a89ce448`), curbside service (item-136), emergency deadlines (`2999e17a`, `714f84fb`). | Blocked and simultaneous calls with matched staff and wages. |
| research-story | Study prerequisites, amber and lab feedback and practical advice (`048f1b23`). | Every voiced branch, early unlock and the full story. |
| soak-platform | Fewer repeated route searches and distant pose work (`9cf4ac1b`), opt-in geometry ordering and CPU trace export (`31ffeb1d`), clean exports with the opening art (`c2e4f4f9`). | Graphics timing on other targets and devices. No release was made. |

Figures from that pass, for comparison on the same hardware (dellpc, GTX 1660 Ti, 932 × 1005, four workers, 4× clock, four seconds warm-up, twelve measured seconds, [measure.py](../tools/standalone/measure.py)):

- Reusing stop searches cut the median CPU p95 of five alternating 2,000-tick Showcase pairs from 2.676 to 0.943 ms with the same save digest.
- At `ef196e7f` the 1,000-guest park overview averaged 95.6 fps on High and 80.0 on Ultra, the park walk 123.6 and 98.8, the 1,500-animal reserve overview 60.0 and 47.9, the reserve walk 122.6 and 101.0. No frame took over 33 ms and no tick was dropped. The reserve overview is still the scene furthest below 60 fps.
- In 18 tight-pen trials blocked approaches fell from 44 to 19. The longest wait near a fence fell from 142 to 97 ticks.
- Item-122's audio pass lowered the strongest steady 25–400 Hz tone by 11.4 dB on the Showcase street and 9.4 dB overhead, and idle landing motors went from six to zero.

Strict paused-frame equality is kept as a check. Once at `3aba6ec8` two Ultra tree captures differed by one red level in one pixel with matching simulation digests, and the cause was not confirmed. Later repeats passed.

### Interface and development tools

Run `dinopark-view --release-fast` or `./view --release-fast` for an optimized development session. To time a saved park, use `./view --release-fast --benchmark park.save --quality high` and record the actual window size. The launcher builds its ReleaseFast viewer and starter generator under a separate prefix. Ordinary launches still use ReleaseSafe with runtime checks. Both modes use the same profile unless you set `PARK_PROFILE`. Desktop packages already use ReleaseFast. A separate ReleaseFast install prefix keeps a concurrent default launch running, and the browser build uses ReleaseSmall. `tools/view.sh` prints the development console (graphics, park, event and timing lines) by default. Set `PARK_CONSOLE=0` to turn it off.

- The desktop and browser now run [Clay](../src/ui/clay.zig) when laying out controls. [The C adapter](../src/ui/clay/layout.c) uses the vendored [Clay 0.14 header](../src/ui/clay/clay.h). The same logical rectangles drive painting and hit testing. Check with `zig build test` and exercise menu resizing, map picking and the office monitor.
- Set `PARK_MESHOPT_SRC` to the `src` directory in [meshoptimizer](https://github.com/zeux/meshoptimizer/tree/67a14bf4845963b35b67f857234ab3baf62260d9) when running `tools/models.sh` or `tools/view.sh`. The [packer](../tools/standalone/art/meshopt.py) checks three source hashes and uses a host C++ compiler. It reorders eligible opaque triangles in staged copies. The authored files, alpha surfaces and rigs stay unchanged.
- Add `--tracy /path/to/tracy-import-chrome` to [measure.py](../tools/standalone/measure.py) to convert completed frame CSVs into [Tracy](https://github.com/wolfpld/tracy/tree/2388205c734a67141f124e3c68e8f0eb5793432e) captures. Interpret these as elapsed CPU intervals with scene counters. GPU execution and individual worker stacks are outside the capture.

Clay ships with the viewer and its [zlib notice](../src/ui/clay/LICENSE). The optional meshoptimizer and Tracy tools run on the development host. Keep their MIT and BSD 3-Clause notices with local copies.

## First three batches

| Order | Work to deliver | Evidence to keep |
|---|---|---|
| 1 · Establish two repeatable comparisons | Take a new game through **save-return** and **construct** on both engines. Include canceled actions, name collisions, partial overlaps, damage to a disposable latest save and restart. Extract individual assertions from the reference tests and add the omitted manual steps. | A naming and recovery table, a price and access trace for each edit, images of every rejection and a failing Zig test for each reproducible discrepancy. Use these as templates for the other routes. |
| 2 · Restore control and feedback | Split **drive-ride**, **hunt-survive** and **win-retry** among owners. In parallel have an art reviewer walk the same paths and record **herd**, **camera-hud** and **living-paleoart**. Start with live boarding, braking and combat. Check every seat and playable role before closing the group. | Timed input traces, front and side clips, scene sound, labeled stills, outcomes after retry. Review changes at real speed before using slow motion to diagnose them. |
| 3 · Recover the whole park | Follow one family, one employee, one research job and one animal across **open-operate**, **staff-emergency** and **research-story**. Run **soak-platform** throughout development and repeat the full journey in installed packages. | A day ledger, dispatch and service times, dialog and voice comparisons, interrupted saves, a full year and performance reports by device. Investigate the first divergence before retuning the economy. |

The priorities below order the first sweep. Immediately promote save loss, crashes, blocked progression, inaccessible controls and any widespread visual or audio failure, wherever found. Record small mismatches in the same pass. Give each confirmed issue a reproduction and owner in the [assignment system](handoffs/assignments.md). Combine fixes that share a root cause. One owner integrates each shared system, another person or agent replays the original failure on the exact fix.

## How to run a comparison

Use a full clone with `shipping/godot` available. Pin Godot 0.3.1 to `0ac406c5bd0d88c787d1358f7cb7009fa8d166b1`. Keep it in a separate checkout. Use [isolated profiles](testing-flags.md) for each game and a fresh output directory per build. Record build and asset versions, operating system, GPU, actual resolution, quality, audio levels, bindings, save or seed, clock and camera. Preserve a clean starting copy. Recreate equivalent parks in the two formats when necessary.

```bash
python3 -B tools/standalone/parity.py
python3 -B tools/standalone/parity.py --route save-return --route construct
run=$(mktemp -d)
python3 -B tools/standalone/parity.py --start "$run/checks"
python3 -B tools/standalone/parity.py --views "$run/views"
```

1. **Find the expected behavior.** Read the relevant 0.3.1 code and play the action. Break each test into player-observable assertions. Cross-check the old input map, menu entries, contextual prompts, settings, catalog, animation events and sound triggers. Walk the menus and try the negative cases even when there is no matching test. Add uncovered cases to the route. Use old documents as leads.
2. **Capture both runs.** Repeat the intent through the normal UI. Record the actual keys and elapsed times for each engine. Stop just before the action, on feedback, after settlement and after restart. Save logs, images, short clips and sound under the route’s `godot/` and `zig/` folders. For each observation put the evidence paths and actual outcomes in `record.json`. Keep one case table for routes with multiple seats, modes or species. A missing case keeps the route open.
3. **Triage the first difference.** Check defaults and fixture drift first. Distinguish missing behavior, incorrect state, timing, presentation and intentional changes. Supply the shortest reproduction, severity, affected modes, expected and actual results, and links to evidence. Record a deliberate improvement and its benefit in [engine changes](engine-changes.md). A lost feature stays open until restored or explicitly approved for removal.
4. **Prove the fix.** Reproduce the failure on the earlier build. Add a focused assertion or repeatable capture, fix the shared implementation, then replay from the same starting point. Test an adjacent case and a mode that should stay unchanged. For example, hear the correct mission impact **and** confirm the park still warns of a death. Have an independent reviewer compare the two runs for consequential changes.
5. **Report the result.** Fill in setup and observer. Set `verdict` to `matched`, `intentional`, `regressed`, `blocked` or leave `unverified`. Link the issue or decision in `issue`. Preserve old records. Run the report at the commit tested. It returns a nonzero status for open, stale or incomplete routes. It checks the record structure. Reviewers check the evidence itself.

```bash
python3 -B tools/standalone/parity.py --report "$run/checks" --route save-return
python3 -B tools/standalone/parity.py --report "$run/checks"
```

## First checks against the shipping build

Six original headless checks passed during the pilot. Repeat each with a fresh data directory using `godot --headless --path "$GODOT_PROJECT" --` followed by the flags below. The right column is the next paired observation. A PASS line from either suite alone leaves that observation open.

| 0.3.1 arguments | What to reproduce on the standalone build |
|---|---|
| `--demo --slottest` | The shipping log showed “My park”, “Slot Test: Alpha!”, “Slot Test: Alpha! 2” and “My park 2”. Check the same sequence in the player menu, including after an overwrite. The [slot tests](../src/saves/slots.zig) cover the first unused number. |
| `--demo --asweb --cells=128 --slottest` | Export in the browser, reopen on desktop and verify a large island is refused in the browser with the reason visible. |
| `--cells=128 --savedroptest` | Check that edible remains, read advice, the previous escape report and the owner’s first step survive a reload. |
| `--demo --brushtest` | With the same cursor position check normal wheel, Ctrl+wheel, path width, rock size and returning to zoom. |
| `--demo --treetest` | Recheck planting, cost, slope rejection, brush edge and all three giant silhouettes at close range. |
| `--reserve --speed=4 --rifletest` | Follow a noisy shot through herd response, injury and foraging. Then compare thirst, fresh and salt water, death and return to the park. |

Run `zig build test` for the portable suite, which now includes the [scenario tests](../src/game/missions/scenario_test.zig). On a Linux viewer checkout run [tools/standalone/art/sound.sh](../tools/standalone/art/sound.sh) to exercise the SDL dummy device and the real cues. Check `--title-test`, `--play-test` and `--challenge-test` on the extracted Linux build. These cover play paths that can succeed even with the wrong sounds or camera. Keep those observations separate.

## What to compare

| Workflow | First observations |
|---|---|
| P0 · save-return | Verify default, duplicate, quick and automatic names, export, import, Continue, recovery selection and ownership of each visit. Confirm two parks survive. |
| P0 · construct | Check preview against built footprint, price, refund, undo, blocked reasons, connection, slope, fence and gate. Plant all giant variants with one brush. |
| P0 · drive-ride | Compare time to speed, turning radius, braking, reverse, gates, slopes, wheel contact, engine transitions and exits at pause, 1×, 2× and 4×. Look around as passenger and driver. |
| P0 · hunt-survive | Compare the reticle to impacts, iron sights, reload, reserve count, axe reach, obstruction, chopping, injury and kill cues. Include survival and a human mission. |
| P0 · win-retry | Fail, retry and finish each mission (the exercises were removed on 2026-12-20). Compare objectives, supplies, restrictions, scoring, records and return to the prior park. |
| P1 · herd | Review each rig through turns, acceleration, feeding, sleep, combat and collapse on a bank. Check weight, knee and elbow direction, sliding, support and stillness. Include juveniles, livestock and airborne or swimming movement. |
| P1 · camera-hud | Try follow, map drag, top view, zoom, custom keys, narrow windows, stacked notices, whole dollar amounts across the million mark, tooltip and keyboard focus. |
| P1 · living-paleoart | Inspect silhouettes, painted surfaces, distant tree coverage, transitions, shore depth and reflections at foot, cab and map height. Include water in motion, rain, interiors, sunset and night. Listen for sustained tones and buried cues. |
| P1 · open-operate | Track starting prices, a family ticket, queues, purchases, ads, loans, closing and daily reconciliation. Separate cash receipts from forecasts. |
| P1 · staff-emergency | Change shifts, cut a route, breach a fence and summon help. Observe access, dispatch, warnings, calls, costs, casualties and resumption. |
| P1 · research-story | Follow excavation through hatching. Visit the office and revisit both advisers and a story character. Compare identity, subtitles, voice, journal and persistence. |
| P2 · soak-platform | Save midway through a busy season. Vary workers, replay and exchange supported saves. Test installed desktop and browser packages, input, memory, audio and recovery. |

## Reusable evidence and acceptance

**Mechanics.** Start with a trace of action, elapsed time, visible response, cost, state change, sound and persistence. Compare exact rules, labels, inventories and money where the inputs agree. For continuous movement, measure repeatability in 0.3.1 first. Agree on tolerances from those runs before grading the new build. For randomized outcomes run several recorded seeds, compare ranges and investigate outliers. A shared seed need not produce the same animals. Use hash equality within one engine to test replay, worker count and restart.

**Images and sound.** Run the following on the same GPU with the shared lock, using the imported 0.3.1 project, extracted standalone package and their own showcase parks. Set `GODOT_PROJECT` and `LINUX` to their absolute directories. The camera values in the manifest came from the Godot rig after terrain clearance. Use the `run` from above.

```bash
lock="$HOME/.cache/dinopark-agents/gpu.lock"
flock "$lock" godot --path "$GODOT_PROJECT" --resolution 1280x720 --audio-driver Dummy \
  -- --showcase --nohud --mute --shots="$run/views/godot.json"
flock "$lock" "$LINUX/DinosaurPark.sh" --shot-list "$LINUX/showcase.save" \
  --views "$run/views/zig.json" --size 1280x720 --frames 1 --mute --output "$run/views/zig"
```

For the 0.5.0 Godot frontend, `tools/godot.sh --xvfb --shots DIR --views VIEWS.json` writes one picture per view. Use the pairs for qualitative review. Population, placement and shading differ. The avenue camera overlaps a guest in the standalone showcase. Keep that observation and add a clear walking pass. Never pass a blocked view on the strength of another angle. Recheck the differences during a moving pan and at normal play speed. Capture audio separately at identical mixer settings for at least 16 seconds per scene. Listen to transitions on speakers and headphones. Check sustained frequencies, peaks and event timing. A quiet mix can still play the wrong cue.

**Frame pacing.** On dellpc use the dedicated GPU, target 60 fps on High and measure Ultra at the same resolution. Test Low on mjapc when available, targeting 30 fps. Use [live routes](perf/standalone.md) at 4× in the 1,000-guest park and 1,500-animal reserve. Report walk and overview separately, including 1% lows, frames over 33 ms, dropped ticks, memory, loading and the busiest moment. Repeat apparent regressions on a quiet machine.

## Keeping recovered behavior

- **Each change** runs the focused regression and its neighboring case. Run the affected play routes, retain before and after evidence, and check saves or replay whenever state changes. Extend the existing [Zig checks](testing-flags.md) with small repeatable cases. Keep large recordings outside Git.
- **Each integrated build** runs the inventory check in a full clone, Zig tests, headless scenarios and packaged title, park and challenge checks. Rotate one deeper comparison and an exploratory play session through the remaining areas. Record new, fixed, reopened, blocked and unverified cases separately. These are proposed checks for the team. The comparison tool does not schedule them.
- **Each release candidate** needs the complete reviewed route set on that build, disposition of all known differences, and the [existing platform and release checks](standalone-roadmap.md). Show open gaps by platform and owner. No unchecked route counts as recovered. Keep the pinned reference available after release.
