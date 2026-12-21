# Paired comparisons (item-142)
Status: open

## Resume here after the credit reset

Paused at Matt's request on December 18. Last gameplay checkpoint `c0bb8cd2` is on `origin/dev`. No worker is expected to keep running. The user wants the entire 647-case audit, fixes as they surface, delegation where available and all twelve end-to-end comparisons. Push tested stages regularly.

1. Resume in the isolated `~/Projects/dinosaur-park-codex-parity` clone. Fetch dev, run `tools/agents/work.py recover item-142` and review current assignments before rebasing. Use `work.py reopen item-142 --next "..."` after the reset, then claim only nonoverlapping paths for the next batch. The former scope is in `git show c0bb8cd2:docs/handoffs/items/item-142.json`. The pause releases those paths. Leave Matt's checkout and personal saves alone.
2. On dellpc, source `~/.cache/dinopark-agents/shots/item-142/env` in a shell for the isolated profile. Below, `$D` is that item-142 directory. `$R` is the imported Godot 4.7 reference at `0ac406c5`. Use Zig 0.17.1. Rebuild from current dev. The saved ReleaseFast viewer `$D/fast51` predates the last changes. Serialize graphics with `flock "$GPU"` and heavy builds with `flock "$D/build.lock"`. Keep performance measurements separate from other load.
3. Run `python3 -B tools/comparison/ledger.py --list-open`. The frozen definitions live in `tests/fixtures/parity/*.psv`, the observations in `tests/fixtures/comparison/*.psv`, and the play procedures in `tests/fixtures/parity.json`. Retain the original case IDs. After the later cloud continuation, 601 of 647 have observations, 416 resolved (205 matched, 181 fixed, 30 intentional), 180 partial, 1 regressed, 4 blocked and 46 unexamined. Initial leads are closed at 71/71. Save-return, drive-ride, hunt-survive, win-retry and research-story have complete case rows. All 12 final paired records still need sign-off.

### Remaining work by route

| Route | Outstanding | First work on resumption |
| --- | ---: | --- |
| construct | 8 unseen, 36 partial | Finish viewer controls, remap, cancel, measure, flatten refresh, oblique bridges, dome links and remaining quote cases. Headless prices, locks, foundation and the restored tour hint are recorded. |
| herd | 21 partial, 1 regressed | The 0.3.1 thirst and patrol restore cut the Zig grazer explosion. Seeds 718 and 12345 still end far above Godot. Late hunting collapse remains. |
| staff-emergency | 15 partial | Travel, premature handback and cart or buggy aid matched on the headless pairs. Cleaners still resume patrol at once. Treat radius, mixed fence quotes and occupied-gap repair still differ. |
| open-operate | 8 partial | The 36-second family itinerary matched receipts and two ratings. Nature adult stays 0.01 higher on Zig. Verify companions and re-entry after a paid sale, then close evidence gaps. |
| camera-hud | 42 partial | All 50 cases have observations. Home matches on a fresh park. Zoom keeps the item-123 range. Remaining cases need a paired view or a leftover control. |
| living-paleoart | 37 unseen, 46 partial | Headless room, tree, crowd and dummy-sound pairs stay partial. Visual and listen cases still need High and Ultra views. |
| soak-platform | 1 unseen, 12 partial, 4 blocked | Zig clock tests covered 30, 60 and 144 fps. Godot TICKTEST ran at 60 fps only. Windows, macOS, GPU frames and paired stills stay blocked. Subtick interpolation still needs a paired film. |

### Latest evidence and unverified work

- 8e0354e0 passed the 8,192-map sweep and six CLI integration suites. See construct.md and islands-current.csv. Future generated parks and reserves use the revised terrain. Existing saves and authored layouts are preserved.
- 5d90bf00 restores waiting companions on partial sales, including imported checkpoints. 21e9805b fixes guest names on 32-bit hosts. e30185d1 restores the live interior displays, consistent staff and family spacing. 0d3a0255 restores maternal feeding. c0bb8cd2 adds the reserve escape changes, construction bindings, and grove, family and interior probes.
- Run the viewer on each of `clinic`, `restaurant`, `lobby` in `$D/interior/pat8` with `--shot-list "$p/$c.save" --views "$p/$c.json" --output "$p/$c-views" --ticks 0 --quality high --size 1280x720 --threads 3`, where p is the pat8 directory and c is the basename. Use the current model pack. Compare against `$D/interior/rendered5` and `rendered-clinic`. Verify the employee stays the same from entry through tick 80 and companions wait outside. These final three galleries are pending.
- The eleven-model grove has a baseline at `$D/copsey/ground51` and two shader trials in `look1` and `look2`. Both trials still exposed some flat foliage sheets. Keep the shipped shader as the baseline. The second trial source is local in `$D/runs/foliage/src/viewer/shaders`. Compare with `$D/fixed/godot-exact` and `$D/compare43`. Regenerate the grove with `tools/comparison/grove.zig` and pipe its GROVE lines through `grove.py`.
- The 1,225-test full run was at 8e0354e0 with three other groups cached. Later runs covered 115 visitor checks, 56 transfers, 51 naming checks, 95 room checks and 77 final focused tests. Desktop and WASM compile checks passed. See `$D/logs/{tide52,companions53,transfer53,names53,interior53,pause-final,pause-native,pause-web}.log`. Rerun the full suite on the final integrated tree.
- Finish with `zig build test`, `tests/run_all.sh -q`, desktop and web checks and the full release build. On one clean pinned revision use `python3 tools/standalone/parity.py --start "$D/pinned"` with an unused directory. Complete each record from actual observations, then run `--report "$D/pinned"` at the same revision. Check `ledger.py --require-complete --require-resolved`, get independent review via the assignment workflow, and deliver the final report and CSV.

## Done

- Claimed in eaf844ca. Compare the game at Godot 0.3.1 (0ac406c5) to Dinosaur Park 0.4.0-beta.1 on dev. Keep the frozen 647-case [inventory](../parity-inventory.md) and the original 12 play procedures intact.
- Started with the 58 behavior differences and 13 missing features. The first four areas are construction, herd behavior, field play and research/story. Results for other cases remain open until observed.
- 75dda377 restores the fence endpoints, mixed sections, path crossings, circular bulldozing and turf, affordable tree sites and garage warnings. cc29b626 restores the first ten [herd behaviors](comparison/herd.md). 5f721535 restores field controls, catch records, adviser choices and the growing journal.
- The native build at 5f721535 caught two type errors in the axe draw path. 1011a36a corrects both. The ReleaseFast desktop build completed all three steps and the title test passed on the GTX 1660 Ti. This verifies the fix requested in failure-5f721535edfa0984-viewer.
- 7fb1dc0b grades bridge banks. 9679bd74 restores herd alertness and rivalry. e965a2bf and c470d634 address sleep, field health, the sight line and clipped camp meters. b870ad17 serves occupied rooms once on a move and puts the owner outside a demolished lot.
- The first opening playthrough failed on the second animal because a 30 by 22 bulldozer drag cleared a strip. e1c89a75 restores both dimensions and checks every cell. a04c7201 also exercises a real workshop purchase with an obstructed apron.
- Added an isolated reference scene runner. It substitutes the test entry point in a scratch project. The shipping gameplay methods remain unchanged.

- a9d7346a restores grass purchase order. 54dbe679 preserves the player's wording in slot titles. 0092012e restores the native desktop export dialog. bec4f989 also verifies the near-edge gate's cursor after the landing layout change in failure-b870ad17e50db000-landing.
- e34bd43a and e8caf642 address rivalries, hatching limits and hunting rushes. 2845554a, 1da7089e, 94d777a4, 1b46d861 and 7a36863f cover recovery, weapon handling, camp gates, exposure and rescue. ba2adacd and c97acdc9 cover research, adviser answers, history and awards.

- 0092012e and 54dbe679 restore the desktop picker and original slot labels. 14aad9ec and 05c734b2 restore seed editing, previews and the loading screen. f2597e0e restores all eleven grade prices. e67c319b and 740629b1 correct vehicle headings and cabins. d63fe2f5 checks shift handoffs and rescue deadlines. c7c3bd3e adds individual receipts, booking decisions, bus expectations and the arrival forecast.

- 87292ab7 restores separate water, surface and effects choices. 45712af6 and 39ed6a44 restore F3 detail, the sustained low-frame-rate hint and pinch input. d43f76cf adds the live timed input replay used for camera, walk and pointer comparisons.
- 0b54e3e4 accelerates staff clearance searches. Item-146 is separately qualifying maintenance performance. Item-145 completed skinned level-of-detail work and map checks independently. 5ba088be, 0b5ff79d, 740629b1, 0dc01fb7 and b3d4e996 cover staff shifts, rescue, vehicle interiors, helicopter flight, safe returns and dart targeting.

- 7b2de4d1, 6289f05e, dd6f6808 and c1d6b9f0 restore limited panic, timed hunting, starvation, safe exits and the shoreline ambush. 8adecf60 and 69be0989 cover loans, Jessica and paid operation.
- e92f7f18 restores downpours, wind, the flash on surfaces and mission flags. d37f87d8 adds distant birds and corrects the performance hint. a987c702 restores visible, cleanable litter. 9e750a44 and a1018eb9 cover balloon boarding, slope posture and nests.

- 956dc544 and a35917d8 correct storm presentation and overlapping finish flags. 36c21d1, f9b0f8bd, 21d2130 and 3bee989c cover garage returns, balloons, office games, nests on slopes and retry screens.
- 8a9fd81d, 7d7b3bc4, 627f49ad and 2b35b218 cover admission decisions, suspension and yielding, campaign advice and hidden awards. c5d9a7d0 restores the walk through the viewing tunnel. 615b2a32 corrects the pursuit reload delay and ae7b4b06 checks the complete emergency response and pterosaur wing clearance.

- e629cf5d preserves the knee or elbow bend when a steep slope compresses the limb. e4c15493 adds contact and wing checks to the art suite. e64807da smooths guard turns, improves body clearance and throws spray from the water or soil surface during a bath. b62a1f71 restores prey selection.
- 00d44a2a and b428c8a6 address the axe hitting through trunks, the cabin placement veto at a carcass and harvested meat on reload. 9cbb13ce and 662fae25 exercise remapped controls and compact displays. 6aeaffb0 restores planting on a hillside, scattering and the ruler readout.
- bedacb6f and 1565d149 restore adviser choices and shortcuts. efd29613 closes voices and pending thunder from the previous park on successful load. 77912590 and f3dca872 add a real mixer capture and paired construction evidence.

- 1ee75fa0 lifts third-person cameras over the garage, keeps the helicopter gun and the visible camera pointed together and exercises a repair call that outlasts a blocked entrance. The new checks passed in a 68-check native run.

- 4b3a5c53 closes the initial 71 potential regressions with 66 fixes and five intentional differences. This includes bank loans, braking, saved bus riders, protection for rescues in progress and brush safety beside water. Keep tracking the rest of the inventory separately.
- d09d2d5a restores visible dust on rolling animals. db99de7f keeps bathers clear of trees and corrects the cost of outings. 38480fc7, 725d8dc2 and 830d9d92 address close wall and garage views. 6597685a replays held flipper keys.
- d0e21eec and 80a00d5c restore sighting time, memory of nearby venues and personal reactions within a party. Older saves can omit the new sections. 1da450dc restores pilot aim, tranquilizer dose, emergency recall from livestock work and defense against weak hunters.
- 78c6742d shares the direction calculation between steering terms. b2eec58b records the field and vehicle journeys, including motion out of the garage.

- f1f0f8d8 and b7473125 address a pterosaur's falling pose and splitting livestock. 32301eb4 and aa11ce4b restore prey deliveries through two gates and guidance for disconnected gates and investigations. f7494d79 and 1a2c278e restore spontaneous contests, grazing watches, shelter and wallowing.
- 667b4997, 3b924c8e, 1e9da438, c6431052 and 17b0ac48 cover Continue fallback, exiting, imported and browser save headers, reserve night clocks, a 4× exercise autosave and resetting the listener on confirmation.
- d23f0a7d, a7a2273b and b0c1dc4f restore individual dialogue, building inspector space and welfare guidance by species and pen. 74e1802e and 48ee214b cover the title without models and native and portable sound adapters. ed6ebd1b stops stale dart sound. b07618b6 reduces the cost of moving truck avoidance. dce9737e adds the missing bridge surface detail. de9b18fd and 099e4573 preserve the observations and island survey.

- cd09f361 and bf53ccab cover storm response and sales alerts. bf23e928, 00d494ed and 8c81e79d cover road vehicle clearance and both ends of the vehicle journey. 42cfb49b makes driver and stop line numbers agree when a park has several depots.
- 055caad9 restores room for guest information and friend surnames. 7c0d17d5 protects browser demos. 107ff41a reconciles Dave with welfare, d5ab202f covers visitor reactions to pests and f8c13da5 covers balloon patience and revenue. 21b5f16c documents the 34 save and return checks.
- 00305ef8 keeps a darted pterosaur breathing and lets it take flight from the shore. 319bc7d1 and 5253e714 exercise fresh water and real openings. 10e5218d records the original software-rendered welcome. 4800f452 lets clinic patients turn, sit, lie down and stand up on discharge.

## Measured

- The complete 0.3.1 runner passed 130 of 130 checks in 28 minutes 47 seconds with rotating seed 142731. These results establish the original behavior only.
- The rebuilt opening game continued identically at tick 6315, reached 60.06% genome and released the second animal at tick 22606. The loan, campaign, gate, 11 trees, 2 giants and fenced $5,000 workshop passed their on-screen quotes. A separate native title visit passed HQ, sandbox, a reserve with 94 dinosaurs and 36 livestock and damaged-slot recovery. The new 1280 by 720 camp and inventory images both show 100 for full health and rest.
- Paired seven High views on the NVIDIA GTX 1660 Ti. A tiling compositor resized the original window, so a separate X11 parent held the original at 1280 by 720. Retain only the correct-size images as comparison evidence.
- 0.3.1 brush probes on 128 cells. Radius four reaches 69 cells. A $50 balance buys the first two of nine clear ordinary tree sites. Five fence panels crossing a path cost $300 with 400 HP on the middle edge. A footbridge instead leaves four panels costing $240. Five bank vertices at heights 1 through 5 become level at 3.
- Three isolated staged runs passed 55, 47 and 91 tests. An existing adviser test treated a path as an obstruction. The updated check includes a blocked building interior and a repairable path edge in the same quote.
- Focused Zig runs checked the two-tree prefix, clipped circles, path and bridge prices, guest path separation, broken fences and the dry-cell rules around people and stock. The reference has no animal veto on grading.

- 878/878 unit checks passed at bec4f989. The 52-step desktop interface script completed import and export. A separate Linux portal run in a fresh X11 display canceled the real SDL picker, opened it again and returned the chosen file in an isolated Documents folder.
- The first 21,600 Showcase ticks and a save resumed with three workers finished with the same digest. 562,268 grounded animal observations included 31,902 turns, 6,760 reversals, no stalls and no fence intrusion. The two-week reserve population exposed excess recruitment and later excess thirst. Comparison continues on the latter.
- The reference rescue helicopter took 437 ticks inbound and 284 outbound. The revised approach, missed pickup, second radio call and boarding passed with 87 checks. The paired research route matched 14 digs and 5 studies. The ten-reload route ended with $77,350, and 62 adviser responses were compared. A separate native build passed 61 checks on advisers and management.

- 0.3.1 and the new game generated identical 384-cell preview pixels for seed 142731. Original generation took 3828 ms with a longest frame interval of 1236 ms. Three ReleaseFast runs at a895be79 took 503–545 ms with 210–244 ms maximum intervals. Development loads were concurrent so use this as a stall check only. On a normal island the desktop title exercise covered both damaged saves, sandbox independence, reserve and park return.
- The 21,600-tick Showcase rerun after the ecology changes had 570,146 grounded observations and no stalls or fence intrusions. The three-worker digest began 1651dd6f069c. All 124 visitor, bus and survey tests passed at c7c3bd3e. Eight older drive scenes passed checkpoint verification with the new receipt reader. A maintenance save resumed through tick 1350 then round-tripped with digest aa96560c6536.

- Native windows with SDL 3.4 and the bundled 3.2.10 both passed a queued pinch in and out (20 to 10 to 20), loss of focus, safe release and resize. No physical touch screen was available. The input replay passed 60 native checks and a web type check. A live X11 park recorded F3, map pan, a foot transition, pointer release with Alt and a change to first person.
- Four busy staff route ticks, isolated from downstream changes to the park, took median 9.65, 4.82, 10.99 and 4.40 ms before optimization and 2.24, 1.17, 2.52 and 1.43 ms afterward in LLVM ReleaseFast. The same work was scheduled and the route hashes and simulation digest agreed. See the [staff notes](comparison/staff-emergency.md).

- The edited challenge, retry and victory flows ran twice across all eleven missions after correcting duplicate messages and clipped headings. The paid park ran twelve days with 68 resume points. Both field approaches to the bank, the balloon pilot and the ranger's route through the gate were checked in the native renderer.
- On a three-worker, 21,600-tick rerun and a one-tick restart the new herd digest was 93cf5bab84ec314d. No sustained holds or fence crossings were observed. The updated doorway return takes 915 ticks for the measured walk.
- On the controlled Showcase path, the same litter save restarted byte for byte. The visible packet count fell with 3.0, 1.8 and 0 units. The native seed-12345 island ran for 62 seconds with flocks, with an additional fixed-camera pair to isolate the Effects switch. Four lighting states across five angles exposed the flash on hardscape and foliage.

- Both tunnel probes found 34 stations, eight wet segments and a 49.312 m walk. Checked the entrance, corridor, stairs, rail and view back into the tunnel in the renderer. The original Zig route had shown open terrain. The pursuit rifle now waits 76 ticks between shots. The earlier 63-tick delay was too short.
- A truck met six visitors on the path. Measured over a metre of clearance and checked a detour and a genuine cutoff. All twenty wheel support checks were within 0.0001 m. After the shift change and two reloads, treatment, rider pickup, release, containment and fence repair finished without an expired order.
- Checked the original version’s Effects switch with the fixed camera, moving flocks, a garden fountain and a bathing Ankylosaurus. Compared the 30 visible pieces of litter on a path with a cleaned copy at tick 2600. All 100 native checks in the research and history rerun at 2b35b218 passed.

- The compressed Stegosaurus limb sweep had seven reversals before e629cf5d and none after. The expanded model checks passed 32/32. A fresh pack processed 307 models. The 21,600-tick Showcase rerun after e64807da observed 559,278 grounded animal samples with no sustained hold or fence entry. The worker comparisons agreed on 15402b6c8aa9.
- Passed 114 adviser checks, 127 construction and 50 ruler checks and 110 paired mission and herd checks. In the desktop mixer a park death played the alert at tick 1201. The patrol kill at tick 16 and reserve kill at tick 16 played the hit without the park alert. The patrol also played the objective cue. The restaurant recording included Peter’s greeting at tick 1209. A stale thunder cue used to survive a session change for 1.087 seconds. That reset is covered by the native and web checks.

- The [hardware comparison](comparison/frame-cost.md) records 48 runs and 51,531 measured frames on the GTX 1660 Ti. No simulation ticks dropped. The reserve overview averaged 60.10 FPS on High and 48.65 on Ultra at 932 by 1005. These are desktop measurements of three Zig revisions. They do not establish a comparison against Godot.
- The 21,600 tick steering replay retained digest 15402b6c8aa9 across worker counts. A 160 tick dense reserve run changed from 0.4905 to 0.4684 seconds while Showcase went from 1.3985 to 1.4332. Do not generalize a speedup across scenes.
- In Critics Week, unattended and paid runs respectively scored 3.220 (63 reviews) and 5.000 (30) against 1.897 (68) and 4.527 (32) originally. Both engines lose unattended and win paid. Preserve the numerical difference. The original still wins after the broken food venue is repaired.
- At 78c6742d the desktop replay raised and lowered each pinball flipper independently. All seven food stand hover readings matched the day 9 books, including the price marker on day 3 and the seven refusals on day 5. The short inspector needs a scroll before any bars appear at 1280 by 720.
- Passed 59 staff checks, 118 including growth and livestock, 236 including visitor, economy, herd, vehicle and crowd behavior. Eight parked vehicles and three drive-outs have captures. In two frames a fence still obscures the ranger jeep.

- In the falling pterosaur sweep the count of wrists below the ground dropped from 561 of 1,476 to zero. Sleeping bill clearance ranged from 6.8 to 10.1 cm. Livestock work left the 21,600 tick Showcase replay identical on one and three workers with zero held or penetrating positions in 557,108 grounded observations (digest 4046793f).
- The moving obstacle microbenchmark preserved 243,156 hits in a 1,500 by 512 workload. Time fell from 627 to 136 microseconds. This measures just that query. The 14-stage welfare comparison agreed within 0.0001. The reserve at tick 42,300 now reads day four at 04:00 through both desktop and imported saves.
- Checked a guest's name and captions on foot, food stand history at 960 × 600 and 1280 × 720, seven bridge views and the desktop credits copy action (553 bytes). Passed 62 sound checks, 58 on the portable adapter and 69 on native SDL, then 73 save and listener checks. The [island survey](comparison/construct.md) samples all four sizes with two consecutive seeds and one unrelated seed. Its independent flood agreed with every sea flag across all 24 maps.

- The complete Zig run on 319bc7d1 passed 1,205 checks with three other groups cached. The storm trace included 12 bolts, six damaging hits and six repairs. Watched the jeep clear both sides of the gate in 21 views over 48 ticks. Exercised line seven versus line two in a multi-depot park.
- Reproduced a bill submerged by 1.1 m at ticks 1,225 and 1,226. Followed the second dart, saved the sleeping animal and observed wake-up and departure across the bank after reload. Checked both clinic beds at 60 Hz for an adult and a child. Compiled the person shader for desktop and web.

## Choices made

Preserve intentional changes requested by Matt. In particular the dinosaur follows the changed surface. Keep the full batch API atomic and submit the affordable and usable subset from interactive brushes. Keep a single-cell drag safe around buildings.

## Workarounds

The two engines use separate profiles and scratch projects. The Godot probes run alongside the original tests in separate projects so the shipping test runner never sees substituted methods.

## Tests

- In an isolated archive of 0ac406c5 with Zig 0.17.1 and Godot 4.7, run `native/build.sh`, `godot --headless --import`, then `FAST=1 NO_BUILD=1 ROTATING_SEED=142731 tools/test/run_all.sh -j 2`.
- From dev, run `python3 tools/comparison/reference.py "$R"` with R pointing at the imported archive.
- Run the construction, visitor and repair cases in `zig build test`. Exercise the construction UI through `./play --play-test`.
- Store per-route evidence outside Git in the item-142 capture directory. Keep reproducible probes and compact findings in Git.

## Cloud continuation, December 18

Matt's PCs were unavailable. This pass used headless Godot 0.3.1 and the Zig CLI and software viewer. GPU FPS, dellpc, mjapc and `~/.cache/dinopark-agents/shots/item-142` were skipped.

- Restored the shipping tour construction hint in `src/view.zig`. `tools/view.sh --debug --build-test` on sandbox seed 12345 printed `PASS build ... tour_hint=1`.
- Rechecked the 2.5 m foundation rule with cell heights. A 2.611 m restroom spread returned `BuildingSiteTooSteep`. The earlier 4.20 m figure sampled cell corners, not the footprint.
- Current Godot day 24 still ended at 125, 86, 59 on seed 987, 33, 95, 62 on seed 718 and 75, 81, 0 on seed 12345.
- Restored 0.3.1 thirsty-grazer flee from a patrol and a second-hand alarm, desperate growth above 0.3, and the food-trip interrupt that needs thirst above hunger. After that restore Zig day 24 ended at 81, 79, 20 on seed 987, 191, 76, 19 on seed 718 and 181, 96, 13 on seed 12345. `reserve-ecology` stays regressed.
- Headless camera, construct, staff, paleoart and soak pairs were added. Viewer, GPU and listen leftovers stay open.
- Thirty-two further living-paleoart rows record flight clearance, the day-wrap sun, tree and grove figures, bollards, tower and dome reach, matching room sizes, crowd tests and dummy-device sound checks. Those rows stay partial. Thirty-seven paleoart cases remain unseen.
- The controlled family itinerary matched receipts and two ratings. Nature adult stayed 0.01 higher on Zig because the -0.01 value gripe was not applied.
- `zig build test` passed 1282 of 1282 checks after the herd restore. `tests/run_all.sh -q` printed `ENGINE PASS`.

## Left

Finish the twelve paired journeys, disposition each case against the actual results, rerun after integration and obtain independent review. A passing test count on its own does not close a journey.

## Note from item-211 (economy tuning)

Claude@cloud-economy is retuning the park economy for Matt (2026-12-21) in `src/game/economy/`, `src/game/visitors/` and `data/source.json`. Those edits land as separate commits under rule 13 because this item claims all of `src/game/`. Expect park profits, guest counts and spending to change. See `docs/handoffs/economy-tuning.md`.
