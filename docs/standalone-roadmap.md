# Dinosaur Park without Godot

Development roadmap · Updated December 17, 2026 · Starting point [98cbf0f](https://github.com/matt-azar/dinosaur-park/commit/98cbf0f2426b2883242d60f10bd6d3948847869d)

**The destination** is the same Dinosaur Park, built, played, maintained and released entirely without Godot. A developer on a clean machine can change a rule, rebuild the art, run the game and produce every supported package without installing Godot, reading GDScript or borrowing a previously exported pack.

**Design principle.** Use the shipping game as the baseline for gameplay, prices, layout and quality. Backward compatibility with it must never constrain the standalone architecture, data formats, mechanics, performance or release schedule.

**Five milestones are complete. Release qualification is underway.** A regular island can earn admission, fund research and survive a full year. The same two Zig programs run a park from the command line or through the player interface. The viewer supports reserve, survival, story, exercises and missions. Start with the [play guide](game-guide.md#view-the-simulation).

## Where we are

**Development cleanup is complete.** [DP-Zig v2026.12.17+g0e8b862f](versions.md) builds at the [repository root](zig-engine.md#repository-layout). The old host was removed from dev at Matt’s request on December 17. Release qualification and publication remain separate. No player channel changed during cleanup.

The shipping reference is [DP-Godot v0.3.1+g0ac406c5](versions.md). Dinosaur Park development continues on dev. The standalone [source layout](zig-engine.md#standalone-source-layout) began at DP-Zig v2026.12.17+gd853c033.

| Milestone | Demonstration | What the result establishes |
|---|---|---|
| 1 · Normal economy | [Open a park](../tests/park.sh) on seed 12345 with the normal budget, locks and prices. | Paying guests, active service, ten expeditions, Edmontosaurus, Deinonychus and a partial-genome Thescelosaurus. A one-worker run matches a four-worker restart during research. |
| 2 · A living park | [Continue for a year](../tests/year.sh) through both seasons with a campaign comparison, closure, road cut and lightning strike. | 219 admissions, 44 repairs and seven treatments. Reloading during storm damage reproduced the events and final save. The park finished with $46,936 cash, $220,000 debt and a $112,769 operating loss. Balance is open. |
| 3 · Viewer | [Start at the title](handoffs/engine-management.md), use the mouse and keyboard to build, save, continue, inspect a locked egg, fund its prerequisites and release a second species. | A clean-profile SDL exercise used visible controls and no grants. Side-by-side captures compare the shipping workflows. An additional interface check visits the populated park. These are automated checks. The full year used commands and the broad design pass is still ahead. |
| 4 · Other modes | [Walk, drive and fly](handoffs/engine-owner.md), [follow the story](handoffs/engine-story.md), [survive a night](handoffs/engine-survival.md), [run a full reserve](handoffs/engine-reserve.md) and [finish the challenges](handoffs/engine-scenarios.md). | All six exercises and five missions have wins using ordinary game actions, including the original equipment. Both endings of The Chase work. [Profile records](handoffs/engine-achievements.md) survived restart. Human difficulty and audio playback on speakers still need review. |
| 5 · Saves | Continue a [working Day 13 park](handoffs/engine-showcase.md) and [recover a damaged save](handoffs/engine-recovery.md). | The interrupted writer kept its previous slot. Five recovered parks matched uninterrupted runs. Reinstalling the previous Linux preview with its matching profile left newer progress intact. |

**Current delivery · milestone 6.** The independent candidate at `20d6307b` [built all four packages](handoffs/engine-independent.md#default-candidate--20d6307b). The packaged Linux game cleared [Medium on dellpc](perf/standalone.md#packaged-medium-on-dellpc). The [desktop checks](handoffs/engine-desktop.md#desktop-packages-from-the-same-source) include a reinstall rehearsal and Windows under Wine. [Browser checks](handoffs/engine-browser.md#packaged-browser-at-20d6307b) include gameplay, sound and save recovery in a local embed. The previous shipping build remains available.

**Before changing a player channel**, complete the Low run on mjapc with Matt's authorization, play on native Windows and both Mac architectures, verify Safari and the actual hosted embed, and review presentation and release readiness. [Use the portable checker](standalone-desktop.md#check-the-same-park-on-another-computer) with the matching package hashes to record each native result. Keep the release switch and the later project removal as separate decisions.

The [Geonomos trial](handoffs/geonomos.md) passed with the isolated RNG candidate in both programs. Production still uses the local modules. A dependency switch and removal of shared code need a separate decision.

The [feature inventory](engine-parity.md) owns the detailed coverage list. The [backlog](handoffs/assignments.md) owns assignments. This roadmap groups them by what a player or developer can do. An item marked done can supply a foundation while its player-facing feature remains partial.

## Delivery order

| Milestone | Observable result | Depends on |
|---|---|---|
| 1 · A working park economy | One normal start connects research to paying guests. | Current standalone build |
| 2 · A living park | Visitors, employees, animals and infrastructure respond to each other over a full year. | Extend the park from 1 |
| 3 · Play entirely from the viewer | A player can repeat the normal park and manage setbacks without a terminal. | Commands and state from 1–2 |
| 4 · Explore and play every mode | Walk the park, play the reserve, story, survival, exercises and missions. | Wildlife and access rules from 2, player controls from 3 |
| 5 · Reliable standalone saves | Native progress survives a restart and an interrupted write. | Saved state for every relevant system |
| 6 · Qualify the standalone release | Independent packages meet the hardware and platform targets. | 3–5 and the independent toolchain |
| 7 · Release transition | The standalone game is accepted on each player channel. The old host has already been removed from dev. | Release approval and completed qualification |

Continue content independence, native save recovery and platform experiments in parallel. The milestones describe acceptance order. The next estimates depend on the clean art rebuild and the first playable browser build.

**Risks to check.** Interrupt saves while research and service work are active. Run a browser build with one small island before committing to a graphics path for every platform. Rebuild representative art, including a furnished interior, before expanding the asset pipeline. If a target fails, isolate the missing capability while desktop gameplay continues. Keep the shipping edition available until its replacement qualifies.

## 1 · Connect research to a paying park

**First implementation sequence · items 88, 89 and 90**

1. Start from [the research example](../data/examples/research.json) and reuse the [opening example](../data/examples/open.json) for layout. Begin with seed 12345, a 128-cell island, $250,000, the $300 starting fee and shipping prices. Use normal locks, the free headquarters and first entrance, and Edmontosaurus as the starting species. Open only after a living animal is exhibited. No example grants or unlock-all shortcut.
2. Admit paying guests, cover basic needs, run a staffed service and close a day. Separate ticket and service income from construction, paid research, egg costs, surplus fossil sales, borrowing and operating profit. Show what the player can afford next. A loss is a valid finding. Compare it with the same shipping park before changing balance.
3. Send teams to Ashfall, run a survey and development together, complete embryology and release Deinonychus. Continue through Kestrel and Field Camp to a later species. Exercise a partial genome release, a missing lab or workshop, a blocked purchase and recovery. Use the catalog for dependencies, prices and durations.
4. Keep one playable save, one short event summary and a comparison of money, guests, unlocks and animals. Resume during active work and finish with a different worker count. Load that same save in the viewer.

**Pass when** the park earns revenue and releases a researched species in one uninterrupted economy. The resumed run reaches the same state without double charges, lost projects or free unlocks. Keep the [original Ashfall run](handoffs/engine-research.md) as the small reference for research.

## 2 · Make the whole park work together

| Work | Shipping behavior to finish | Evidence in the same park |
|---|---|---|
| Construction and finances · 88 | Elevated decks, viewing access, gates, building services, attractions, upgrades, goals, closure, debt and seasonal effects | Add an exhibit across a crossing, close and reopen the park, then recover from a storm. Costs and route changes persist. |
| Demand and marketing · 89 | Party mix, discounts, price sensitivity, walking limits, exhibit quality, shows, campaigns, press, reputation and feedback | Compare the same park before, during and after a campaign. Explain changes in attendance, spending and complaints. |
| Staff and transport · 91 | Shifts, grounds, security, ranger care, emergencies, repairs, road access, boarding and breakdowns | A blocked road changes dispatch. Staff restore service and guests complete the trip after a reload. |
| Wildlife · 92 | Land, water and air behavior, feeding order, hunts, escape, livestock, aging, breeding, nests and care | Follow a hunt, a nest and a herd through changes in terrain, food and weather. Preserve relationships on reload. |

**Pass when** a 24-day wet and dry year runs on the normal rules with active guests, multiple species, payroll and at least one recoverable disruption. Inspect the result for stuck visitors, animals, vehicles and unaccounted money. Account for significant differences from the shipping game in [the change log](engine-changes.md).

## 3 · Put the normal game in the player's hands

**Items 78, 87–91 and 93.** Leave the broad UI pass until the actions work. Before changing a screen, capture the shipping layout and repeat its actual task at the same resolution. Preserve familiar placement, shortcuts, information and prices. Document a concrete usability improvement for any substantial departure.

- Connect New park to normal progression. Keep sandbox explicit and preserve existing unlocked saves. Finish the research, engineering, hatchery, release and sale flows. Use the existing Paleontology tabs and study blockers as the starting point.
- Complete the build tools, inspectors, finances, staff, transport, guests, marketing, overlays, alerts, journal and settings. Bind every action to the same validated commands used by the simulator. Explain unavailable actions and their costs before purchase.
- Connect Dave and Paula to live state, questions, remembered dismissals and actionable advice. Verify UI scale, readable text, rebinding, navigation, save recovery and Continue.

**Pass when** a player can repeat milestones 1 and 2 from a clean profile, find the reason for a blocked action, resolve it, quit and continue without a shell, scripted inputs or developer grants. Compare the shipping and Zig workflows side by side.

## 4 · Finish the game beyond management

- **Presence · 77, 79, 80.** After paths, decks and buildings support movement, add the owner, first- and third-person travel, swimming, interiors, interactions, driving and flying. Finish motion, passengers, effects, weather, lighting, spatial sound, music, speech and volume settings. Verify transitions between the map, a room, a vehicle and the ground.
- **Reserve · 83.** Build on the same wildlife rules. Add stocking, grazing and recovery, inherited traits, persistent groups, rivalries, sleep and records. Check the ecosystem at 1,500 animals.
- **Story and survival · 94, 81.** With owner movement and animal behavior in place, restore employee conversations, clues, the journal, The Chase and Moby. Add survival needs, inventory, shelter and nights using the same island and wildlife.
- **Scenarios and records · 82, 95.** Restore all six exercises and five missions, including playable animals, the editor, briefings, restrictions, win, loss, retry, best times and achievements. Respect the shipping save rules for each mode.

**Pass when** every shipping mode can be entered and completed or continued under its own rules. Profile awards survive restart, unlock once and respect sandbox and scenario boundaries. Use the [scenario list](engine-parity.md#animals-owner-and-modes) as the checklist.

## 5 · Make standalone saves reliable

**Items 86 and 84.** Design the save format around the Zig game. Keep its profiles and save locations separate from the shipping game's files. Apply these checks as each system lands.

1. Save active work, world state and player progress in each mode that supports saves. Reload and compare the result with uninterrupted play.
2. Interrupt a write, try a damaged file and recover the last usable slot. Reject unsupported formats clearly without altering the input or replacing a working save.
3. Build a playable showcase directly in Zig. Use it to check that the world continues to operate after reload.

**Pass when** standalone players can save, quit, resume and recover their progress reliably. A fresh start for players coming from the shipping game is acceptable.

**Optional legacy import · item 96.** The [offline converter](handoffs/engine-import.md) writes verified standalone copies. It is separate from the game and release requirements. See the [mechanics audit](engine-mechanics.md) for gameplay differences.

## 6 · Qualify a release candidate

**Items 97 and 84.** Try the risky builds early. Final qualification uses the actual release packages with finished art, audio and gameplay.

| Target | Acceptance |
|---|---|
| Performance | Aim for 60 fps on Medium on dellpc and at least 30 fps on Low on mjapc with Matt's authorization. Measure first person and overview, frame times, 1% lows, spikes over 33 ms, memory and load time. Include 4× speed with 1,000 guests in a park and 1,500 animals in a reserve. Report simulation throughput separately. |
| Desktop | Linux, Windows and macOS builds install, launch, play, save, reload and exit on clean systems. Include required libraries, platform shaders, fonts, notices, music and voices. Check input, display changes, case-sensitive paths and writable profile locations. |
| Browser | Prove a small playable build early with rendering, input, sound, local persistence and save transfer. Maintain the [existing edition](web-build.md) with 128- and 192-cell islands, desktop-only messaging for larger parks and text in place of voice clips. Check browser storage, memory and the documented upload limits again before release. |
| Upgrade and recovery | Launch with standalone profiles, exchange native saves across platforms, interrupt a write and restore the last usable slot. Rehearse reinstalling the previous build without rewriting newer saves. |

**Pass when** each target has a reproducible package, a recorded result and no unresolved blocker involving progress loss, missing features, performance or distribution rights. A Linux preview alone leaves this milestone open.

## 7 · Release transition

1. **Complete on dev.** The full shipping source is preserved on [shipping/godot](versions.md). DP-Zig v2026.12.17+gaf78a923 removed the old project, extension bindings, scripts, resource metadata and build steps. DP-Zig v2026.12.17+g4b3f52c5 moved the [local kernels](kernels.md) into the game tree.
2. With release approval, promote the standalone candidate, verify launch, native saves and continued play on each channel, then check reported regressions. Stop rollout for save loss, repeatable crashes or missing critical gameplay. Restore the previous package where necessary and keep new progress separately for recovery.
3. Keep the previous packages, representative saves and reference results available for comparison and rollback outside the development build.
4. Repeat the clean checkout exercise below. Confirm the packaged game has no hidden dependency on editor caches, export templates, Godot binaries or resources that only Godot can regenerate.

**Done when** a new developer and a standalone player can both complete their workflows without Godot. Historical references can stay in documentation and version control.

## Parallel work toward the release

### Make the content and build process independent

This work spans several backlog items. Give the content pipeline its own delivery alongside gameplay so the final packaging step has a clean input.

| Starting dependency | Replacement | Evidence |
|---|---|---|
| GDScript tables | [Neutral catalog](../data/source.json), rig data and [compiler](../data/export.py). | Matched shipping values and order. A disposable $321 ticket price affected a new park. A saved park kept $300. |
| Scene and HUD exporters | [Editable sources and independent art tools](handoffs/engine-art.md) regenerate 299 entries, room contents, geometry, target meshes and font and office art. | Two identical camera views through both packs matched byte for byte. Desktop package checks reject missing art. |
| Host-captured tests | [Manual clean build jobs](../.github/workflows/standalone.yml) start with the committed inputs. The shipping suite keeps the old comparison isolated. | The CLI builds without SDL or the HUD. The separate viewer run checks the normal paying park and Day 13 with the private software driver. |
| Platform exports, credits and captures | [Desktop](standalone-desktop.md) and [browser](standalone-web.md) have local packaging commands. Use the shared notices tool and the viewer’s own photo options. | Windows builds launched under Wine. Browser and Linux exchanged actual playable saves. Native Windows and Mac checks are outstanding. |

**Clean checkout exercise.** Use an empty build cache, the documented Zig and platform SDKs, and only declared source inputs. Exclude the Godot installation, project, scripts, imported resources and previous generated packs. Regenerate data, art and notices, build both Zig executables, run the normal park, package it and launch it with real assets from outside the checkout. Repeat on each release target. Run this once before switching and again after cleanup.

### Keep Geonomos independent of the release schedule

- **Dinosaur Park** owns the world rules, prices, species, progression, content, screens, save schema, migrations and platform delivery. **Geonomos** can provide reusable primitives behind a one-way import boundary. It must build and test without game data or private assets.
- Keep the [integration ledger](handoffs/geonomos.md) authoritative. The tested RNG revision is a candidate. Keep current production dependencies and shared code intact. Flag any proposed change to `src/kernels/rng.zig`, Zig 0.17.1 or native imports before integration.
- Evaluate one module at a time. After RNG, compare storage ownership and job ordering, then spatial queries and navigation on edited maps, then terrain and rendering. Evaluate generic time, save containers, UI and audio separately as their interfaces stabilize. Audit licenses before moving anything into a distributable core.
- For each candidate, pin both revisions, build without a fallback, compare a real standalone park across a save and worker change, check viewer agreement, measure cost and name the rollback revision. Recheck the old host only if shared production changes affect it. Record approval separately before any production switch or shared-code removal.

**Independence rule.** A delayed or rejected engine module does not delay the standalone game. Keep using the proven local implementation. A successful library comparison does not close a gameplay milestone.

## How to judge progress

At each delivery, update the [feature inventory](engine-parity.md) and link the example save, result or playthrough in its handoff. Track three facts separately for each feature — the rule runs in Zig, the player can use it, and the released package can reproduce it. Keep focused checks small. Reuse the same connected park for each milestone and reserve the larger replay and hardware runs for changes that affect them.

Use the shipping price, layout, asset and behavior as the starting point. Record the before-and-after result for deliberate improvements. Investigate any unexplained difference before updating reference results. Revisit scope only for a genuine choice about feature tradeoffs, native save integrity, platform support, shared dependencies or release.
