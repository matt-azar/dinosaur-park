# Dinosaur Park play and command guide

The game is a Zig simulation (`src/`) with one 15 Hz clock and one save format. For [0.5.0](versions.md) Godot (`godot/`) draws it through a GDExtension host (`src/godot.zig`) as the main desktop frontend. The headless CLI (`tools/run.sh`), the standalone SDL3 viewer (`./view`, `tools/view.sh`) and the Zig browser build share the same world, interface and saves. Everything builds with Zig 0.17.1. Run `tools/standalone.sh version` to identify the revision. Use the [offline importer](import-saves.md) to convert copies of Godot 0.3.1 saves. See [what runs in Zig](zig-engine.md) and the [clean build and packaging guide](standalone-build.md).

## Play in Godot

```bash
tools/godot.sh                      # the title screen
tools/godot.sh --showcase           # open the Showcase park directly
tools/godot.sh --reserve --quality high
```

`tools/godot.sh` builds the host library (`zig build godot`), the CLI, a Showcase save and a model pack under `DINOPARK_TRIAL_DIR` (default `~/.cache/dinopark/trial`), then starts `godot/`. Use `--profile DIR` for a separate profile (the default is `profile/` in that folder), `--save FILE` for another park and `--help` for the rest. The Zig interface runs inside Godot, so the menus, panels and keys below apply unchanged. Sections that name `tools/view.sh` or `./view` describe the SDL3 viewer.

## Start an island

From the project root, choose a 64-bit unsigned seed and a size in cells. Use 128, 192, 256 (the default), 384 or 768. The park starts at tick zero with no buildings or residents. The landing is near the middle of the south shore, at column half the map size: row 7, or the first dry cell inland on the island's open land where the sea covers row 7 (it also steps past an islet or sandbar offshore, which 0.3.1 did not). A new island's ground is not leveled or cleared there, in parks, sandboxes, reserves and survival alike (Matt, 2026-12-13, restated 2026-12-19). There is one island generator. `--landing level` gives a leveled landing for tests and scripts that build at the landing, never for a player. The built-in parks (starter, Showcase and the eleven challenges) load their ground from [data/islands](../data/islands/README.md) instead of regenerating it, so the generator can change without moving their roads and buildings. A mission or exercise given another seed or size by a custom spec gets a leveled island.

```bash
tools/run.sh new 12345 128 --mode sandbox --save island.save
tools/run.sh inspect island.save
tools/run.sh route island.save dinosaur 960 2496
tools/run.sh run island.save 7200 --save tomorrow.save
tools/run.sh verify tomorrow.save
tests/island.sh --viewer
```

`new` accepts `--catalog FILE.json` or `--catalog PACK` to override the built-in game data. The save includes its definitions, so it can resume after that input is gone. A catalog may supply its own map sizes. Use `tests/island.sh` without the viewer to test all four standard sizes headlessly.

The opening and operations examples use `--mode sandbox` so they can place every building and species immediately. Omit the option for normal research rules. The viewer starts a regular park by default. For a nature reserve, use `--mode reserve` with `--stock normal`, `--stock empty` or `--stock full`.

## Open a normal paying park

Run `tests/park.sh park-run` from the project root with a new directory name. It writes a playable park and the records of its first five days. No shipping game installation, marketing, grants, borrowing or unlocked start are required. The [schedule](../data/examples/park.json) opens two habitats with separate pools. It pays for day-to-day services and maintenance, sends teams to Ashfall, releases a partially decoded Deinonychus, surveys Kestrel, expands to three teams and releases Thescelosaurus.

```bash
tools/run.sh goals park-run/park.save
tools/run.sh finance park-run/park.save
tools/run.sh research park-run/park.save
tools/run.sh visitors park-run/park.save
tools/view.sh park-run/park.save
```

`digs.save` and `raptor.save` contain the remaining orders. `park.save` is yours to manage at tick 41200 with no scheduled actions. Objectives pay once. Rewards affect cash and stay outside operating profit. The example spends heavily on early research, so inspect the daily statements before expanding.

Continue the same plan through a full wet and dry year with `tests/year.sh year-run`. It plays the opening again, compares an advertised park with one without the campaign, closes and reopens the gates, cuts and restores a road, and restarts after a lightning strike. `year-run/result` summarizes the year. Open `year-run/storm.save` to see the pending repair or `year-run/year.save` to keep managing the park.

## Research and release a dinosaur

The [research example](../data/examples/research.json) builds a lab, workshop, hatchery and enclosure. Two teams dig at Ashfall while the lab surveys Kestrel and two projects run. The lab decodes fossils automatically. Once the Deinonychus genome reaches 50%, its embryology study becomes available. The example pays for that study, incubates an egg and releases the hatchling.

```bash
tools/run.sh new 12345 128 --save research-start.save
tools/run.sh commands research-start.save data/examples/research.json 21951 --save release.save > research.jsonl
tools/run.sh research release.save
tools/run.sh finance release.save
tests/research.sh
```

Use `{"expedition":"ashfall"}`, `{"study":"survey_kestrel"}` and `{"project":"engineering"}` as command actions. The research report lists IDs, prices, active jobs, lab progress, fossil inventory, genomes and the reason each species can or cannot hatch. In the viewer, open **Paleontology** to send teams out, review genomes and start studies. The locked hatchery row links to the missing genome. Open **Engineering** for development. Both panels show the requirements and prices before purchase. A saved park can continue in either standalone executable.

## Build and open a park

Use the fresh island from the first example. The [opening script](../data/examples/open.json) levels a site, makes a freshwater pool, fences a habitat, builds a headquarters and hatchery, releases two dinosaurs and connects visitor facilities.

```bash
tools/run.sh commands island.save data/examples/open.json 1000 --save open.save
tools/run.sh buildings open.save
tools/view.sh open.save --save visit.save
tests/construction.sh --viewer
```

Assembly takes one to ten game seconds. Each finished hatchery incubates two eggs at once, normally for 30 seconds each. **Hatch on map** and the original `hatch` action reserve a site at purchase. Select clear, dry ground inside an exhibit. The hatchery checks again when releasing the animal. Removing a fence or blocking the spot can cause a `hatch_failed` event. The first entrance requires a finished headquarters and a living dinosaur in an exhibit. It opens on completion if both conditions still hold. Put a path from the entrance to the front of each guest service. The inspector shows the access cell, gate connection, service, completion time and any egg.

Choosing a terrain brush or building keeps your current view. Use **Ctrl + wheel** to zoom while editing.

In the viewer choose a category at the bottom and select a building. The gold front turns to meet the path or road. **R** cycles through suitable turns. For a Food Stand or Restaurant use the kitchen buttons or wheel to change the design. **Ctrl + wheel** zooms. Confirm with right-click or **Enter**. For a viewing dome, place the entrance beside a path, then choose a new site or click a standing dome within 30 tiles to add just the entrance. Select a building to inspect or move it. **X** activates the bulldozer. Open **Park & Tickets** to close or reopen the gates. **Escape** backs out of the tool.

The same actions work in scripts. Use absolute tick numbers and one action per request. Construction uses the minimum corner of the footprint. Rotation runs from 0 through 3 and turns the front from +Z through +X, −Z and −X.

| Action payload | Result |
| --- | --- |
| `{"build":{"type":"park_hq","x":54,"z":9}}` | Reserve a lot by catalog ID. For `food_stand` and `restaurant`, `food_theme` accepts `juniper`, `tidewater` or `orchard`. A `viewing_dome` requires a `door` with coordinates and rotation. To add an entrance to dome 13 use `{"build":{"type":"dome_entrance","dome":13,"x":52,"z":26}}`. |
| `{"hatch":{"species":"edmontosaurus","x":62,"z":37}}` | Incubate and automatically release at the reserved location. |
| `{"incubate":{"species":"edmontosaurus"}}` | Pay the species cost and start an egg without reserving land. |
| `{"release_hatchling":{"species":"edmontosaurus","x":62,"z":37}}` | Release one waiting animal. A failed placement leaves the animal available. |
| `{"sell_hatchling":{"species":"edmontosaurus"}}` | Sell one waiting animal for its catalog sale share, currently 10%. |
| `{"relocate":{"id":6,"x":62,"z":17,"rotation":1}}` | Keep the same ID and move the lot. |
| `{"demolish":11}` | Remove one building for half its price. A dome and its entrances are separate lots. |
| `{"open":false}` | Close the park. Set the value to `true` to reopen. |

For the shipping game's two-step workflow use `incubate`, then look for `hatchling_ready` or the `READY` lines in `park buildings`. Waiting hatchlings free the incubators immediately, survive reloads and stay out of the world until released. Open **Dinosaurs** in the viewer to incubate, release or sell. Confirm a sale on the same animal. A released animal keeps the genome fraction that set its lifespan.

Construction needs an island created with `new`. Captures from Godot lack building identities and incubation records.

### Weather and the calendar

Wet and dry seasons last 12 days each. Eaten grass grows back only in the wet season and takes 12 of its days from bare to full. Leaves, fruit and fish recover all year, from 1.6 times the average rate in mid-wet season to 0.4 in mid-dry season. In reserves and survival, lakes and ponds fall in the dry season, up to 1.5 m, and storms refill them. Small ponds dry up for a while. The sea stays put, and so do all lakes in parks and missions. The forecast issues a warning 25 seconds before a storm. Above half intensity guests hurry, seek shelter and report exposure. Arrival rates drop to 55% in ordinary storms and 30% in severe storms. Shelters and resort lobbies are free. Check `storm_factor` and individual `soaked` seconds with `park visitors`. In both, woods spread and shrink too. Trees seed the open ground around them, and grazers keep plains clear by eating the seedlings and saplings. Trees die of old age, faster in a drought.

Lightning can damage a fence and repeated damage can open a breach. Drag a fence over damaged sections to patch them at $30 each. A maintenance crew handles breaches first, broken buildings second and weakened sections third. The original fence type and hand gate survive a storm.

## Run the park's finances

```bash
tools/run.sh finance open.save
tools/run.sh prices open.save
tests/economy.sh --viewer
```

A `line` command follows the shipping path, road or tour track drag. For example, `{"line":{"tool":"path","x":60,"z":8,"to_x":60,"to_z":27,"width":2}}` plans the crossing before charging for the work. It goes along X then Z if both coordinates change. Paths can pass over roads or cross at street level when stairs do not fit. The drag builds usable portions on dry land even when an entire gap cannot be bridged. Raw `edit` rectangles still require the exact footprint.

Use `{"bulldoze":{"x":50,"z":14,"width":4,"depth":2}}` to clear an area. A single cell removes a bollard before its path and a path before the road beneath. Add `"edge":"x"` or `"edge":"z"` for a particular fence. Buildings require a separate `demolish` command for the half-price refund. Entrances can only be moved.

**F6** opens the finance panel on a generated island. **Tab** or **Backspace** selects a ticket, concession, service or item. **+** and **−** adjust it. **L** borrows $10,000. **P** repays up to $10,000. Use **F6** or **Escape** to return to your park. The daily `stars` in `finance` is the time-weighted public rating, omitted for an unrated day.

| Script action | Effect |
| --- | --- |
| `{"price":{"key":"entrance","value":325}}` | Set the adult ticket in whole dollars. |
| `{"price":{"key":"child","value":0.5}}` | Set the share of the adult fare for a child. The `senior` key works the same way. |
| `{"price":{"key":"souvenir_shop/plush","value":45}}` | Change a price in every store of the same type. Use `prices` to find keys, usual prices and fair prices. |
| `{"price_study":"souvenir_shop"}` | Ask a Guest Services Office to study the fair price of a building type, or of the ticket with `entrance`. It takes one surveyor half a day. Each office does one study at a time. |
| `{"grant":10000}` | Add a sandbox grant of $10,000, $100,000 or $1,000,000. Grants affect cash and stay separate from operating income. |
| `{"borrow":10000}` or `{"repay":1000}` | Draw on or repay the standalone credit line. The limit is $250,000. Each day closes with 1% interest on outstanding debt, rounded up. |
| `{"sell":{"kind":"dinosaur","index":0,"generation":1}}` | Sell a living dinosaur in an exhibit for the catalog share of its hatch cost. Use the current handle. |

The starting balance is $250,000 in the default catalog. The first entrance and headquarters are free. New paths, roads, fences, gardens, buildings, eggs and other improvements cost money. Edits charge the additions left at the end of a batch, including each changed terrain vertex once. Demolishing a building returns half its catalog cost. A failed release returns the egg cost.

The `finance` report shows projected end-of-day charges, current activity, lifetime totals and up to 60 days of history. It separates operating profit from the change in cash. Expenses at closing can push the park into debt. New paid projects require available cash. A normal day lasts 7,200 ticks. Actions scheduled at tick 7,200 affect day two.

## Follow visitors

The [larger example](../data/examples/attractions.json) builds a park on the same fresh island as the first example. A $100,000 sandbox grant helps pay for nine dinosaurs, a resort, a maintenance workshop, two ponds, shops, a museum, raised viewing areas and a safari circuit. Allow time for word of mouth and arrivals. The first entrance opens before the first family is due.

```bash
tools/run.sh commands island.save data/examples/attractions.json 7405 --save busy.save > visits.jsonl
tools/run.sh visitors busy.save
tools/run.sh finance busy.save
tools/view.sh busy.save --save evening.save
tests/visitors.sh --viewer
```

Press **F8** and choose a guest to follow. **Tab** and **Backspace** cycle through parties. **N** changes the selected person in a party. **F8** or **Escape** restores the previous camera. The panel shows their current plan, admission, spending, needs, opinion and remaining shared budget. An amber ring marks them when visible.

`visitors` reports attendance, demand, room bookings, revenue by venue, active parties and each person's review. Admissions and departures count people. Queue, purchase, sighting and service counts refer to party decisions. A new sighting counts a species once per party. Price changes affect future purchases. The inspector, admission desk and ledger use the same prices.

Closing the gates stops arrivals immediately. Day guests finish any service in progress and walk out. Families with rooms stay until their paid visit ends. Move or demolish a busy venue after it empties. A cut path prompts a new route. A party with no exit waits 15 game seconds for repairs, then leaves with an `escorted` event.

## Run staff and vehicles

Walk up to a bus shelter and look at the map above the left end of the bench. It is a small map of the park, with north at the top and east to the right whichever way the shelter faces, as on the minimap. It shows the ground, water, paths, roads, buildings and fences. The red pin marks your stop. Each stop in service has a ring in its line's color, and a gold bus shows each bus where it is now on the roads. The map updates when the park or the routes change. If no lines are running, the park, the stops and the pin remain.

Start again from the fresh island above. The [operations park](../data/examples/operations.json) includes staff housing, a bus depot, two stops, a tour station and a clinic. The [dispatch example](../data/examples/dispatch.json) applies to this layout after the first 1,100 ticks. The park keeps the remaining hatchery orders.

```bash
tools/run.sh commands island.save data/examples/operations.json 1100 --save staffed.save > setup.jsonl
tools/run.sh commands staffed.save data/examples/dispatch.json 1210 --save patrol.save > calls.jsonl
tools/run.sh operations patrol.save
tools/view.sh patrol.save --save shift.save
tools/run.sh events patrol.save 9790 --save rounds.save > rounds.jsonl
tools/run.sh operations rounds.save
tests/operations.sh --viewer
```

Press **F7** in a generated park. **Tab** and **Backspace** change departments. **N** follows the next worker. **+** fills a vacancy and **–** dismisses one worker. **F7** or **Escape** returns to the previous camera. The operations report lists wages, occupancy, shifts, work orders, seats and distances traveled. Headquarters and laboratory appointments are permanent. Clinics pay their own medics. Busy crews and occupied vehicles finish their work before you can remove their post.

Mechanics, security officers and medics can park at the curb nearest the door and walk the rest of the way to a call. The staff panel shows when they are walking to work, escorting a patient or returning to their vehicle. If a post has only pedestrian access, the employee can set out on foot from there. A medic on foot treats the patient at the scene. A medic with a buggy can escort a critical patient back to it. Animal recovery and fence work can still go off road, and field vehicles can cross a footpath.

A call's response deadline runs until a crew reaches the job. Time spent guarding, repairing or delivering does not count against it, so only unstaffed jobs and stalled outbound trips expire. A repair blocked by a person, animal or vehicle is retried without a bill. A returning truck takes a nearby breach. A guard can carry a sleeping escapee up to three cells clear of a breach and keeps guarding if no safe spot exists. A dead or removed animal cancels its call. Families on a path step aside for vehicles, and opposing crews pass or detour. A ranger enters the patient's own exhibit, with the same access rule for the player's jeep.

Use an absolute tick and one of these actions in a command script. A staff count sets the total for that department across all completed buildings. Get lot numbers with `buildings` and current resident handles with `inspect`.

| Action | Effect |
| --- | --- |
| `{"staff":{"role":"cleaning","count":1}}` | Keep one cleaner on duty |
| `{"dispatch":{"task":"repair","lot":6}}` | Close an idle venue for a $100 repair |
| `{"contract":6}` or `{"contract":0}` | Hire a contractor for one broken building or all broken buildings. The whole order needs available cash at $600 per building and no assigned mechanics. |
| `{"dispatch":{"task":"inspect","lot":26}}` | Send a maintenance crew to inspect a site |
| `{"dispatch":{"task":"care","subject":{"kind":"dinosaur","index":0,"generation":1}}}` | Send a ranger to treat an animal for $200 |
| `{"dispatch":{"task":"medical","subject":{"kind":"guest","index":0,"generation":1}}}` | Pause the party for a rescue and clinic visit |
| `{"dispatch":{"task":"security","lot":12}}` | Call security to a restaurant or resort |

Shops, attractions, resorts and safari stations can break down. The simulation checks every ten seconds. `buildings` reports `broken` and `wear` (customers served since repair, capped at 100). Guests avoid closed doors. A crew bills completed work even if the park runs short of cash. Contractors require payment up front. `operations` reports staff repairs, manual patches and contract work.

`requested` records the order number. `dispatched` identifies the responding vehicle. A guard on foot can resolve an incident first. The park pays $1,000 in compensation for an unanswered emergency. If track changes interrupt a paid tour, the party gets back its original fare. Gross tour sales remain in the venue accounts and the return appears under compensation.

## Run a park

Use Bash from the project root. The two built-in parks start as real standalone saves. Staffed park is a small sandbox. Showcase park opens the hand-built Day 13 island with live research, admissions and transit. Use new output names for each run.

```bash
tools/run.sh test
tools/run.sh starter --save starter.save
tools/run.sh showcase --save showcase.save
tools/run.sh verify showcase.save --threads 8
tools/run.sh run showcase.save 3000 --threads 8 --stats --save evening.save
tools/run.sh verify evening.save
tools/run.sh run evening.save 1500 --save later.save
tools/run.sh inspect later.save dinosaur 0
```

The launcher keeps build output in `$PARK_BUILD_DIR` or `${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine`. The CLI is `bin/park` in that directory. Copy just this executable and a capture or save to a compatible machine. No compiler, project assets, SDL or Godot are needed to run it.

- `verify` on a capture checks map probes, 216 fresh route searches and 60 ticks of guest and dinosaur reference data. On a save, it checks that loading and writing the whole state again reproduces every byte.
- `run` advances exactly the requested number of ticks, even from pause. `pace FILE FPS SECONDS SPEED` supplies synthetic frames and sets a speed of 0 (pause), 1, 2 or 4. For example, `tools/run.sh pace demo.park 60 5 4` advances 300 ticks.
- `--threads N` selects 1 through 64 threads including the caller. The default is 1. `--stats` reports activity during the current invocation and work sent to helpers. It also prints a `GAIT` line: dinosaur ticks walking nose first, angled, sideways, backing and turning on the spot, maneuvers that start by backing away (`retreats`) and off-axis ticks inside a body maneuver (`planned`). The printed state digest is independent of speed and frame timing. The actual save retains both.
- `--save NEW_FILE` publishes a finished file without overwriting an existing one. Every save contains its map and scenery. It can replace the input in any of the read commands.
- `inspect FILE [KIND SLOT]` shows a summary or a specific guest, dinosaur, staff member or vehicle. `remove FILE KIND SLOT GENERATION --save NEW_FILE` requires a current handle. In generated parks, change staffing through the department controls. In a capture, removing a tour returns passengers to the entrance. Removing a bus needs a safe stop. Medical passengers or dinosaur cargo block carrier removal.

## Query the ground or find a path

Use `starter.save` from [Run a park](#run-a-park). These routes cross six cells for a dinosaur and thirteen by bus.

```bash
tools/run.sh ground starter.save 111.3 112.7
tools/run.sh route starter.save dinosaur 2717 3357
tools/run.sh route starter.save bus 1361 2897 12
```

Ground coordinates are meters. Route endpoints are cell IDs in row order (`z * n + x`). Dinosaurs use weight 1. Vehicle and bus off-road weights range from 1 to 1,000. An empty path means no route.

## Start at the title

Run `./view` or `tools/view.sh --title --threads 4`. Drag the animal to turn it. Use the arrows to choose another. **New park** first asks for **Park** or **Nature reserve**, with a line on each. Then it shows the real terrain without trees. Pick a size, click the seed to type or paste a number, or try **Previous**, **Next** and **Random**. The red dot marks the landing where the camera starts. The list above the seed switches between **Park**, **Nature reserve** and **Sandbox**. **Start** begins at tick zero. Listen to Dave and Paula, then decide where to build. A reserve waits for your choice of population. **Staffed park** opens a playable example at tick 3,320 with guests, staff and seven dinosaurs. The first visit has no Continue button.

Both parks inherit the [shipping catalog](../data/game.json) prices. The [staffed park setup](../data/examples/operations.json) leaves prices alone and pays for its extra facilities with two $100,000 sandbox grants and one $10,000 grant. It starts debt-free. Saved parks keep the prices the player set.

**Menu → Return to title** saves visits that permit saving. **Continue** opens the newest usable save. **Load park** can also import a portable Zig checkpoint. **Settings** and **Credits** work before entering a park. A title launch keeps a last-visit slot on normal exit.

The source launcher caches both starter files by the hash of the simulator. The desktop and browser packages carry their own copies. Use `PARK_STARTER`, `PARK_SHOWCASE` and `PARK_CREDITS` for local overrides. To create a separate playable showcase use `tools/run.sh showcase --save showcase.save`. Its [survey and opening settings](../data/examples/showcase/README.md) are editable.

To exercise the controls from a fresh profile, run `tools/view.sh --play-test --threads 4 --size 1280x720 --output /tmp/opening`. It builds a normal park, admits a customer, returns to the title, continues and releases a researched animal. `--challenge-test` checks the eleven scenarios, editing, retry and profile boundaries. Use a fresh output prefix each time.

For a temporary playthrough, `tools/view.sh --title-test --threads 4 --size 1280x720 --output /tmp/visit` starts with a clean profile, builds the example from its commands, saves, continues and checks a manual reload. Use a fresh output prefix or omit `--output` to skip writing pictures.

## View the simulation

```bash
tools/view.sh showcase.save --threads 4
tools/view.sh evening.save --save sunset.save
```

The viewer needs a Vulkan driver. The launcher uses the installed SDL3 development package, `pkg-config` and `glslc` when available. On x86-64 Linux it can fetch verified Debian 13 packages with `curl` and extract them with `dpkg-deb` or `bsdtar` into the build cache. The software checks include a private Vulkan loader, CPU driver and LLVM runtime and require the usual desktop libraries. The launcher makes no system changes. A requested save is written on normal exit.

| Control | Action |
| --- | --- |
| WASD, arrows or left drag | Pan |
| Ctrl or Alt + left drag, middle drag, Q or E | Orbit. Right drag also works outside editing |
| Wheel | Size the active brush, zoom the map under the pointer or zoom the camera. Ctrl + wheel zooms the camera over land |
| **Tab** from the map, then click or press it again | Place the owner or return to the map |
| M, Home, V | Show or hide the minimap, return to the occupied park, look straight down |
| Space, 1 / 2 / 3 | Pause or resume, select 1× / 2× / 4× speed |
| Period | Pause and step one tick |
| B, I, Y | Measure, inspect, follow the next animal |
| P, R, K, F, H | Path, road, tour track, fence, high fence |
| U, J, L, O, T, G | Raise, lower, level, pond, trees, rocks |
| X or Delete | Bulldoze. A click can remove one building or fence section. Dragging clears land and leaves buildings standing. |
| F4, F6, F7, F8, N | Dinosaurs or Reserve, Finances, Staff, Guests, Dave |
| Left click | Select a tool, jump on the minimap, inspect a building or resident |
| Right click | Place a building or apply a tool. Drag lines or areas and release to apply. Escape cancels the drag |
| F1, F3, Escape | Hide or show the interface, show frame rate, go back or open the menu |
| F5, F9 | Quick save, confirm quick load for this park |

Choose a construction category along the bottom. Start a new island with **Operations → Park HQ**. Hover for prices, click to select and use the gold marker to line up the front of a building. A single click with the bulldozer removes the highlighted structure and applies the quoted refund. Use **Paths**, **Roads** and **Attractions** for the three kinds of bridge. A normal path, road or track drag from bank to bank now builds the bridge automatically. For a manual bridge, mark just the crossing and leave clear ground on both banks. A footbridge over traffic also needs two clear cells per side for stairs.

The left strip expands with the double arrow. Open **Dinosaurs** to follow a resident or hatch an egg. **Park** shows opening requirements and controls admissions. **Finances** shows the current bills, daily accounts and 60 days of history. Cash after bills excludes future sales. **Manager** accepts questions and recommends actions, including paid fence repairs. Dave offers a $600 contractor only for a broken building that no maintenance order and no reachable, staffed workshop covers, the same test as the breakdown notices. A stale click rechecks the offer, price and target before paying. **Paleontology** puts Paula beside the dig and study controls. **Marketing** offers campaigns, launches and a mascot. The journal stores clues. Notifications list recent park events.

Click **Rating** to open Guest Feedback. The number and the dot at the right show the current score out of five. The line includes up to 13 previous daily averages. Days without a score leave a gap. A score below 2 is red, 2 to under 3.5 is amber and 3.5 or higher is green.

Click the compass to face north. Click two points with the ruler for distance, bearing and height change. Right click to put it away. Enlarge the map from its top edge. The calendar runs from 06:00 to 22:00 each day. Each 24-day year begins with 12 wet days followed by 12 dry days. Storms affect admissions, shelter, animal illness and fence damage.

**Menu** pauses play. Settings include scale, units, minimap, labels, automatic saving, sound levels, music and speech. Controls groups bindings by activity. You can assign different keys to actions that share a default, cancel with Escape or reset a binding. Small windows cap the scale so panels fit. Preferences live under `$XDG_DATA_HOME/dinosaur-park-zig` (by default `~/.local/share/dinosaur-park-zig`). Set `PARK_PROFILE` to use a separate folder. These paths are the SDL3 viewer's. The Godot game keeps its profile in its own user data folder (see [saves-folder.md](saves-folder.md)).

### On foot and in vehicles

Use **Tab** to place the owner. Hold **Alt** for the pointer. **V** switches between first and third person. **F** uses a door, person, seat or counter. Check **Objectives → Story** for the next clue. **Ctrl** or **Caps Lock** toggles running. **C** or **Shift** crouches or stands, **Z** lies down or gets up, and **Space** gets up or jumps.

Use **F** to talk to a worker on duty or encourage a vehicle crew when prompted. The green strip shows the employee’s name, **+30% productivity** and the time left. The boost lasts until the end of the game day. Talking again the same day changes nothing. Greeting a guest raises the whole party’s rating by **+5% satisfaction** (a quarter star) for the rest of their visit, once a visit. The same strip shows it after a greeting and whenever you face a guest you have met. Ordering food or a drink is a separate interaction.

Most buildings with a door open with **F**. Food and drinks stands serve from the path. Face the employee and press **F** to order. Restaurants have dining rooms. Walk back to the door and press **F** to go out. In a hotel you can sleep through to morning.

At Park HQ, press **F** at the desk in the right-hand office. The monitor shows the park’s 13 management tools, Solitaire and Pinball. Click a shortcut or choose a tool from **Start**. Click **Park Monitor** to hide or restore the park figures. Close a report to return to the desktop. Choose **Stand up** or walk away to leave the computer. **Tab** returns to the park map unless the current report uses it to cycle entries.

**Orbit Rex Pinball** is a three-ball table. Hold **Space** to pull the spring and release it to launch. Flip with **Z** and **/**, the left and right arrows, or the two Shift keys. You can also hold either side of the table or the plunger with the mouse. Hit **X** to nudge. Lighting all three bumpers, the REX lanes and either target bank starts multiball. The flippers rotate the lit lanes. **P** pauses, **F1** explains the rules and **F2** starts a new round. **Esc** dismisses a dialog or minimizes live play. Click Pinball on the taskbar and press **P** to resume. The park pauses behind the active table. Leaving it resumes the prior park speed. Your best score lives in the standalone profile.

**Solitaire** uses draw-one Klondike. Click the deck or press **Space** to draw. Drag cards or click a card and its destination. Right-click a card to send it to the top row. **H** hints, **U** undoes and **F1** explains the rules. **F2** opens New Deal. Press **Enter** to confirm or **Escape** to keep the current hand. Park time stops while Solitaire is in front. Switching tools or walking away keeps your hand until you reload the island or leave the session.

Use **E** for the controls or a job and **F** to board or get out when stopped. Press **Tab** at any time to return to the park view, including from a balloon, a moving vehicle or the helicopter. To continue on foot, press **F** after the vehicle stops or lands.

In park view, click the cabin or tail of a flying helicopter, even over the sea, and choose **Fly it yourself** (the vehicle card and staff roster offer it too). Passengers and animals in the sling stay aboard. **Space** climbs and **Ctrl** or **C** descends. Press **H** to hand the rescue back to the pilot. You regain control when the call ends. Land and stop before stepping out. **G** arms the mounted gun. Point with the mouse and hold the left button to fire. **G** makes the gun safe again. See [the owner](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-owner.md) and [The Chase](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-story.md).

### Reserve and survival

Choose **Nature reserve** after **New park**. Start with wild groups, an empty island or a full population. **F4** opens the census, release controls and ecosystem history. Its **Fast forward** tab runs 1 to 100 days without drawing them: type the number and press **Enter** or **Fast forward**. Every species is listed with its count while they run. Click any of them to add it to the population graph beside the list. **Stop here** or **Esc** ends it early. The park autosaves first if autosave is on. It is not offered on foot, while playing an animal or in survival. Go on foot to survive through the night. The reserve day includes a further four minutes of darkness. Use **F** to gather, drink from fresh water, cook or refill the canteen. **X** eats, **T** drinks, **H** bandages, **L** lights the torch, **B** rests and **J** turns the page in the field notes.

In missions and survival, the short bar under the ammunition count shows progress as you reload, work the bolt or chamber a dart. Open **Controls** for the key list. Nearby objects show an interaction when you can use them.

**1** selects the rifle and **2** the axe. Hold the right button to aim, hold **Ctrl** to steady, click left to fire and press **R** to reload. **E** or **I** opens the pack. Craft a spear with two wood and one fiber. With the pack closed, **3** equips it. Throw with right-click and retrieve with **F**. For a building project, use **3–8** inside the pack and right-click to place it. At the cabin, right-click a supply stack or transfer everything that fits. See [survival](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-survival.md) and [the reserve](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-reserve.md).

### Missions and records

Choose a mission at the title and read its objectives before starting the clock. Human missions use the same equipment as survival. In **Bring Home the Stray**, **4** selects the four darts. Wait for the chamber to cycle and keep clear of Jessica while the dart takes effect. As the rex or pig, click or press **G** to attack, stop and hold **X** to eat, and press **T** to drink until you are full or walk off. **F** calls (below). **V** changes view.

A Deinosuchus hunts from the water. **C** sinks it until only its eyes and snout show, and brings it up again. Hidden and slow, it goes unnoticed. A fast swimmer raises a wake. **Left click** lunges onto the bank at the animal under the ring. Hold a direction to drag the catch into the water, then hold still to roll with it until it drowns. Click again to let go. Prey heavier than the Deinosuchus breaks free. **X** eats, or catches a fish when no carcass is near. In a reserve it is slow, weak and soon out of breath on land, and prey runs from it.

As an Allosaurus, Tyrannosaurus, Deinonychus, Spinosaurus or Quetzalcoatlus on the ground, press **C** to stalk and again to stand up. It creeps low and slowly, and prey notices it much later, above all when it holds still or keeps among trees. Prey that does notice runs. Sprinting ends the stalk at once.

As a dinosaur, goat or pig, hold **Shift** to sprint. It is faster than the run and lasts about 12 seconds. The Stamina meter refills in half a minute of standing still. Rest is separate and only sleep (**B**) restores it.

Whenever you play as an animal, in a mission, a park or a reserve, **F** makes it call or roar:

- A herbivore's call is answered by its herd, one after another, and small arrows point toward each voice. Some of the herd walks over. With a carnivore close by the call is an alarm: guards and well-armed animals turn on it and the rest run or gather. A young animal's call brings its mother.
- A grown carnivore's roar makes smaller carnivores leave a carcass and weaker rivals of its own kind back off, but a stronger rival may roar back or attack. It also scatters prey nearby, and herbivores farther off look up.
- Any call from a lone or weak animal can bring a hungry carnivore to look.

Missions restart from the briefing and do not create park saves. Developer tools can edit the island and make a practice copy. The profile keeps achievements and the fastest times on official missions. [Mission guide](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-scenarios.md) · [Records](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-achievements.md).

### Graphics

Choose Low, Medium, High or Ultra under **Menu → Graphics**. Medium is the default, and a recognized gaming GPU starts at High once. A saved choice always wins over that first-run default. On a gaming laptop like dellpc, start at High and try Ultra. The settings adjust distant dinosaur detail, shadow coverage, haze distance, ground strokes and ripples. Adjust render scale (50% to 125%), antialiasing, model detail, shadows, ground cover, viewing distance, surface detail or glow separately for a Custom preset. The interface stays at the window resolution. High requests 2× MSAA and Ultra requests 4×. If a device lacks that level, the viewer tries a lower sample count or filters edges in the shader. Night brightness and the frame rate counter stay independent. Low renders the 3D scene at 75% of the window width and height and disables dynamic shadows and ground cover. For a sharper picture, choose Low and then set **3D resolution** to 100%. Low and Medium simplify distant buildings, fence posts, guests and staff as you zoom out. Use `--quality low`, `--quality medium`, `--quality high` or `--quality ultra` to choose a preset for a picture or benchmark.

On generated islands the trading day changes the sunlight from cool twilight through gold into daylight and back. The sun, water and cloud movement pause with the park. Captures keep the original daylight for comparisons.

### Save and return

Open **Menu → Game**. **Save** updates the active manual slot or creates one on first use. **Save as or overwrite...** lets you name a new save or choose **Overwrite** on an existing manual save, even one from a different park. Check the name, then choose **Confirm overwrite** or **Cancel**. The slot keeps its name and the old save is gone. If you type an existing name, **New copy** keeps both saves and adds a number to the new one.

**Open...** lists your parks newest first. Loading or deleting a row in the park requires a second click. A quick save, automatic end-of-day save and optional save on exit each have a separate slot per park. Loading one normally remembers its manual slot. If it predates a changed manual save, it opens as a separate park. If another visit changes your manual save or the quick, daily or exit slot you are about to use, the game saves your progress as a separate park. Both visits stay available.

```bash
tools/view.sh island.save --save-on-exit
tools/view.sh --continue --save-on-exit
```

Opening a standalone file starts a separate visit with a fresh park ID. `--continue` resumes the newest usable profile slot. `--save-on-exit` writes the autosave on normal exit. The original `--save NEW_FILE` still writes a new portable checkpoint. Only interactive play uses your profile. There is one autosave for every park (Matt, 2026-12-20): it is rewritten once a game day and when you leave a park, and it never replaces a named or quick save. No other save is made without you asking. Daily autosaving is configurable under **Interface**.

Use **Open... → Export** to make a portable `.save` copy under the profile's `exports/` folder. Import a trusted Zig checkpoint with **Import a save** or drop it into the Load window. This creates a new park without changing the original. The CLI accepts the exported file. Saves keep no older copies. Files in an unsupported format stay untouched.

**Returning to an older build** · Keep a copy of the whole profile before switching versions. Slots are written as `DPSLOT02`, so an older build skips them and opens the previous generation instead. Older readers also reject saves with the newer animal routines (ECO4). Use a separate profile and the last compatible save for the older build. Reopen your newer progress with the build that saved it.

### Use the game's models

The [model builder](../assets/standalone/README.md) combines original dinosaur rigs and neutral scene art directly. Use the same pack with any number of parks. In a normal checkout, start with the following commands after creating `showcase.save`.

```bash
tools/models.sh models.dp
tools/view.sh showcase.save --models models.dp
tools/view.sh starter.save --models none
tools/models.sh --check showcase.save
tools/models.sh --footing showcase.save > feet.csv
```

`--models` takes precedence over `PARK_MODELS`. With neither set, `view.sh` looks for `models.dp` in `PARK_BUILD_DIR` (by default `$XDG_CACHE_HOME/dinopark/engine` or `~/.cache/dinopark/engine`). The launcher builds a missing pack on the first non-stand-in run. To pick up new art, export to a fresh filename and select it explicitly. A standalone `park-view` binary accepts the same option and environment variable. A release binary looks beside its own resources. A development binary run directly without a pack uses stand-ins.

The viewer reads GLB geometry, skin weights, inverse bind matrices and animation tracks, plus PNG color, normal, material and clothing maps. It uploads each model once. Dinosaur walking, running, grazing, drinking and biting use the game's Zig pose code. Guests and staff use the game's weighted body parts and advance their stride by distance moved. Pausing holds the pose. A missing or damaged model gives one warning and draws its stand-in. A damaged pack falls back as a whole. `--models none` requests the stand-ins directly.

The check builds two packs, compares all their bytes and tests the actual models and the feet of all twelve species. Supplying the optional demo also exercises the viewer with intact, partly damaged and absent packs.

The headless `--footing` check follows the current dinosaurs for eight seconds at 60 Hz. For each planted foot it measures the lowest skinned point against the local ground. The CSV reports absolute height errors, including a count above 10 cm, for each animal, the opening frame and the full run. It reads the original GLBs from the project or uses the pack named by `PARK_MODELS`. Both modes run on the CPU. Compare the results with the [demo](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/engine-models/footing-demo.csv) and [showcase](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/engine-models/footing.csv) at tick 239. These measure contact height. The separate gait tests in `--check` measure movement while a foot is planted.

### Measure live frame rates

Create a fresh showcase with `tools/run.sh showcase --save showcase.save`, then run `./view --benchmark showcase.save --threads 4 --quality high` from the repository root. See the [performance guide](perf/standalone.md) for 4× tests with a busy park and a full reserve. This opens a real Vulkan window. Leave the window visible and at the same size throughout. Esc cancels. The two close cameras are specific to the showcase layout. In Godot, `tools/godot.sh --quality high --benchmark 8 --warmup 2` prints frame times and quits, and `--shots DIR --views FILE` writes one picture per view.

Each of three views warms for two seconds, then pans through 0.6 radians for five seconds at 1× simulation speed. The HUD, residents, model animation and shadows stay on. The report prints the actual pixel size, presentation mode, tick count, frames per second including the final GPU drain, frame interval percentiles and worst interval in microseconds, and count over 33 ms. Intervals are measured between submissions, not GPU-only timings. Compare like sizes and presentation modes. Vsync can cap the result if neither immediate nor mailbox presentation is available.

### Take a picture at a fixed tick

```bash
./view --shot showcase.save --models models.dp --output horns.png \
  --camera 107.5,2.55,123.31,10,-0.52,0.22 --size 1440x810 --ticks 0 --frames 5
```

The camera takes a target X, Y and Z and a distance in meters, followed by yaw and pitch in radians. Omit it for the opening view. `--ticks` advances the loaded park by that many 15 Hz steps before drawing. The default is zero. The viewer writes a new PNG without the HUD and checks that repeated draws produce identical pixels and leave the simulation unchanged. `first_ms` measures graphics startup through the first readback. `frame_ms` averages the requested number of subsequent draws with a GPU wait per frame. See the [comparison pictures and camera positions](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-models.md).

## Historical comparison inputs

Use the [built-in starter and showcase](#run-a-park) for current work. The archived [shipping capture instructions](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/engine/README.md#capture-fresh-inputs) apply to the DP-Godot checkout only. If you already have trusted captures, set `out` to their directory before running the optional checks below.

Use trusted captures. SHA-256 detects accidental damage and does not authenticate the sender. First-generation `DPARK001` files still support terrain, routes and guest replay. Capture again for animals, independent saves and rendering.

## Regression checks

Run `tests/run_all.sh -q` from a Git checkout for the standalone suite. The [test guide](testing-flags.md) shows how to verify a restart on a freshly seeded island. For archived capture pairs set `out` to the directory containing `demo.park` and `showcase.park` and run

```bash
tests/check.sh "$out/demo.park" "$out/showcase.park"
tests/check.sh --viewer "$out/demo.park" "$out/showcase.park"
tools/view.sh --check "$out/showcase.park"
tools/view.sh --window-test "$out/demo.park"
```

The first command compares complete 12,500-tick saves before and after a restart with different thread counts. It also exercises pacing, pause, corruption, stale entity IDs and file protection. Set `PARK_EXE` to test a prebuilt CLI.

Add `--viewer` to check that opening a paused save in the viewer, advancing one second and continuing in the CLI produces exactly the same file as stepping in the CLI alone. This also runs both viewer checks shown individually above. They use offscreen SDL and software Vulkan to check rendered pixels and a hidden, resized window without writing images. Set `PARK_VIEW_EXE` to use a prebuilt viewer in an environment already configured for offscreen rendering.

## Game resources

Build a pack of game data, project models, textures, hit volumes, fonts, audio and credits. For the full viewer pack including converted art, use [the model exporter](#use-the-games-models). A pack can travel alongside a park. Its paths stay the same on different machines.

```bash
tools/resources.sh content.dp
tools/run.sh assets content.dp assets/models/raptor.glb
tools/run.sh assets content.dp
tools/resources.sh --check
```

The last command uses Python 3.10+ to compare every payload to the original on disk and verifies that changing input order produces identical packs. For a custom selection use `tools/run.sh pack custom.dp . assets/models/raptor.glb assets/models/raptor_albedo.png`. Keep the root directory stable while packing. Output names must be new. Use trusted packs and keep the relevant license files with distributed assets.

## Inspect and update game data

The executable includes a validated snapshot of the game tables. You can inspect the same data in a JSON file or a complete content pack. Pack loading also checks every species' model and three textures.

```bash
tools/run.sh catalog default
tools/run.sh catalog default settings
tools/run.sh catalog data/game.json building restaurant
tools/run.sh catalog content.dp species deinonychus
tools/run.sh catalog default tech engineering
```

Row lookups accept `species`, `building`, `site`, `paleo`, `tech`, `objective` or `rule` and an exact ID. Use a separate file ending in `.json` to check edited values. Edit [source.json](../data/source.json) to change the game catalog or simulation constants. Run `python3 -B data/export.py` after changing the data or dinosaur rigs. This refreshes `game.json` and [the generated simulation rules](../data/rules.zig). Use `--source FILE --output DIRECTORY` to test a variation in isolation. Run `python3 -B data/test_export.py` and `tools/resources.sh --check` to verify the data and compare the embedded, file and packed catalogs. Python is only used for development.

## Edit a running park

Choose a category and brush in the viewer. Use the wheel to change size or a tool variant. Hold the right button to preview a path, a fence, a grove or a graded area. Release to commit at the quoted price. **Escape** cancels a drag. Supply `--save NEW_FILE` when launching the viewer to keep your changes on exit. For larger operations the CLI accepts a JSON array.

```bash
cat > site.json <<'JSON'
[
  {"tool":"path","x":64,"z":7,"depth":8},
  {"tool":"tree","x":62,"z":9},
  {"tool":"high_fence","x":66,"z":8,"axis":"z","length":6},
  {"tool":"gate","x":66,"z":10,"axis":"z","length":2}
]
JSON
tools/run.sh edit island.save site.json --save site.save
tools/run.sh cell site.save 64 7
tests/edit.sh --viewer
```

The example starts on the 128-cell island above. Coordinates are zero-based. Rectangles extend from `x,z` toward increasing coordinates, with `width` along X and `depth` along Z. Dimensions default to one. All actions in an array apply together or fail together. Each file can contain up to 4,096 actions and 1 MiB of JSON.

| Tools | Parameters and limits |
| --- | --- |
| `raise`, `lower`, `level`, `smooth` | `amount` is a positive height change in meters, an absolute target for level, or a smoothing fraction from above zero to one. The default is one. |
| `tree`, `giant_tree`, `low_plant`, `rock`, `clear` | Clear removes all of them. A low plant can share its cell with a tree. Rock uses `shape` from 0 to 18 (6, 17 and 18 are the dead wood) and `size` from 0 to 7. |
| `path`, `road`, `track`, `bollard` | Roads are four cells wide and tracks two. Add `remove_` to the name to erase. |
| `bridge_foot`, `bridge_road`, `bridge_track`, `remove_bridge` | Select the span between dry banks. Pedestrian overpasses also need room for stairs. Remove by touching the span. |
| `fence`, `high_fence`, `remove_fence`, `gate`, `ungate`, `open_gate`, `close_gate` | Use corner coordinates, `axis` of `x` (default) or `z`, and `length` in sections. Manual gate placement needs two sections. |

For command scripts, the following actions also support drags and area tools. They use the command queue, separate from the list passed to `park edit`.

| Action | Effect |
| --- | --- |
| `{"line":{"tool":"path","x":64,"z":7,"to_x":64,"to_z":20,"width":2}}` | Plan a two-cell path with automatic spans and stairs where possible. Use `road` or `track` for fixed-width transport. Lines turn along X and then Z. |
| `{"bulldoze":{"x":64,"z":7,"width":2,"depth":2}}` | Clear the brush footprint while protecting buildings. Move the entrance to change its site. |
| `{"grass":{"x":64,"z":7,"width":8,"depth":8}}` | Restore worn pasture for $20 per distinct four-cell square until cash runs out. |

## Schedule and observe simulation actions

Each request names an absolute tick in the park. This example starts on a fresh island at tick zero, queues a path and a marker, then resumes before the marker. Both commands print JSON events, one per line.

```bash
cat > orders.json <<'JSON'
[
  {"tick":30, "action":{"marker":123}},
  {"tick":15, "action":{"edit":[{"tool":"path","x":64,"z":7}]}}
]
JSON
tools/run.sh commands island.save orders.json 20 --save pending.save
tools/run.sh inspect pending.save
tools/run.sh events pending.save 20 --save completed.save
tests/commands.sh --viewer
```

`commands` loads a script and advances by the specified number of ticks. Use zero for immediate actions or to save a queue for later. `events` advances a park while printing events without adding actions. `run`, `pace` and the viewer also honor pending commands. IDs follow submission order. Earlier ticks execute first, with ties in ID order.

Along with the building actions above, a request can carry an edit array, a signed integer marker, or a removal such as `{"remove":{"kind":"guest","index":0,"generation":1}}`. Inspect a resident first to get its current handle. A script from the past, a malformed action or an oversize queue fails submission as a unit. An action rejected at execution time prints its ID and reason. Later actions still run. The CLI accepts up to 4 MiB of script data. A queue holds up to 4,096 actions and 4 MiB of compact payloads.
