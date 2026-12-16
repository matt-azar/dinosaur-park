# Coordinator review from the diffs

Reviewed 2026-12-16 at `fb943010` by Codex@cloud-a883. The 22 rows refer to 37 distinct commits. One row summarizes four commits already listed elsewhere. The review covers the selected diffs, their callers and tests in the integrated tree, and a comparison of the shipped JSON. Test names below identify coverage. Runtime results belong in the integration report.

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
| item-44 · Tracks | `eac0a68f` | Road codes take precedence over span-four track bends and fillets from 401 and 601. Checked diagonal ribbons and `track_point` against the circle in `_track_curves`. The integrated MapKernel is version 15. |

The original queue and its acceptance questions remain available through `git show fb943010:docs/handoffs/review-queue.md`.
