# Earlier design and engineering records

For current work start with [orientation](orientation.md), [feature coverage](engine-parity.md) and the [version guide](versions.md). The reference for gameplay, artwork, prices and interaction is [Godot 0.3.1](https://github.com/matt-azar/dinosaur-park/tree/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1). The links below preserve the records as they stood before the documentation review on December 17, 2026. Commands, paths and observations inside those records belong to their original revisions.

| Topic | Earlier records | Current guide |
| --- | --- | --- |
| Game rules and decisions | [Design notes by feature](https://github.com/matt-azar/dinosaur-park/tree/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts), [shared mechanics](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/shared-mechanics.md), [menu](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/main-menu.md), [Dave](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/dave.md), [sound](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/sound.md) | [Play and commands](game-guide.md), [implementation](zig-engine.md) |
| Player experience | [Six guest visits](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/guest-realism.md), [playtests](https://github.com/matt-azar/dinosaur-park/tree/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/playtest), [mechanics comparison](engine-mechanics.md) | [Feature coverage](engine-parity.md), [changes](engine-changes.md) |
| Art | [Production record](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/art-direction.md), [rigging](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/models.md), [tool audit](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/tooling-review.md) | [Living Paleoart](art-direction.md), [editable models](../assets/standalone/README.md) |
| Architecture | [Initial experiment](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/engine-experiment.md), [implementation review](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-review.md), [overlap analysis](https://github.com/matt-azar/dinosaur-park/tree/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/zig-overlap), [retirement](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/retirement.md), [package move](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/root-layout.md) | [Source map](zig-engine.md), [kernels](kernels.md), [Geonomos](handoffs/geonomos.md) |
| Measurements | [Performance investigations](https://github.com/matt-azar/dinosaur-park/tree/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/perf), [overhaul plan](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/perf-overhaul-plan.md), [earlier tests](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/perf/test-reliability.md) | [Benchmarks](perf/standalone.md), [visual comparisons](perf/standalone-visual.md) |
| Delivery | [Earlier roadmap](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/standalone-roadmap.md), [build verification](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-independent.md), [recovery](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-recovery.md) | [Release qualification](standalone-roadmap.md), [builds](standalone-build.md) |
| Work records | [Completed assignments](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/assignments.md#backlog), [full handoffs](https://github.com/matt-azar/dinosaur-park/tree/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs), [earlier cloud work](https://github.com/matt-azar/dinosaur-park/tree/449a19bc/docs/handoffs) | [Open work](handoffs/assignments.md#backlog), [claims](handoffs/ACTIVE.md) |

## Read an old note locally

In a clone with the project history, read the frozen files without changing branches.

```sh
git ls-tree -r --name-only 93ae749e docs/handoffs
git show 93ae749e:docs/concepts/research.md
git show 93ae749e:docs/handoffs/engine-desktop.md
git log -- docs/concepts/research.md
```

For the shipping implementation, use paths from the shipping tree. For example, `git ls-tree -r --name-only 0ac406c5 scripts` lists the former game scripts. An old note may describe an earlier experiment or an unimplemented recommendation. Check the named revision before drawing conclusions.

## Handoffs folded on December 19, 2026

Item-162 moved what lasts from these finished handoffs into the living docs and removed them. The links keep each one as it stood.

- [Agent coordination](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/coordination.md) · item-118 · shared assignment records, claim validation, recovery binding and lifecycle tests
- [Documentation review](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/documentation.md) · item-117 · documentation refresh, dellpc hardware guidance, coordination review recommendations
- [Compile-time checks and HUD icon lookup](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-125.md) · item-125 · slot header field list, collision dimension checks, static HUD icon map
- [Compile-time map geometry and data checks](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-127.md) · item-127 · checkpoint fields, enum tags, scenarios, WebGL layouts, overlay directions
- [Compile-time rendering, controls, fonts and staff records](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-129.md) · item-129 · mesh and paint inputs, OPS1 fields, font and binding checks, controls lists
- [Static lookups, map layers and engine audit](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-130.md) · item-130 · tickets, keys, calls, medals, MAP1 layers and the comptime audit
- [Compile-time checks, records, rendering and profiles](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-131.md) · item-131 · all 33 audit findings and six profiled experiments (E4 kept)
- [Consistent interface typography](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-140.md) · item-140 · one label size for standard controls, guest badge width
- [Emergency dispatch](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/emergency-dispatch.md) · item-132 · rescues and fence repairs finish during an escape, deadlines count until a crew arrives
- [Gameplay parity](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/gameplay-parity.md) · item-120 · remembered beds, patrols and 0.3.1 hunting restored, entrance awards count during a closure
- [Roadside service](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-136.md) · item-136 · service vehicles park at the curb and crews walk to jobs
- [Helicopter controls in flight](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-138.md) · item-138 · select an airborne helicopter, fly it and hand it back
- [Paired recovery](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/paired-recovery.md) · item-123 · three batches of fixes against 0.3.1 across the 12 routes
- [Park restoration](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/park-restoration.md) · item-122 · sound, vehicles, foliage, water and HUD restored, first field comparison
- [Path traffic](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/path-traffic.md) · item-128 · shared-path yielding, ranger access and the move to the Clay UI
- [Repair advice](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/repair-advice.md) · item-134 · Dave offers no contractor when maintenance covers the job
- [Save reliability](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/save-reliability.md) · item-121 · separate visits keep their own progress, DPSLOT02, downgrade rehearsal
- [Showcase shore](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/showcase-shore.md) · item-124 · swimmers find shore exits, Save as overwrite, indoor stride
- [Swimming](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/swimming.md) · item-126 · swim pose, simpler field HUD, rating graph, ocean edge
- [Parity inventory](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/parity-inventory.md) · item-137 · 647-check source inventory of 0.3.1
- [Flexible tail](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/flexible-tail.md) · the tail no longer blocks moves, the drawn tail curls around fences, `GAIT` stats
- [Island landing](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/island-landing.md) · no flat landing on new islands, built-in parks load stored ground
- [Living Paleoart graphics and animation review](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/graphics-pass.md) · item-116 · camera survey, gait and contact work, dense-reserve skins, packaged High and Ultra fps
- [Distant scenery on Low and Medium](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-133.md) · item-133 · second index list for 60 buildings and posts
- [Frame cost in busy parks](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-135.md) · item-135 · distant crowd meshes, the 50% Low scale vetoed and Low back at 75%
- [Showcase Park on Intel UHD](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-139.md) · item-139 · mjapc Low profile, GPU-bound opening
- [Low terrain and canopy rendering on Intel UHD](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-141.md) · item-141 · Low ground shader and merged tree layers
- [Distant scenery and terrain on Intel UHD](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-143.md) · item-143 · third far list and 16-cell terrain chunks
- [Showcase Park frame pacing on Intel UHD](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-144.md) · item-144 · keep VSync, two frames in flight, no cap
- [Dinosaur rendering and guest scheduling](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-145.md) · item-145 · baked dinosaur levels, guest dispatch, spatial broad phase
- [Maintenance truck routing on mjapc](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-146.md) · item-146 · full-precision planner, four searches 30.1 to 6.4 ms
- [Guest routes and frame cost](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-147.md) · item-147 · bounded guest route cache, palette and shadow shader trims
