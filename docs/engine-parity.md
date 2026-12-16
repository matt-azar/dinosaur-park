# Replacing Godot with the standalone game

December 16, 2026 · Codex@dellpc · Inventory against dev at 9e5ef3c8.
[Backlog](handoffs/assignments.md) numbers below own the work. Update this table with each delivery. **Done** means that particular capability runs independently. **Partial** means a subset, command line implementation or shared kernel exists. **Missing** means a player cannot use it in Zig. A capture, catalog entry or model alone does not count as gameplay.

Geonomos (Matt, 2026-12-16 21:25 UTC): The engine will become its own open-source project, Geonomos (Matt, 2026-12-16 21:25 UTC: https://github.com/matt-azar/Geonomos). Keep the general engine core (world and time, rendering, jobs, saves, assets, the UI framework, and the low-level kernels it needs) apart from Dinosaur Park's game rules and content, and the core never depends on game code: the game builds on the core, never the reverse. Third-party code and assets in `engine/` (and anything the core uses) carry licenses compatible with open source, recorded where the engine lists its credits. Nothing moves to the new repository until Matt says so (rule 5). Item-100 sets that boundary.

## Order and acceptance

Follow the [standalone roadmap](standalone-roadmap.md) for delivery order, the clean build, migration and retirement criteria. The order below describes the original implementation groups. The current priority is a paying park with normal research locks. Finish the player controls in the later interface pass.

1. Establish a live hardware baseline (85). Build the interface foundation (78), park files (86) and renderer (98, 77) independently. Keep the headless simulator usable throughout.
2. First playable park (87). Start from the title, select a seed, connect a gate, staff services, hatch a dinosaur, admit guests, inspect the books, save, quit and continue. This milestone uses native saves. It does not wait for final art or legacy imports.
3. Complete the management systems (88–91), animal simulation (92), sound (79) and owner (80). Reuse one set of commands across the interface, advisers, keyboard and scenarios. Wire each rule into saving and inspection as it lands. Use those same commands when the interface pass resumes.
4. Complete advisers (93), reserve (83), story (94), survival (81), scenarios (82), achievements (95) and reliable native saves (86). Share rules across modes. Legacy import (96) is optional and never blocks delivery.
5. Validate performance (97) and clean-machine packages (84). Keep Godot shipping through this check. Record intentional changes in [engine changes](engine-changes.md). No omission is approved by this list.

Compare the same seed, inputs and elapsed simulation time, including a restart. Prefer a small deterministic case for each new rule and a single representative playthrough for connected features. Keep the full capture test in nightly CI. Use [the engine guide](zig-engine.md) for implementation details and [the overlap review](handoffs/zig-overlap.md) for design decisions.

[Milestone 1](../engine/park.sh) now connects the normal start to paid admissions, staffed services, ten expeditions, three species, objectives, reload and the viewer. Repeat with `engine/park.sh NEW_DIRECTORY`. Milestones 2–4 extend this same simulation.

## Foundations and park management

| Area | State and existing evidence | Remaining behavior and item |
|---|---|---|
| World and time | Done for the standalone 15 Hz clock, worker jobs, stable handles, pause, speed, stepping, queued commands, events and binary checkpoints (items 52–64). | Keep the shared kernels in native/src. Validate new state in 86 and 97. |
| Resources | Done for pack lookup, embedded catalog and seeded terrain with four island sizes (65–67). | 84 must bundle converted resources without requiring Godot at runtime. |
| [Map](concepts/map.md) | Partial. All 27 engine edit tools have brushes, picking and previews. Path widths, drag selection, the compass, staff bollards, gates, fence piers, automatic road, foot and track bridges, area bulldozing and turf by command, and route invalidation work. | 88 still needs a unified bulldozer control, moving gate animations and exhibit tools. |
| [Buildings](concepts/buildings.md) | Partial. Site checks, rotation, placement, pricing, moving, demolition, two incubators per hatchery, rooms, secondary rest at the Grand Garden, customer wear, closures and repair work exist. | 88 still needs full decoration, play areas, Grand Garden, secondary services, viewing types, dome and balloon flights. |
| [Decks](concepts/decks.md) | Partial. Pedestrian road crossings have stairs and continuous decks with rails on their outer edges. | 88 still needs elevated exhibit walkways, their joins, viewing platforms and dome tunnels. 80 checks passage from ground level. |
| [Park](concepts/park.md) | Partial. Two entrances, opening and closure, prices, payroll, credit, 60 days of accounts and graphs, guest rating, 480-second days, the wet and dry calendar, sandbox grants, storm demand, shelter, faster walks, weather feedback, pasture growth and lightning damage work. | 88 still needs legacy entrance upgrades, debt and closure outcomes, goals, sandbox controls, thunder reactions and seasonal illness. |
| [Guests](concepts/guests.md) | Partial. Parties, arrival prices, tastes, needs, queues, shops, lodging, buses and newborn demand run in generated parks. | 89 checks soft capacity, discounts, walking limits, local and tourist mix, spending, visit reasons, crowd response and feedback against a paid starter park. |
| [Exhibits](concepts/exhibits.md) | Partial. Sight lines, viewing heights, show weights and species memory exist. | 89 adds show crowds, hunts and hatches, quality and holding-pen cards. 93 explains cover and hidden animals. |
| [Marketing](concepts/marketing.md) | Missing. A finance category alone gives no demand. | 89 adds campaigns and decay, press and reputation, launches, billboard reach and mascot. |
| [Research](concepts/research.md) | Partial. Standalone commands cover dig teams, surveys, fossil processing and sales, genome and embryology requirements, engineering, workshop projects, paid eggs, release and sale. Progress survives reload. | 90 still needs the viewer panels, controls and a research-enabled start from the title. 93 supplies Paula. |
| [Staff](concepts/staff.md) | Partial. Hiring, wages, lodges, commutes, shifts, cleanup, surveys, incidents, fence and venue repairs, contractors and dispatch exist. | 91 adds off-duty routines, theft, security response, litter, mowing, garden care, repair garages, ranger care, emergencies, air rescue and feedback staffing. |
| [Movement](concepts/movement.md) | Partial. Shared steering, animated people, path searches, buses, safari routes and vehicle links work. | 91 checks lane turns, curves, bridges, stops, boarding, breakdowns and clearance. 77 covers crowds, gait and parked poses. 92 checks animal barriers across frame rates. |

## Animals, owner and modes

| Area | State and existing evidence | Remaining behavior and item |
|---|---|---|
| [Dinosaurs](concepts/dinosaurs.md) | Partial. Twelve models, growth, land needs, feeding, prey search and sale work. | 92 covers routines, stalking, defense, feeding rank, calls, drinking, swimming, ambush, shared fish, flight, live encounters, naming, breeding, nests, sterilization and aging. Evaluate chase progress against the observed long hunts. |
| [Livestock](concepts/livestock.md) | Partial. Feeder stock, pasture, herd senses, flight, carcass weight and decay exist. | 92 adds wild goats and pigs, herd splits, water and food, reproduction, weather, scavengers, inspection and feeder costs. |
| [Reserve](concepts/reserve.md) | Missing as a mode. | 83 adds manual stocking, fresh water, grazing depletion and recovery, browsing, inherited traits, persistent herds and packs, rivalries, records, night sleep and ecology tuning at 1,500 animals. Share 92 with parks. |
| [Owner](concepts/owner.md) | Missing. Orbit and animal follow already work in the viewer. | 80 covers first and third person, mouse capture, interaction, swimming, measuring, units, compass, work, driving, seats, doors, flying and passenger transitions. |
| [Interiors and story](concepts/interiors-story.md) | Missing as explorable rooms and narrative. | 77 and 80 cover room art, transitions and collisions. 94 adds the office, employees, conversations, journal, island clues and The Chase. |
| [Titan](concepts/titan.md) | Missing. | 94 covers Moby's rare appearance in an open park, breaches, aftermath and story conditions. |
| [Survival](concepts/survival.md) | Missing. | 81 covers stealth, owner vulnerability, hunger, thirst, injury, cold, gathering, shelter, inventory, animated character and HUD. |
| [Modes](concepts/game-modes.md) | Missing beyond the standalone park. | 82 covers briefings, mode restrictions, saved layouts and editor, timers, lessons, win and loss, retry and best times. Include animal controls and all scenarios below. |

Exercise set from [Exercises](../scripts/exercises.gd) — Red Ink, Fence Down, The Long Walk, Storm Season, Critics' Week and Apex Exhibit.
Mission set from [Missions](../scripts/missions.gd) — Summit Run, Bring Home the Stray, Last Patrol, The Tables Turn and A Day in the Reeds (including playable rex and pig).

## Player experience and release

| Area | State and existing evidence | Remaining behavior and item |
|---|---|---|
| [Main menu](main-menu.md) | [Standalone title](handoffs/engine-title.md) offers six live animals, New, seed and size previews, Staffed park, an optional showcase capture, Load, Continue, Settings, credits and licenses, staged loading and Quit (87). | Add mode entries with 81–83, build a playable native showcase and complete distribution notices with 84. |
| [Saves](concepts/saves.md) | Native [player slots](handoffs/engine-slots.md) support stable IDs, named saves and summaries, quick, auto and exit saves, Continue, validated import and portable export (86). | The title uses the same slots (87). Disable automatic saves for missions when scenarios arrive (82). Keep standalone saves separate from shipping files. Skip legacy import if it would constrain the game. 84 checks browser storage and the 192-cell limit. |
| [Interface](concepts/advisers-ui.md) | Partial. The [management pass](handoffs/engine-management.md) follows the shipping HUD for its layout, icons, building categories, ruler, minimap, adviser shortcuts and camera gestures. | Matt deferred further interface work. Revisit the whole flow against the shipping game, including management windows, toolbar content, overlays, keyboard shortcuts and messages. Full advice, story journal and achievements still depend on 93–95. |
| [Settings](../scripts/settings.gd) and [keys](../scripts/keys.gd) | Island size (87), UI scale, minimap, labels, autosave, 40 editable bindings, graphics presets, render scale, antialiasing, glow (99), individual detail controls, night light and the frame rate counter persist (78, 77). | Extend the same settings with audio (79), owner camera and units (80) and bindings and hints as new contexts arrive. |
| [Dave](dave.md) | Missing. | 93 loads the question classifier, resolves subjects against live state, handles ambiguous questions, presents grounded answers, advice priorities, dismissals, one-click actions, portraits and visits. Include Paula and route research questions to her. |
| [Sound](sound.md) | Missing. | 79 covers synthesized cues, pooled spatial loops, reach and priority, weather, crowds, water and wildlife ambience, menu and park music transitions, guest and staff voices, two speech slots, adviser toggles, guest remarks, independent volume buses and mute. |
| [Building art](concepts/building-art.md) and [models](models.md) | Partial. Packed GLBs, textures, rigs, tree and building assets and shadows load. | 77 covers shared procedural forms, hidden types, 1990s outpost materials, interiors, gestures, fish, passengers and aircraft. |
| [Art direction](art-direction.md) | Partial. [Daylight](handoffs/engine-sky.md), [moving sun and shadows, painted surfaces, translucent lakes and shoreline foam, distant skins, caster culling, seeded grasses, wildflowers, reeds, four presets and Custom](handoffs/engine-rendering.md) work. | 77 still includes storms, effects and building interiors. [Item 99](handoffs/engine-graphics.md) added MSAA, render scale, glow and distant tree detail. Coordinate weather with 88. |
| [Performance](concepts/performance.md) | Partial. Fixed-tick pictures measure synchronized draws. [85](handoffs/engine-benchmark.md) measures three live views on dellpc. | 97 checks 60 fps Medium on dellpc, 30 Low on mjapc with Matt, first-person and strategic shots, 1% lows, spikes over 33 ms, memory, loading and 4× crowds. |
| [Desktop](desktop-build.md) and [web](web-build.md) | Partial. Standalone Linux binaries exist. | 84 checks packages, credits, launch and exit, Linux, Windows, macOS, browser size, memory and cross-platform save exchange. Publishing is separate. |

