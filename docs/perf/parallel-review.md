# Parallel work and integration review

Reviewed 2026-12-16 at `fb943010` by Codex@cloud-a883. The 22 rows refer to 37 distinct commits. One row summarizes four commits already listed elsewhere. The review covers the selected diffs, their callers and tests in the integrated tree, and a comparison of the shipped JSON. Test names below identify coverage. The follow-up checks below distinguish static review from runtime evidence.

## Workflow findings

The audit covered 29 review entries and 58 distinct commits across two passes. In the 100 commits ending at `fb943010`, 42 touched only the handoff directory. Thirteen were claims. This counts coordination commits, including substantive reports. The history gives no reliable estimate of labor hours or model charges. Two workers independently reproduced the same four failures on `eac0a68f`. See the [test inventory](test-reliability.md) for what broke.

| Observation | Change on dev | Verification |
|---|---|---|
| Two isolated watchers selected the same open job before either worker claimed it. | The launcher publishes a provisional claim with a unique token before it starts the worker. The worker checks that exact owner and token. | Two hosts with one eligible item launched one worker. With two eligible items they took different jobs. Launch failure, offline recovery and intervening edits have separate tests. |
| The recovery descriptions disagreed. | [The backlog](../handoffs/assignments.md#how-work-reaches-you) defines the retry and stale-claim rules. The status pane distinguishes quiet claims from workers known to have stopped. | Run `python3 -m unittest discover -s tools/agents`. Refresh installed copies before relying on these checks. |
| Agents could spend time on the same baseline failure or mistake an earlier pass for a current one. | Keep the selected tests, seed, source, binaries, tool versions, settings and results in [verification.json](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/docs/testing-flags.md#comparing-runs). Claim individual failures by baseline and test. | A staged duplicate investigator is rejected. Edited sources, replaced libraries and incomplete results invalidate comparisons. A matching report never skips a test. |
| Of 128 tests, 26 had no measured duration, so they all started before known long tests. | Refresh duration estimates from full verified runs. Measure the gap between the last two log writes. Give the 1,000-animal budget an isolated slot. | The six-crossing quick tier passed 18/18 with a two-second final log gap on this worker. |
| Cold import and concurrent builds could prevent the whole suite starting. | Delay font loading until the theme is made. Reimport missing asset metadata. Publish complete native binaries and metadata after compilation. | Empty-cache setup passed on its first import. The runner and native publication fixtures are part of the nightly checks. |

Use `tools/agents/status.sh --once --metrics` to inspect the last seven days of reporting hosts. Include launch attempts, successful reservations, competitive updates, recoveries, shared suite lock time and runs with matching inputs. A repeat may be a deliberate verification. Compare tests on matching machines and separate the time from the last local source write from time spent waiting for a suite slot. The cloud audit has no historical watcher logs from the physical machines.

## Findings

- **Saved roads**. The old three-cell bridge migration started from the positive edge. The four-cell planner offsets that point by −1 through +2, leaving the original first strip outside the new deck. Reuse the original center, reject blocked expansions and cover one- and three-cell saves, fences and a second migration in `--nativetest`.
- **Attendance**. Reading an expired exhibit in Guests, Park & Tickets or an inspector could refresh simulation scores and write `pen_hidden`. Dave protected only his own calls. Use private preview scores and visibility for all those readers, and compare expired scores, species counts and flags in `--demo --asktest`.
- **Swimmers**. A new island can reuse a graph version and region. Both the cached parents and their ordered keys could then come from the previous island. Use map identity for the caches and keep a trip's version separate from a completed survey. The same-version regression belongs in `--reserve --stock --animaltest`.

## Evidence by queue row

| Work | Commits | Review |
|---|---|---|
| item-11 · Visitors | `cb7d963`, `e6f1c95` | `Visitor._go_to` changes the plan after routing succeeds. Resuming a service restores the saved plan. The chase still has 4,800 steps at 120 Hz. Eating gets its own deadline. |
| pool-2 · Checksums | `e19df1bb` | `_saved_hash` sorts keys through JSON and normalizes integer and floating-point representations at save precision. The check settles decisions, restores positions and excludes frame-driven clocks. Guest row parity needs `--rowsum` too. |
| item-33 · Roads | `f97ac542` | Checked lane offsets, fence checks, bend codes 1–144 and fillets from 201. See the bridge finding above. The original change lacks a paired baseline. |
| item-34 · Showcase | `5dfdd92` | Compared `5dfdd92^` with `fb943010`. Save and header moved from 9 to 10. Road cells grew from 1,533 to 2,040, trees fell from 2,749 to 2,697 and none overlapped roads. Plot, dinosaur and building records match exactly. Terrain, deck and bridge changes can affect later paths. |
| item-29 · Ask Dave | `c8fceef8`, `dfbbc8f7`, `133083e3`, `082b4c04`, `034ca2f7` | A follow-up uses the animal number through renames and manager save/load. Garden advice checks for a maintenance record before calling `care`. Cleaner advice distinguishes existing capacity from additional hires. See the shared forecast finding. |
| item-10 · Reserve missions | `d59939e9`, `b9ae25bf` | Traced seeded, separated spawn locations, opponent ownership and the active-state guard. A loss on the last tick wins priority over the deadline. Restart clears old loading and editing requests. |
| item-31 · Animal missions | `5885f93`, `2f20238` | Controlled flags skip ordinary native hunger and thirst updates. Survival supplies them once. The water chase accepts the played animal and the contact action fires once when its threshold is crossed. |
| item-32 · Last Patrol | `9250c92` | The herd honors shore placement. Menu counts use definitions, live counts use living animals and include hatches. Checked restart and end conditions in `mission_test.gd`. |
| item-41 · Illness | `a5d1e99c` | Checked ranger coverage, quiet notices and suppression of duplicate offers. Item-49 consolidated the sickness checks in `a18a676`. |
| grok-16 / grok-30 · Feeders | `fcafe6eb` | Checked naming and article cases. Coverage counts each accessible feeder once for its region. Zero coverage avoids a random draw. |
| pool-1 · Engine overhead | `ade85ee4` | The project uses dummy 2D and 3D physics. The simulation has a separate fixed tick. The tree profiler counts live nodes. No rigid body or raycast dependency surfaced in scripts or scenes. |
| pool-4 · UI | `cd181952`, `0f222e40`, `7390be84` | Exhibit scans cull by row while preserving animal order and the 0.99 sight cutoff. Advice cards retain their bindings between rebuilds. See the attendance finding. |
| item-20 · Guest decisions | `9260f7f` | Deferred thoughts retain overdue time. Excess starts stay paused and retry in row order. The settlement loop checks guests are still alive. Shifting who decides first can change random draws and spending. |
| item-22 · Vehicle callbacks | `972e3822` | Taking and leaving the wheel toggles frame processing. Fleet ticks use `can_process()`, respecting disabled seating previews and keeping parked vehicles eligible after reload. |
| item-14 · Pose | `1f7c8c1f`, `8f31af78` | Checked binding widths and advance/apply order. The current reference compares every bone origin and basis over nine 240-frame clips including backing, rejecting nonfinite values or errors over 0.00001. |
| item-39 · Water | `c84d58e6`, `feca277f` | Flood order stays east, west, south, north. Rejected components stay visited. First predecessors and island checks match the script reference. See the cache finding. |
| grok-30 · Reserve cadence | `5f3d5683` | Checked busy states, controlled animals and the 40 m owner radius each tick. Other living animals step every third tick with a three-tick walk lease. Carcasses step every 15 ticks. Camera and preset inputs are unused. |
| grok-30 · Open bugs | Shared commits | Cross-checked the feeder, reserve and two vehicle diffs in their respective rows. |
| item-26 / item-37 · Traffic | `fea5cdd0`, `50364462`, `c37cd8c0`, `2ae41773` | Checked the forward corridor, road access parking, route weight of 24 off-road beside buildings in both implementations, camera clearance in both views and the shared vehicle grid. A route change resets the curb wait, bounded at 3.5 s. Item-36 owns wall clearance. |
| item-40 precursor · Browsing | `b5d6ac2` | `_mouth_at` permits reaching across water or rocks and rejects fences. Refused food is skipped. `WaterHabitat.step` handles stalled approaches for both swimming and wading. |
| grok-15 / grok-26 · Fences | `f6632e9`, `8e09483`, `1b1dd6d` | Traced local goal refusals and their expiry, bank exclusions, treatment jobs and the later item-40 body route. The saved shoreline regression covers the original blocked turns. Keep integration verification with item-40. |
| item-44 · Tracks | `eac0a68f` | Road codes take precedence over span-four track bends and fillets from 401 and 601. Checked diagonal ribbons and `track_point` against the circle in `_track_curves`. MapKernel was version 15 at `fb943010`. The subsequent vehicle work uses version 16. |

The original queue and its acceptance questions remain available through `git show fb943010:docs/handoffs/review-queue.md`.

## Additional reviews

Codex@cloud-a883 reviewed seven further rows covering 21 commits in the same integrated tree. I checked the native bounds script and reproduced the heap selection, state numbering, pose layout and ticket calculations independently. The additional queue is preserved at `288a70db:docs/handoffs/review-queue.md`.

| Work | Commits | Review |
|---|---|---|
| item-40 · Dinosaur navigation | `0f8eda1b`, `31a65f1d`, `c8828014`, `e18002ec`, `6fa36a55`, `1dbb9ba3`, `f2301ea5` | The walker checks both the proposed maneuver and each actual stride. A failed sweep cancels the plan. The same bank test serves selection, arrival and warnings. A fence edit invalidates the chosen feeder entrance. The bus test grants 900 seconds after the rider chooses the trip and still requires both lines and a final walk toward the destination. |
| pool-7 · Shared movement | `1f64f4d5`, `9c178381`, `67593108` | The nearest half-meter ring wins first. Walkers prefer backing within the same region. Vehicles prefer heading within a ring and reject blocked positions. Checked seven-value shape packing, current growth and bends, and straight landing checks that leave the animal's bends intact. |
| item-23 · Litter and grass | `b0396aac`, `00212b86` | Verified packed-array snapshots detach on write, path removal clears litter and cleaner candidates preserve graph order. Same-size rebuilds preserve litter. Loads restore the saved grid and convert older grass clocks before installing cuts. `_upkeep` compares the reference across map edges and edits. |
| pool-8 · Integer route keys | `255a4cc6`, `87714a0f`, `7b89263a` | `docs/perf/route-keys/bounds.py` passed. On 2²⁰ cells with weights up to 2,000, the largest diagonal coefficient is 2,098,175,000, below Q. The priority fits unsigned 64 bits. All 340 child lists of length one through four over four priorities selected the leftmost minimum. |
| item-47 · Admission | `a3e6816a`, `7adc7474` | Recomputed default demand factors of 0.961, 0.321 and 0.100 at $300, $600 and $900. The paid ticket costs at most 0.0625 happiness and purchase complaints cost at most 0.03. The raise-price advice overstated revenue by applying the full increase to unchanged arrivals. With equal age prices, $400 to $500 can cut uncapped ticket income by 31%. |
| item-50 · Reserve states | `613478f4` | All 16 constants in both DS tables match `Dinosaur.State`, including EAT 3, SWIM 19, RETURN_BANK 21 and AMBUSH 24. Checked the busy-state branches and unchanged 40 m radius. |
| item-51 · Backing gait | `d4a96322`, `9b72536e`, `6b526d26` | Matched all 21 native pose state fields and four additional outputs to the script row. Tick displacement separates reversing from sidestepping. Reverse cycles release anchors across phase zero. The rig check still described an older 35% backing speed, while the current walker targets half the current pace on a straight retreat. |

A further check of item-26 found that sampling every 1.5 m along a route could miss even a centerline guest at a diagonal. On a 14 m path starting at (80, 81) in direction (0.8660254, 0.5), the old scan skipped cell (42, 41) five meters ahead. A Python sweep over 360 directions found 616 missed samples among 44,280 before bounding each segment and zero after. The vehicle regression covers 12 directions and both flanks.

## Follow-up checks on dev

- `b970c25c` moves font loading to theme creation. An empty-cache run of `tools/setup.sh` imported on its first pass and `menutest` found both fonts.
- `60e28f71` uses the original bridge center and protects fenced expansions. `532ce6c8` checks five recorded digests for 1,500 routes and expansion counts.
- `e264b300` separates cached surveys by island. `782cec29` gives previews their own exhibit scores and visibility. The seven focused animal, swimming, advice, scrolling, exhibit and sight tests passed, including 317 Ask Dave checks. The quick tier passed 18/18.
- `8edcfe33` removes the fixed revenue promise and checks reverse motion at half walk speed in addition to the older clip speed. The manager, rig and pose tests passed.
- `ce23fd60` compares cached route masks with direct evaluation over both edited and unedited showcase runs. [Item-30](zig-todo.md#done) retains direct evaluation.

### Independent review of the guest ports at `28e7c3b2` and `a58f2770` in the integrated tree

- `28e7c3b2` preserves the three saved dinosaur watch totals. Hidden cells remain transient. Removed rows are excluded and new rows clear prior watch data. The spatial query sorts candidates back into park order before scoring, breaking ties and recording memories.
- `a58f2770` applies budgets in row order after workers finish. Deferred thoughts retain elapsed time and pending litter events. New guest rows reset opening, pose and line state. Boarding, demolition and party changes update queue ranks before the batch draw.

No actionable save, lifecycle or determinism regression found in the diffs, callers and reference tests. The reviewers used the existing comparisons. The integrated runs below check the combined changes.

### Migration and probe review

- `e655ab67` corrects a second migration problem. Placing a new road may clear a tree or rock. Loading an old park must preserve it. The original four-crossing probe widened all four. With the guard, only the clear deck grew. The demo layout retained its road and tree hashes, 2215565733 and 1624207657.
- Independent review found two more cases in the proposal. Water past the old bank extended all lanes onto a formerly dry approach. Touching parallel decks made them one object for removal. Both failed before `c7795625` and passed afterward. The [save checks](../concepts/saves.md) now cover six crossings.
- `aacc6827` excludes an idle pause from an existing fence episode. The [test inventory](test-reliability.md) distinguishes timing and fixture failures from real navigation problems.

### Vehicle and herd review

- The garage was open to its own vehicle for docking, but a dispatch during a return trip could leave the reservation in force at the next job. Also, one turn could consume several route points and bypass docking, or leave its last segment to be mistaken for a docking maneuver. Both the one- and three-point probes failed on the original implementation. The [garage checks](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/docs/testing-flags.md#vehicle-overlap-checks) exercise the transition and the full trip.
- A new bus selects a clear departure pose only before its first drive. Crews are recreated at their posts on load. Driving, taking the wheel or halting consumes that initial placement. A vehicle already driving a line cannot move back to its depot through this code.
- `1d838812` avoids placing an unreachable buggy 2 m east of its patient, potentially inside a building. The extra `medtest` case failed before the change and passed afterward.
- A 9,000-tick run exposed a combined sweep that credited a truck’s existing fence contact against a new wall. The checked and release builds reproduced the same seven successive contacts with and without tracing. The maximum was 0.7913 m on tick 4,624. `7d0fd8d1` checks each class separately and replays the initial contact. The replay rejected the old code with “fence contact hid a new building collision” and passed on the fix.
- Reviewed row lifecycle, capacity changes and distance ties in `82525a10`. The [herd snapshots](animals.md#forming-herds-after-a-crowded-release) matched before and after.
- `17b0836f` fixes the direction used by a worker behind a reversing truck. It keeps a parked vehicle from masking a pedestrian farther along the passing lane. The [9,000-tick comparison](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/docs/testing-flags.md#vehicle-overlap-checks) includes the remaining diagnostic counts and the limitations of that measurement.

## Integration runs on December 16

Codex@cloud-a883 used Godot 4.7 stable and Zig 0.17.1 on Linux x86-64. The cloud worker could see five cores with a CPU quota equivalent to four. Each suite had a private test directory. The checked runs used ReleaseSafe with ReleaseFast for livestock timing. Both ran with four workers and overlapped other suites to reproduce contention. The [repeat series](test-reliability.md#repeated-release-tests) covers the individual budgets.

| Inputs and selection | Verification key | Result | Elapsed |
|---|---|---|---|
| Before the separate wall sweep, checked | `8a54224106ca3039` | 127/128, `vehiclebody` exposed the wall defect | 29m 20s |
| `17b0836f`, release quick tier | `f6e533f1a3f8b371` | 18/18 | 6m 49s |
| Same release, vehicle checks and rotating seed 42 | `9c7de24378e45dcb` | 14/14 | 12m 48s |
| Same release, previously unreliable cases and related controls | `da21bdd69f5b4592` | 16/16 | 18m 12s |
| `17b0836f`, checked, updated test order | `dcf782680e26f664` | 128/128 | 25m 18s |

All five records reported stable inputs. The three release checks used a separate project copy and private log directories. Their source digest `5724d4a4b618b0a4` and release library hashes matched the checkout. The checked build has its own digest. The combined showcase replay at fixed 60 fps matched the `fb943010` line at tick 600. See [guest parity](guests.md) for the longer comparisons.

### Scheduling

| Checked run | Sum of parallel test durations, seconds | Parallel phase, seconds | Approximate worker occupancy | Last two log writes |
|---|---:|---:|---:|---:|
| Original order | 6,834 | 1,720 | 99.3% | 9 s |
| Updated order | 5,909 | 1,482 | 99.7% | 1 s |

Occupancy is the sum of rounded test durations divided by four times the elapsed parallel phase. Both exclude the initial solo `dinotest`. It measures how continuously the runner had work assigned. A worker waiting for a processor still counts as occupied. The last two log writes only approximate finish times. The runs differed in code and competing load. Neither their duration nor their occupancy establishes a speedup. The first run supplied provisional estimates for the second. Then `NO_BUILD=1 tools/test/run_all.sh -j 4 -u` replaced them with all 128 measured durations. Keep updating the estimates from representative passing runs.

### What the timing refresh changes

For a comparison at fixed costs, replay each run’s 127 parallel durations in the order of `TESTS` in `tools/test/run_all.sh`. Sort stably by estimate, longest first, with unknown tests first. Give each test to the earliest free worker of four. Compare the `fb943010` estimates, which lacked 26 tests, with the other run’s complete table. Each row holds the test costs fixed and excludes overhead between jobs.

| Observed costs | Estimates | Modeled parallel time | Time until the five longest tests had all started |
|---|---|---:|---:|
| First run | Original | 1,719 s | 538 s |
| First run | Second run, published at `fe3399ef` | 1,713 s | 378 s |
| Second run | Original | 1,478 s | 466 s |
| Second run | First run | 1,481 s | 806 s |

The change saved six modeled seconds in one comparison and cost three in the other. The order of the slowest tests also changed. For instance, `busfencetest` went from 45 s to 226 s despite calling at both stops in the same 70 simulated seconds. The refresh gives every test an estimate. These runs show no consistent throughput gain from reordering. Record several comparable runs before changing the scheduling algorithm.

### Other checks

The launcher fixture passed along with 29 watcher and status tests and 21 runner and build tests. Native builds completed for Linux x86-64 and ARM64, Windows x86-64, both macOS architectures and WebAssembly. Only Linux x86-64 ran the game. The [standalone replays](../engine-experiment.md#recheck-after-the-guest-and-vehicle-changes) matched all guest fields and both terrain fixtures. Installed watchers and graphics measurements on the target machines remain outside this evidence.
