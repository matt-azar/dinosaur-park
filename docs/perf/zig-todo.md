# What can still move into Zig, or out of the engine

A living to-do list, ranked by what a frame would gain (Matt, 2026-12-15 08:26 UTC: "Make a doc for zig port todos"; his standing ask, 06:48 UTC: "Continue porting hotspots to zig (and anything else that can be practically ported -- I still want to incrementally make more and more of the engine our own)"). It started from grok-12's profile (`git show 3b167aa:docs/handoffs/hot-path-zig.md`). Rules for the library are in `docs/native.md`, `docs/perf/` and `docs/principles.md` (Zig owns anything per entity per tick, GDScript is glue).

**How to use it.** Whoever ports an item ticks it off here in the push that lands it (commit, figures before and after) and moves it to Done. Whoever measures something new that belongs here adds it at its rank with its cost, files and how it was measured. Before starting, read `docs/handoffs/ACTIVE.md`: an item in a claimed file waits for that claim or for the claimant's word.

**The `TICKS` rule for every item.** A port is a pure port: at one commit, the `TICKS` line (and `--rowsum` where rows change) is identical byte for byte before and after (stash the port, rebuild the library, run; restore, rebuild, run, as grok-12 did). Drawing-only ports also keep pictures and draw lists equal to a GDScript reference kept for the test (the `guesttest` pattern: `GuestDraw.*_gd` against the kernel). A change of behavior found on the way is not part of a port: a commit of its own, `TICKS` before and after, coordinator review from the diff. Native contract changes bump the kernel's version (`Native.make(cls, version)`).

**Baseline** (grok-12, dev `63305f8`, `dellpc` GTX 1660 Ti, Medium showcase, 350 guests, 30 dinosaurs). Headless `--framecost=1500`: mean frame 5.25 ms (guests 1.50, animals 1.48, UI 0.51, staff 0.45, engine 0.39, world 0.30, drawing 0.27, vehicles 0.24). On screen, uncapped, 932 x 1005: mean 6.78 ms, of which the engine gap 2.98 (render CPU 1.82, physics server 0.35, frame setup 0.16, the rest about 0.64), GPU 1.96 beside it. The Zig jobs themselves are hundredths of a millisecond: the cost is the GDScript around them and the engine.

## Ranked

2. **Guest thinking, `Visitor._think`, 0.55-0.74 ms own (11 calls a frame; about 0.7-1.05 ms with its calls).** Most of it is the scan of which animals a guest can see and the writing of thoughts; the calls it makes are only about 0.17 ms (`litter_near` 0.048, `untidy_at` 0.042, `Dinosaur.watched` 0.038, `wow` 0.036, `showing`, `sight_point`, `spectacle`). Files: `scripts/entities/visitor.gd`, `guest_draw.gd`, `native/src/guests.zig` / `guest_kernel.zig`, and item 4's methods in `dinosaur.gd`. The scan's inputs (animal positions, sight, show state) come from rows; thoughts stay text written by GDScript from a code the kernel returns. Also `Visitor._update_happiness` 0.077 ms and `_passing` 0.034 ms ride along.
3. **Park sim glue around the kernels: `park_sim.gd` `sim_tick` 0.146 ms own (0.25 with calls), `draw_frame` 0.098 own (0.24).** The per-guest loops that answer the kernels' "ask" bits. The port makes the kernel do the work and stop returning the bit, rather than editing loops one by one. Claims: `park_sim.gd` is held by the vehicle work (grok-22) until it lands. Backlog: pool-6.
4. **Dinosaur visibility for guests: `watched`, `wow`, `showing`, `sight_point`, `spectacle` (about 0.17 ms in calls).** They write script fields (`watch_raw`, `watch_clear`, `watch_show`, hidden-pen notes): move those fields into the animal rows so item 2's scan reads them in Zig. Files: `dinosaur.gd`, `animals.zig`.
6. **Small, port when passing by.** Litter and untidy ground, about 0.09 ms together (`park_map.gd`, `grounds.gd`; `map.zig` is claimed by the vehicle work; Backlog: item-23). `Visitor._passing`. Not worth it alone: crowd queues and rails (`Crowd._line`, `Crowd._rail`, about 0.003 ms), livestock decisions (0.01-0.03 ms on the showcase).

7. **Route search (small in play: routes were about 0.04% of a tick on the showcase).** Exact integer keys and a faster heap select: Backlog pool-8. Per-cell move masks: item-30, only if the real park gains. Parked from Matt's lab (`docs/perf/route-keys/pell-lab/`, 2026-12-15): pruning moves that turn back toward the parent is exact but gained nothing there (1,170 against 1,156 ms). A monotone integer queue on f is possible, because the road estimate is consistent (proof in the lab's README, `consistency.py` checks every road layout on 3 x 3 cells, 552,960 edge checks passed 21:20 UTC), but it has not been timed.

## Engine side (not ports, but less of the engine's time)

- **Render CPU, 1.82 ms.** Draw calls and RIDs: see `docs/perf/rendering.md` (merging, far levels, culling).

### Scene tree on the Medium showcase

Codex@cloud-35d9, 2026-12-15, Godot 4.7.2, headless. The older estimate of 0.6 ms was the unexplained part of the frame on `dellpc`. A node count alone cannot attribute that time to the tree.

```sh
godot --headless --path . --fixed-fps 60 -s tools/profile/engine_overhead.gd -- --showcase --preset=1 --crowd=350 --framecost=1500
```

Repeat with `--nomeasure` to exclude the timing markers. The tool walks the tree once at frame 290, before the cost reset at 300. It includes the root and internal children. It groups nodes by script file if present, otherwise by engine class. Processing counts nodes with both `is_processing()` and `can_process()`. They exclude internal engine updates and the systems called directly by Sim.

| Rank by count without markers | Kind | Nodes |
|---|---|---:|
| 1= | MeshInstance3D, MultiMeshInstance3D | 367 each |
| 3 | Visitor | 351 |
| 4 | Building | 161 |
| 5 | PanelContainer | 77 |
| 6= | TextureRect, PersonBody | 68 each |
| 8 | Label | 66 |
| 9 | HBoxContainer | 54 |
| 10 | Timer | 53 |
| 11 | VBoxContainer | 52 |

With cost measurement the tree had 2,375 nodes and 91 processing. The plain run had 2,317 and 33. The entire difference was 58 `Sim.Mark` callbacks used to time groups. The 33 remaining callbacks ranked as follows.

1. Nine vehicles. `Vehicle._process` returns immediately without a pilot. Try enabling it only while driven and check entering, exiting, loading and driving while paused (Backlog: item-22).
2. Twenty-four tied at one each. The scripts were achievements, bollards, build_tool, camera_rig, clutter, compass_button, effects, forage_marks, game, hud, litter_renderer, main, measure_view, minimap, owner_body, park_visuals, person_batch, player, sim, survival_hud, terrain, titan_bar, tunnel and visitor_renderer. Use the system times to prioritize these.

**Where to try reducing nodes.** The tool also groups all 815 mesh instances, including scripted subclasses, by the nearest scripted ancestor. These overlap the table above.

- ParkVisuals accounts for 366. Try direct RenderingServer instances for static chunks first (Backlog: item-21, with the terrain's 36). Preserve chunk culling, shadow flags and RID cleanup on park changes. The tree and fence batches already share draws.
- Buildings account for 214. Keep the existing far blocks. Check whether repeated near details can share a MultiMesh per material and chunk without losing individual hide and damage states.
- The next largest groups are terrain (36), vehicles (31) and dinosaur models (30). Static terrain is a better candidate for direct instances than articulated meshes.
- Visitors already draw from rows. Removing the 351 wrapper nodes would affect lifetime and selection, with no per-visitor `_process` savings. Check [guest ownership](guests.md) before trying this.

## Done

- 2026-12-15, Codex@dellpc (item-20, `9260f7f`). Item 5, [guest decision budgets](guests.md#guest-decisions-per-tick). On the showcase seeded with 350 guests, 9,600 ticks at 4× on dellpc, ParkSim plus settling p99 6.60 → 5.47 ms, worst 12.02 → 10.37 ms. Whole tick p99 12.62 → 11.92 ms. Medium benchmark 1% low 59.0 → 60.8 fps in a single pair of runs. Gate reports can still refresh several exhibit cards at once. The budget shifts seeded decisions, with matching results across frame rates and thread counts.

- 2026-12-15, Codex@mjapc (item-14, `8f31af78`). Item 1, [dinosaur posing](../models.md#native-dinosaur-poses). Headless mjapc, fixed 60, Medium showcase with 350 guests, `--framecost=1500`: animals draw 1.27 → 0.76 ms. Walking pose 31.18 → 6.82 µs per animal (`--demo --posetest --posecost`). Zero differing bone transforms across 1,680 poses on each of the 12 rigs. Identical showcase `TICKS 600`. The shared foot placement pass stays in script.

- 2026-12-15, Codex@mjapc (pool-4, `cd181952`, `0f222e40`). [Manager](../concepts/advisers-ui.md#manager-window-refresh-codexmjapc-2026-12-15) refresh median 12.46 → 0.13 ms and COST ui 0.63 → 0.40 ms. With windows closed, frame 300 was the Guests tooltip measuring exhibits. Building it on hover brought Hud from 6.47 to 0.37 ms there. Headless Medium showcase on mjapc with 350 guests, fixed 60, `--framecost=1500`. The simulation still measures [exhibits for arrivals](../concepts/exhibits.md#exhibit-measurements-in-the-guest-report-codexmjapc-2026-12-15).

- 2026-12-15, Codex@cloud-35d9 (`ade85ee4`). Godot uses Dummy for 2D and 3D physics. Movement and the fixed tick stay with Sim. Restore a real backend before adding physics bodies or space queries. In three headless runs each way with the [showcase probe](#scene-tree-on-the-medium-showcase), both dimensions had zero active objects, collision pairs and islands. Median sampled physics phase time went from 179.5 to 128 µs, median `COST engine` from 0.33 to 0.31 ms. The whole phase includes other engine work. Repeat on `dellpc` before claiming an on-screen gain. The 600-tick showcase checksum matched exactly and 122/122 tests passed.

- 2026-12-15, grok-12 (`3b167aa`, `GuestKernel` 5): walking lanes (`Crowd._lane`) run in `guests.placeWalker` after the threaded draw. Headless guests draw 0.19 to 0.12 ms; `TICKS` identical; the whole frame within noise (three benchmarks each way).
