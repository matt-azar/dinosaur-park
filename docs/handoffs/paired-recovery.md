# Paired recovery (item-123)
Status: done

## Done
Compared Dinosaur Park v0.4.0-beta.1+gd6dbe10a with the playable Godot 0.3.1 reference at 0ac406c5. Built the recovery preview from Dinosaur Park v0.4.0-beta.1+gef196e7f. The launcher and clean source change is b0c50133. See the [recovery plan and optional tools](../parity-recovery.md), [changes for players](../engine-changes.md) and [case inventory](../../tests/fixtures/parity.json).

All three batches have fixes and recorded observations. These are bounded comparisons. The records keep the twelve complete journeys open where evidence is partial.

| Route | Revision and result | Remaining comparison |
| --- | --- | --- |
| save-return | 00c95016 restores cards, dates, duplicate names, backup and export actions, with same-profile title recovery. | Export to a second device and compare backups after concurrent saves. File slugs alone cannot reconstruct original punctuation and case. |
| construct | 91f9e952 and b13398d7 restore partial path and road work, quoted costs and dry brush edits around people, dinosaurs, livestock and foundations. Nine quote samples agreed. | Repeat around each structure, cliff and occupied shoreline. |
| drive-ride | 6386c3c8 corrects stops, safari exits, springs, chase clearance and instruments. Rendered forward, turned and chase fixtures for eight drivers and two riders. | Compare hands-on braking, engine transitions and controller timing in every role. |
| hunt-survive | 881a4915 accepts reload during bolt cycling. Both engines reached five loaded and nine spare in three seconds. Checked axe reach and mission-specific feedback. | Compare the full foray, injuries and the return to the park with real sound. |
| win-retry | 881a4915 completes an upstroke on a brief tap. The flipper rises in about 33 ms. | Review every mission retry, controls and scores after restart. |
| herd | 81110477 alters fence approach, turning room, attack sweep and retreat. 1c735e71 restores pivot steps, targeting, grazing and swimming. Check the fall and stance tests on the twelve meshes. | Watch more fence layouts through extended escapes. Inspect transitions and contact on steep slopes. |
| camera-hud | d8914891 restores orbit direction and ground-plane drag. c07ea230 shows whole dollars, e60847d1 moves actionable alerts left, 7816d261 restores the original opening and Riff credit and steadies tabs. 5061f2c3 applies the requested view before the first captured brush quote. 3aba6ec8 fixes Finances trapping the guest and staff panels. | Compare all menus at atypical scales and on touch. |
| living-paleoart | 66559407 and 0c52ee81 add rooted forks, folded sprays, nearby leaf cutouts in both lighting passes and closer distant contours. ef196e7f keeps the individual leaf marks in the camera pass and groups them into sprays for filtered shadows. | Compare the wooded bank, wind, foam and household audio hardware in several weather conditions. |
| open-operate | acdccbf3 restores age, attraction, souvenir and marketing decisions. | Track individual families from entry to exit on matching schedules. |
| staff-emergency | acdccbf3 and e60847d1 adjust service coverage, dispatch and which warnings interrupt play. a89ce448 names the selected guest or employee, preserves the separate vehicle control and leaves story names intact. | Repeat blocked and simultaneous calls with matched staff and wages. |
| research-story | 048f1b23 restores study prerequisites, amber and lab feedback and practical advice. | Compare every voiced branch, early unlock and full story sequence. |
| soak-platform | 9cf4ac1b reduces repeated route searches and distant pose work. 31ffeb1d adds opt-in staged geometry ordering and CPU trace export. c2e4f4f9 includes the opening art and optional layout source in clean exports. | Repeat graphics timing on other targets. No release or other-device run was made. |

## Measured
- On dellpc, five alternating showcase pairs of 2,000 ticks after warm-up gave a median CPU p95 of 2.676 ms before reusing stop searches and 0.943 ms after. Both produced the same save digest. Godot measured 12.659 ms in the analogous headless run. The engines do different work. These times exclude rendering.
- In 18 tight-pen trials of 2,000 ticks apiece, blocked approaches dropped from 44 to 19. Longest active wait near the fence fell from 142 to 97 ticks. The showcase did not reproduce an indefinitely stuck animal. This probe targets corner turns and cannot establish every pen is safe.
- Across all eleven variants, 207 of 446 distant patches benefit from a different triangulation. Root mean square deviation over 1,724 samples fell from 0.401 to 0.300 m without more distant triangles. Ordinary close meshes have 6,746–7,024 triangles and giants 10,148–10,418.
- The staged model comparison preserved 1,023,661 oriented triangles. A simulated 16-entry vertex cache transformed 1,150,271 vertices instead of 1,814,636. The live samples include the model changes and conversation labels.
- On the GTX 1660 Ti at 932 × 1005 and 4× speed, the 1,000-guest park overview averaged 95.6 FPS on High and 80.0 FPS on Ultra. The previous preview measured 82.5 and 71.8. Walking the park gave 123.6 FPS on High and 98.8 FPS on Ultra. The 1,500-animal overview gave 60.0 FPS on High and 47.9 FPS on Ultra, previously 58.8 and 42.5. Across all eight current 12-second samples, 0 frames took over 33 ms and 0 ticks were dropped. Timing varies with concurrent development.
- The previous reserve walk averaged 146.2 FPS on High and 125.4 on Ultra. With the detailed leaf shadow at a89ce448 it fell to 109.0 and 82.3. The final walk measured 122.6 FPS on High and 101.0 FPS on Ultra. A separate Ultra comparison gave 125.7 before, 121.9 after changing the trees and 83.4 with the individual leaf shadows. Use the same camera, save, four workers, four seconds of warm-up and twelve measured seconds. See [measure.py](../../tools/standalone/measure.py).
- At 1568 × 1024, the paused Ultra broadleaf view went from 7.6 to 9.0 ms and the close cycad from 11.1 to 14.2 ms. The wide park view went from 15.1 to 14.3 ms. Each average includes 32 draws with GPU synchronization after warm-up.
- For 1,048,576 branch positions at 79 distances the RMS gap fraction difference between visible leaves and simplified shadows was 0.154 percentage points. The worst was 0.386 at 23.5 m. This preserves aggregate light. The positions of individual pinholes differ, with 69% sample agreement close to the camera.

## Choices made
Keep the extended zoom range and the original wheel ratios. Keep dry-ground edits under occupants while protecting unsafe flooding, foundations, island edges and route access. Preserve routine incidents in history. Saves containing handled incidents use the high bit of the detail length and will be rejected by earlier Zig builds. Existing saves load in this version. Use a separate preview profile. The optional development libraries are used only on the build or analysis host.

The launcher and starter generator use ReleaseSafe by default. Both `dinopark --release-fast` and `./play --release-fast` pass the mode to Zig. A separate ReleaseFast install prefix avoids replacing the executable of a concurrent default launch. The packaged Linux viewer and timing study use ReleaseFast. Web uses ReleaseSmall.

## Workarounds

The installed `dinopark` command links to the personal checkout. Verify via the same symlink layout pointing at an isolated clone. Leave the personal checkout and command untouched.

During the earlier 3aba6ec8 build two Ultra tree captures stopped on the second angle with `PausedPoseChanged`. Comparing raw framebuffer downloads in the packaged viewer found red 77 vs 76 at (732, 25), with the other 3,686,399 channels identical and matching simulation digests. The debug tree run, the reverse-order packaged run of all 44 views, the two-angle instrumented LLVM build and the repeated 100-frame walk passed strict pixel equality. Keep that check intact. The source of the one-unit change remains unconfirmed. On ef196e7f, all 44 views passed exact paused repeats in both orders. Comparing the two orders, six pixels across the 44 pairs differed by one level in a single color channel. One early walk repeat differed at frame five. Both complete 100-frame retries passed, one with raw readback logging and one without it.

## Tests
- Godot 4.7 with the shipping native code, isolated reference and profiles. 115 selected invocations passed. Recovered the missing archived test fixtures for the native showcase and reran it. The 66 script inventory and the command count measure different things.
- Portable suite, headless scenarios, 34 SDL checks, real GLB bakes and 24 days including reload during storm repair. The latter ended with 204 admissions, seven treatments and 43 repairs. Uninterrupted play matched the restart. The previous build had 213 admissions with the old visitor choices.
- First clean-source check caught the missing boot art and optional Clay generator. A second clean export verified every source hash and reproduced all four HUD artifacts plus the tab layout outside Git.
- Independent review passed 103 targeted tests for the earlier changes and 54 checks at a89ce448, including named guests and crew, remapped controls, relief workers, story characters and stale handles. Three one-worker runs matched restarts switching from four to eight workers over 2,117 ticks each. All 457 events and three saves matched byte for byte. Timing checks covered 30, 60 and 144 Hz and 1×, 2× and 4×. The reviewer also verified both shader pairs in Vulkan and GLSL ES after the shared leaf shadow change.
- Reproduce the portable and integration checks with `zig build test` and `tests/run_all.sh -q`. Both Debug and ReleaseSafe passed 609 tests. The headless scenarios passed.
- The Linux archive passed `tools/desktop.sh check` and the web archive passed `tools/web.sh check` with `--play` in an isolated browser. The combined Linux checks across the launcher and package revisions use `--ui-test`, `--title-test`, `--play-test`, `--challenge-test` and `--window-test` plus the edit, construction, economy, visitors and operations scripts with `--viewer`. All passed, including the earlier failures visiting Finances.
- Run `tests/launcher.sh` and `python3 -B tools/standalone/test_release.py`. The fresh export from `tools/standalone.sh source` included the executable launcher and tests. All 4,764 exported source digests matched. Independent review at b0c50133 repeated the launcher checks, flags, export filters and syntax.
- Real ReleaseFast launches ran the title checks with `./play --release-fast --title-test` and the 52-step UI sequence with `dinopark --ui-test` and a trailing `--release-fast`. After the final shadow change the isolated `dinopark --release-fast --title-test` also passed. The final Linux package repeated UI, play and challenge checks. The browser repeated save and reload.
- Independent integrated review at ef196e7f verified the linked Vulkan and GLSL ES shader pairs, equivalent optimized camera code, and the coverage comparison. The shadow module went from 13,652 to 8,848 bytes.

## Evidence
The local Recovery preview contains the route records in Checks, paired views in Views and measurements in Performance. The agent workspace holds disposable reference copies and detailed test outputs under the item-123 capture directory. Keep all of those outside Git. The report on the twelve partial journeys exits with status 1 by design.

## Left
The table above records the remaining comparisons for all twelve routes. Prioritize the cost of the close canopy on wooded walks, reserve overview on Ultra, the strict paused capture, matched listening, and long enclosure trials. Browser play was checked in desktop Chromium. Other hardware, operating systems and touch controls remain unverified. No release was published.
