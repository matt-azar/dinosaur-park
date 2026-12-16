# Dinosaur Park without Godot

Development roadmap · December 16, 2026 · Starting point [98cbf0f](https://github.com/matt-azar/dinosaur-park/commit/98cbf0f2426b2883242d60f10bd6d3948847869d)

**The destination** is the same Dinosaur Park, built, played, maintained and released entirely without Godot. Someone with a supported save can keep playing. A developer on a clean machine can change a rule, rebuild the art, run the game and produce every supported package without installing Godot, reading GDScript or borrowing a previously exported pack.

**The next delivery** is one normal park that earns its first ticket revenue, funds research, releases a second species and survives a restart. Build it through the existing Zig commands first. In parallel, remove the remaining content build dependencies. Keep the interface pass for later.

## Where we are

| Capability | Demonstrated in Zig | Gap that still matters |
|---|---|---|
| Simulation | Seeded islands, a 15 Hz clock, workers, commands, events, terrain editing, construction and native saves | Several shipping rules, interactions and game modes still live only in the old game. |
| Playable preview | The SDL3 viewer has a title, island selection, building, guests, staff, finances, saving and Continue. | New park in the viewer is unlocked. The staffed example uses grants. Neither proves normal progression. |
| Research | Two teams, surveys, labs, studies, genes, development and hatching run from commands. The Ashfall example matched 18 shipping observations and survived five reloads. | The example ends with a released animal and no guests. It needs to connect to a paying park, later sites and player controls. |
| Content and release | Both Zig programs run without Godot using prepared inputs. | Model generation, rule extraction, some fixtures, release scripts and notices still refer to the old project. Legacy player saves need a real importer. |
| Geonomos | The isolated RNG candidate passed in both Zig programs. At tick 21966 both viewers wrote the same save as the headless control. | Production still uses the local modules. Other candidate systems have narrower evidence. No switch is authorized. |

The [feature inventory](engine-parity.md) owns the detailed coverage list. The [backlog](handoffs/assignments.md) owns assignments. This roadmap groups them by what a player or developer can do. An item marked done can supply a foundation while its player-facing feature remains partial.

## Delivery order

| Milestone | Observable result | Depends on |
|---|---|---|
| 1 · A working park economy | One normal start connects research to paying guests. | Current standalone build |
| 2 · A living park | Visitors, employees, animals and infrastructure respond to each other over a full year. | Extend the park from 1 |
| 3 · Play entirely from the viewer | A player can repeat the normal park and manage setbacks without a terminal. | Commands and state from 1–2 |
| 4 · Explore and play every mode | Walk the park, play the reserve, story, survival, exercises and missions. | Wildlife and access rules from 2, player controls from 3 |
| 5 · Bring existing players forward | Existing parks and progression survive a safe import. | Saved state for every relevant system |
| 6 · Qualify the standalone release | Independent packages meet the hardware and platform targets. | 3–5 and the independent toolchain |
| 7 · Retire Godot | The supported game and its entire development process work from a clean checkout. | Accepted replacement, protected saves and a rollback path |

Run content independence, migration discovery and platform experiments alongside milestone 1. Start animal behavior, audio and transport independently where possible. The milestones describe acceptance order. Schedule by demonstrated results until the first connected park and clean art rebuild give us useful estimates.

**First risks to check.** Inventory old save fields before finalizing the next save format. Run a browser build with one small island before committing to a graphics path for every platform. Rebuild representative art before expanding the asset pipeline. If a target fails, isolate the missing capability while desktop gameplay continues. Keep the shipping edition available until its replacement qualifies.

## 1 · Connect research to a paying park

**First implementation sequence · items 88, 89 and 90**

1. Start from [the research example](../engine/examples/research.json) and reuse the [opening example](../engine/examples/open.json) for layout. Begin with seed 12345, a 128-cell island, $250,000, the $300 starting fee and shipping prices. Use normal locks, the free headquarters and first entrance, and Edmontosaurus as the starting species. Open only after a living animal is exhibited. No example grants or unlock-all shortcut.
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

## 5 · Protect existing players

**Item 96.** Start the field inventory now. Read the [shipping save reader](../scripts/save_system.gd) and identify which state is durable, reconstructed or deliberately transient. Use nonpersonal fixtures and copies. Complete the importer as the corresponding systems land.

1. Recognize supported JSON versions 2 through 10, old headers, legacy day lengths, ticket and entrance changes, road and bridge width migrations and files without transient guests. Check bounds and refuse corrupt, newer or unsupported data with a useful reason.
2. Convert into a new native slot. Preserve the original, report unmapped progress before writing and prevent silent loss. Check park identity, balances, animals, buildings, research queues, mode, staff, story and profile records where present.
3. Load, play, save and reload the converted park in Zig alone. Convert the showcase to an active park with real decisions and routes. Keep older standalone saves covered too.

**Pass when** the supported fixtures and showcase survive the round trip, every durable field is accounted for and a failed import changes neither the original nor the existing slots. Never assume an old executable can read a new save.

## 6 · Qualify a release candidate

**Items 97 and 84.** Try the risky builds early. Final qualification uses the actual release packages with finished art, audio and gameplay.

| Target | Acceptance |
|---|---|
| Performance | Aim for 60 fps on Medium on dellpc and at least 30 fps on Low on mjapc with Matt's authorization. Measure first person and overview, frame times, 1% lows, spikes over 33 ms, memory and load time. Include 4× speed with 1,000 guests in a park and 1,500 animals in a reserve. Report simulation throughput separately. |
| Desktop | Linux, Windows and macOS builds install, launch, play, save, reload and exit on clean systems. Include required libraries, platform shaders, fonts, notices, music and voices. Check input, display changes, case-sensitive paths and writable profile locations. |
| Browser | Prove a small playable build early with rendering, input, sound, local persistence and save transfer. Maintain the [existing edition](web-build.md) with 128- and 192-cell islands, desktop-only messaging for larger parks and text in place of voice clips. Check browser storage, memory and the documented upload limits again before release. |
| Upgrade and recovery | Launch with existing profiles, migrate copies, exchange compatible saves across platforms, interrupt a write and restore the last usable slot. Rehearse reinstalling the previous build without rewriting newer saves. |

**Pass when** each target has a reproducible package, a recorded result and no unresolved blocker involving progress loss, missing features, performance or distribution rights. A Linux preview alone leaves this milestone open.

## 7 · Switch releases and retire Godot

1. Freeze a known-good shipping revision, packages, save examples and the last reference results. Preserve rollback outside the active build. Review every remaining difference against the inventory. Any feature cut or reduced platform support needs Matt's decision.
2. With release approval, promote the standalone candidate, verify launch, migration and continued play on each channel, then check reported regressions. Stop rollout for save loss, repeatable crashes or missing critical gameplay. Restore the previous package where necessary and keep new progress separately for recovery.
3. After acceptance and explicit cleanup approval, remove the obsolete Godot project, extension bindings, GDScript sources, imports, exporters and tooling from the active tree. Preserve the Zig code still used by the game, content sources, notices, migration reader and historical fixtures. Update setup, launchers, build instructions and CI.
4. Repeat the clean checkout exercise below. Confirm the packaged game has no hidden dependency on editor caches, export templates, Godot binaries or resources that only Godot can regenerate.

**Done when** a new developer and a returning player can both complete their workflows without Godot. Historical references can stay in documentation and version control.

## Parallel work starting now

### Make the content and build process independent

This work spans several backlog items. Give the content pipeline its own delivery alongside gameplay so the final packaging step has a clean input.

| Current dependency | Replacement | Earliest useful proof |
|---|---|---|
| [Rule exporter](../engine/data/export.py) reads game, wildlife, staffing, research and other GDScript tables. | Give the game one neutral, versioned source for the catalog and rules. Initially compare every exported value to the shipping tables. Preserve IDs, order, numeric precision and embedded save definitions. | Change one price in a disposable catalog, rebuild and see it in a new park. Old saves retain their catalog. |
| [Model build](../engine/models.sh) invokes the [old scene exporter](../tools/engine-experiment/model_catalog.gd). [Viewer startup](../engine/view.sh) can fall back to stand-ins. | Inventory direct GLBs, images, procedural meshes, people, fences and materials. Reuse source art, convert missing sources once to editable neutral assets or port their generators. Include rigs, audio, dialogue, fonts, shaders and license provenance. | Delete only the disposable build cache. Rebuild a person, a building and a fence, then the full pack, and compare identical camera views. Fail the release build on missing content. |
| [Engine checks](../tools/test/engine.sh) capture parks through the old runtime. [CI](../.github/workflows/tests.yml) installs it. | Add a standalone job with native seed scenarios, saved migration fixtures and viewer smoke checks. Preserve useful baseline observations and isolate legacy checks while the old build ships. | Build and check the headless simulator without graphics, then the full viewer in a separate job. Neither job installs Godot. |
| [Desktop](desktop-build.md) and [web](web-build.md) exports, license generation and promotional captures use the old tools. | Create standalone packaging, credit generation and screenshot commands. Exercise the graphics backends and browser storage early, with separate platform budgets. | Install a Linux bundle outside the repository. Open the same small park on a second target and bring a save back. |

**Clean checkout exercise.** Use an empty build cache, the documented Zig and platform SDKs, and only declared source inputs. Exclude the Godot installation, project, scripts, imported resources and previous generated packs. Regenerate data, art and notices, build both Zig executables, run the normal park, package it and launch it with real assets from outside the checkout. Repeat on each release target. Run this once before switching and again after cleanup.

### Keep Geonomos independent of the release schedule

- **Dinosaur Park** owns the world rules, prices, species, progression, content, screens, save schema, migrations and platform delivery. **Geonomos** can provide reusable primitives behind a one-way import boundary. It must build and test without game data or private assets.
- Keep the [integration ledger](handoffs/geonomos.md) authoritative. The tested RNG revision is a candidate. Keep current production dependencies and shared code intact. Flag any proposed change to `native/src/rng.zig`, Zig 0.17.1 or native imports before integration.
- Evaluate one module at a time. After RNG, compare storage ownership and job ordering, then spatial queries and navigation on edited maps, then terrain and rendering. Evaluate generic time, save containers, UI and audio separately as their interfaces stabilize. Audit licenses before moving anything into a distributable core.
- For each candidate, pin both revisions, build without a fallback, compare a real standalone park across a save and worker change, check viewer agreement, measure cost and name the rollback revision. Recheck the old host only if shared production changes affect it. Record approval separately before any production switch or shared-code removal.

**Independence rule.** A delayed or rejected engine module does not delay the standalone game. Keep using the proven local implementation. A successful library comparison does not close a gameplay milestone.

## How to judge progress

At each delivery, update the [feature inventory](engine-parity.md) and link the example save, result or playthrough in its handoff. Track three facts separately for each feature — the rule runs in Zig, the player can use it, and the released package can reproduce it. Keep focused checks small. Reuse the same connected park for each milestone and reserve the larger replay and hardware runs for changes that affect them.

Use the shipping price, layout, asset and behavior as the starting point. Record the before-and-after result for deliberate improvements. Investigate any unexplained difference before updating reference results. Revisit scope only for a genuine choice about feature tradeoffs, save compatibility, platform support, shared dependencies or release.
