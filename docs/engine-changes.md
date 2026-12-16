# Engine changes from the Godot game

The standalone Zig engine (`engine/`, [docs/zig-engine.md](zig-engine.md)) is the game's future: Matt, 2026-12-16 17:15 UTC, "I want the engine to eventually replace godot completely", and 17:17 UTC, "I want codex to have the freedom to make the game better at its discretion rather than constraining it to fit the current game".

So in the engine, Codex may keep the engine's design where it judges it better than the Godot game's, and may redesign mechanics it thinks are weak. This file is how Matt keeps the last word: every deliberate difference from how the Godot game looks or plays is listed here, in the push that makes it, so he can veto any of them.

## Guardrails
- No feature of the current game is dropped without Matt's say. The list of what the game has and where the engine stands is item-76's `docs/engine-parity.md`. Dropping or postponing a feature for good is a question for Matt (rule 5 in `docs/handoffs/assignments.md`), not a line here.
- Shared low-level Zig stays one copy in `native/src`, used by the game and the engine: the map and its queries, routes and path search, rows, the spatial index, motion kernels, RNG, jobs, the ground mesher. A better version replaces the old one there and the Godot game's `TICKS` and tests still pass.
- The picks in the overlap map (`docs/handoffs/zig-overlap.md`) are Codex's to decide. Each pick that changes behavior from the Godot game gets a line here.
- A fix of a plain bug, or making something work as its doc says, needs no line.
- The shipped Godot game keeps working on `dev` until the engine replaces it. Moving it onto engine code is optional, wherever it helps.

## How to add a change
One line each, newest last, in the push that makes the change:

`- YYYY-MM-DD · item-N · area · what is different from the Godot game, and why · commit · how to see it (a test, a flag, a picture)`

When Matt vetoes one, mark it `VETOED (Matt, date)` and write the item that puts it back. Nothing is deleted from this list.

## Changes

### Earlier island and park work

These choices were already on `dev` when this log started. They describe the current standalone parks. The shipping game still uses its own rules. See also the [overlap review](handoffs/zig-overlap.md).

- 2026-12-16 · item-67 · islands · Seeded noise places the mountain range and a freshwater basin with a gentle southern landing. This gives a new park a usable start without running Godot's erosion pass. · `2f18cfea` · Run `engine/island.sh --viewer` for all four sizes.
- 2026-12-16 · item-67 · forests · Local cover and separate per-cell random streams place trees and natural rocks. Repeating a seed reproduces the forest. · `2ce2fa34` · Create two 128-cell islands with seed 12345 and compare the saves.
- 2026-12-16 · item-68 · landscape · Smooth averages neighboring heights in a single pass. An underwater map edge must stay underwater so the brush cannot turn the surrounding sea into a lake. · `ee892a14` · Select the landscape tool in a generated park and smooth a ridge or try raising a submerged edge.
- 2026-12-16 · item-70 · construction · A building takes one to ten seconds to assemble according to its footprint, giving the player time to see each site take shape. · `3e0e5b67` · Place a headquarters and step the clock in the construction view.
- 2026-12-16 · item-70 · hatchlings · The hatchery checks for a clear site inside an exhibit when an egg starts and again when it opens. This protects animals when a pen changes during incubation. · `d416b622` · Run `engine/run.sh test` for the breached-exhibit case in `engine/construction_test.zig`.
- 2026-12-16 · item-71 · credit · A generated park can borrow up to $250,000 and pays 1% daily interest rounded up to a dollar. Borrowing lets an early park invest before ticket sales cover the cost. · `bda1e4b3` · Run `engine/economy.sh` or use the finance panel.
- 2026-12-16 · item-72 · destinations · Guests compare reachable walking distances and check the current door when a facility moves. This avoids sending them across a lake or to an empty lot. · `e45da0e5`, `1fe03840` · Inspect a party with G in the attractions example.
- 2026-12-16 · item-72 · service · Busy venues have queues and limited capacity. A disconnected party waits 15 seconds for an exit route before an escort takes them out, allowing time to repair a path. · `1fe03840` · Run `engine/visitors.sh` and inspect its service and departure totals.
- 2026-12-16 · item-73 · public transport · Bus lines group stops on a connected road network. A safari follows a circuit through usable gates and bridges, excluding dead-end spurs. Both choices keep routes drivable. · `4c35ec0b`, `405fdc6d` · Run `engine/operations.sh` and inspect the interrupted routes.

### Models and animation

- 2026-12-16 · item-74 · dinosaur stride · The viewer keeps all 65 authored limb keys on each track. Godot reduces the keys during its 30 Hz import. Keeping the original timing reduced the largest measured horizontal foot drift from 14.4 to 5.1 mm. · `b123b618` · Run `zig test --dep park -Mroot=engine/model_test.zig -Mpark=native/src/standalone.zig --test-filter 'dinosaur rigs'` at the repository root for the 484 flat and sloped cases.
- 2026-12-16 · item-74 · clothing · Captures retain a staff role and ID but omit personal profiles. Seed each uniform's colors from the worker ID so reloading a park keeps its appearance. Both advisers retain their authored palettes. · `ebc92524` · Inspect a cleaner on the demo's main path at tick 239.
- 2026-12-16 · item-74 · model materials · The standalone viewer uses one shared daylight and haze treatment for the park models, mipmaps and a 1024-pixel limit on the longest texture edge to bound GPU memory. Where the headless exporter lacks generated surface layers, it preserves their tags and uses the game's Low vertex colors. · `ebc92524` · Compare `engine/view.sh --shot demo.park --output plaza.png --camera 257,3.2,28,23,-0.42,0.54` with the same plaza in the game.
- 2026-12-16 · item-74 · fixtures · Bollards face along the paths without random yaw, for stable placement when editing. Gates use the saved open or closed position. Aircraft use their docked poses because captures have no flight positions. · `ebc92524` · Inspect the showcase balloon field and the demo track gates at tick 239.
- 2026-12-16 · item-74 · model shadows · One 2048-pixel depth map follows the camera focus. The same skin matrices drive color and shadow. Painted leaf cutouts cast silhouettes and glass transmits the daylight. Terrain and stand-ins receive no separate caster pass. This keeps shadows usable in the portable SDL viewer. · `a334d614` · Look under the trees or along the demo entrance fence at tick 239.
- 2026-12-16 · item-74 · close camera · Foreground trees fade when they block the subject, keeping their shadows. The effect ends at 36 m. The brightest model colors also roll off gently to preserve skin and fabric detail. · `98a7e43b` · Orbit through a tree while following a dinosaur with Tab, then zoom out.
- 2026-12-16 · item-74 · following · The camera interpolates with its animal and aims around three quarters of hip height. This keeps small animals framed. Hiding, boarding and changing the occupant of a slot release the camera. · `98b0a61e` · Press Tab in the showcase and step the clock.
- 2026-12-16 · item-74 · steep ground · On grades above 11%, the body eases into the slope and each foot reaches from its own hip or shoulder. Long tails lift at ridges. This reduces buried feet and keeps the gait on ordinary ground. · `3a89010f` · Inspect the first ceratopsian in the showcase at tick 239.
- 2026-12-16 · item-74 · jaw clearance · The viewer samples the authored snout and lifts the neck when the jaw would pass through a ridge. This keeps a sideways-looking raptor clear of the bank. · `033a115a` · Follow the water-side raptor in the showcase or run the dinosaur rigs test.
- 2026-12-16 · item-74 · feet · On upload the viewer moves weight below the pterosaur’s rear ankles toward each foot so its tail no longer pulls the toes underground. Each sauropod foot measures its own clearance in the rest mesh. This keeps all 76 planted soles at the showcase opening within 10 cm of the ground. The source art is unchanged. · `074d61b5` · Inspect the lakeside Brachiosaurus and Quetzalcoatlus at tick 239.
- 2026-12-16 · item-74 · wading · When a land animal heads back to shore, its feet and the follow camera track the bed until the water reaches chest height. This prevents a sudden rise to the surface. Swimmers and the simulation keep their navigation height. · `7e2e6b3b` · Inspect the second Brachiosaurus or run engine/models.sh --footing showcase.park.
- 2026-12-16 · item-74 · steep banks · A raptor walking across a steep bank now has room to raise its uphill knee and tilts the toes through the swing. The effect fades in between 40% and 60% grade. This keeps the long toes from digging into the bank. · `89cba476` · Follow showcase dinosaur 24 or check its row in the footing report.
- 2026-12-16 · item-74 · hadrosaurs · Each broad foot follows the slope under its pad, easing off at full reach. This reduces buried toes on the demo shoreline. · `617f0a26` · Run engine/models.sh --footing demo.park and check slot 3.
- 2026-12-16 · item-98 · sky · The standalone viewer makes its cloud shapes from three scales of noise in the shader. This keeps the daylight palette and shaded crowns without requiring a Godot noise texture. Cloud patterns differ between hosts. The sky stays fixed until the weather and day cycle arrive. See [measurements](handoffs/engine-sky.md).
- 2026-12-16 · item-78 · interface · Group actions on a bottom dock with paged, illustrated tools and optional labels. Offer adviser topics and keep recent events together. Use right click to place and left click to inspect or aim to avoid accidental purchases while panning. · 364c85d · Open Build, Advice and Journal in a generated park.
- 2026-12-16 · item-86 · saves · Keep quick, end-of-day and optional last-visit slots per park so playing another island leaves the first park’s recovery points intact. Confirm quick load. Export portable checkpoints, retaining visitors and their routes. · de139ec · Use F5 and F9, then Menu → Load.
- 2026-12-16 · item-77 · surfaces · Render limestone, tire marks, grass strokes and foam directly in world coordinates to keep scale continuous across terrain chunks. Let submerged models show through a late water pass. · d1efbe4 · Compare the lakeside and plaza in the showcase.
- 2026-12-16 · item-77 · graphics · Share the resident's animation between close and simplified distant meshes. Choose by projected size with separate thresholds in four presets. · 34c8fb4 and e77893e · Menu → Graphics.
- 2026-12-16 · item-77 · daylight · Follow the trading day on generated islands and keep reference captures at their original daylight for comparisons. The distant sea continues beyond the map in the sky shader. · 688910a · Look across the coast near sunset or compare the showcase to a staffed island.
- 2026-12-16 · item-77 · foliage and shadows · Place grass, wildflowers and reeds using a local seed per cell to keep plants stable after edits. Let the player adjust their range, shadows, distant detail, surfaces and night brightness independently to match the hardware. · a632f0a · Menu → Graphics, then visit the water's edge.
