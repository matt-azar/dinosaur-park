# Handoff: the 13-item improvement list

Written 2026-12-07 for the agent who takes this over. Read `CLAUDE.md` first; this
file assumes it. Everything below was checked against the code at commit `c4bcaf4`
plus the uncommitted changes described in section 2.

## 1. The request

The user asked for these (their numbering is kept throughout):

1. Trash only appears when there aren't enough cleaners.
2. Buses to carry guests across the map.
3. A road system; buses, maintenance trucks and rangers (outside exhibits) keep to it.
4. Play as a character in first or third person; talk to NPCs, use every amenity.
5. Low and high security fences (high needed for the largest dinosaurs); more
   viewing structures: a large platform with an elevator, and a viewing dome
   inside an exhibit reached by a tunnel from outside.
6. Guests arrive as family units in realistic proportions, share a surname, stay
   together and do the same things.
7. Bridges and land bridges.
8. Storms less frequent, and varied in severity.
9. Rework the rating: too hard to get a good one, and the feedback doesn't help.
10. Mouse wheel resizes the area of bulldoze / raise / lower / flatten etc.
11. More detailed buildings.
12. Resort hotel much larger; counts as restroom, restaurant, storm shelter etc.
    for all guests.
13. Start with a small subset of buildings; the rest come from paid R&D.

The user then said: write a detailed plan with research, and do the cheap items
yourself, leaving the hard labour for you.

**Status**

| # | Item | Status |
|---|------|--------|
| 1 | Litter | Done |
| 8 | Storms | Done |
| 9 | Rating and feedback | Done (root cause found in the user's save; see 3.1) |
| 10 | Wheel brush size | Done |
| 12 | Resort | Done (section 8) |
| 13 | R&D unlocks | Done (section 8). Transit and Immersion projects come with buses and the dome |
| 5 | Fence kinds, viewing tower, dome | Done (section 8) |
| 3 | Roads | Done (section 8) |
| 7 | Bridges, land bridges | Done (section 8) |
| 2 | Buses | Done (section 8) |
| 6 | Families | Done (section 8) |
| 11 | Building detail (+ big resort) | Big resort done; **detail for the other buildings still to do** |
| 4 | First / third person | Done (section 8) |

Nothing is committed: the user commits only when asked. The working tree holds
the changes in section 2. Ask before committing.

## 2. What was changed already

All verified with `--savetest=3000` (PASS), `--brushtest` (PASS), `--demo --storm`,
`--demo --breach`, and the long `--scratch` / `--demo` runs in section 3.

**#10 Brush size** (`build_tool.gd`). With a terrain tool (raise, lower, flatten,
pond) or a paint tool (tree, bulldoze) active, the plain mouse wheel changes
`terrain_size` (0..10, radius `1 + 0.75 * size` corners; 2 is the old 2.5) or
`paint_size` (0..6 cells; 0 is the old single cell). Ctrl + wheel still zooms,
Shift + wheel still tilts. `BuildTool._unhandled_input` runs before
`CameraRig`'s because it is added to the tree later, and marks the event
handled. Terrain cost per step scales with brush area (`brush_cost()`). Area
bulldoze clears fences, trees, track and paths but leaves buildings standing
(only the one-cell brush demolishes a building): a deliberate safety choice,
say so if the user asks. New test flag `--brushtest`.

**#8 Storms** (`events.gd`). Was: about a 40% chance after every cloudy spell
from day 2, always full strength. Now: 30% chance, never before day 3, never
within 5 days of the last one; and a `severity`: half are rain showers
(0.3-0.45), most of the rest ordinary storms (0.6-0.8), about 1 in 8 severe
(0.9-1.0, half as long again, lightning more than twice as often and harder).
`Events.storm` eases to the severity, so every existing `storm > 0.5` test is
simply false during a shower; use `Events.is_stormy()` for that test from now
on. Showers still rain and darken the sky (`rain.emitting` is `storm > 0.25`).
Arrivals drop to 55% in a storm, 30% in a severe one. `severity` and
`_last_storm_day` are saved.

**#1 Litter** (`staff.gd`, `visitor.gd`). `Staff.litter_pressure` is 0 while
guests <= `cleaning_capacity()` = 30 + 45 per cleaner, and rises to 1 at 150%
of that. Guests drop nothing at pressure 0 (wrappers "go in the bin"). So a
park with enough cleaners has no litter at all, and litter starts the moment
the park outgrows them. The warning message and the Cleaning Hut inspector now
give the numbers.

**#9 Rating** (`game.gd`, `visitor.gd`, `hud.gd`). See 3.1 for why. Changes:

- Happiness weights are named constants in `Game` (`BASE_HAPPINESS` 0.4,
  `DINO_HAPPINESS` 0.45, `AMENITY_HAPPINESS` 0.2, `VALUE_HAPPINESS` 0.1, and the
  `*_PENALTY` values). Penalties for a dead or sick dinosaur, storms, crowding
  and litter were cut to roughly half; crowding now starts at 2.5 guests per
  path tile, not 1.5.
- Needs stop growing once a guest is walking to the exit (`S.LEAVE`).
- A pressing need interrupts a stroll (`_seek_needs()`, at most every 15 s).
- Guests mostly head for exhibits instead of random path tiles
  (`_exhibit_spot()`: a species they haven't seen yet for preference, a
  viewing platform near it if there is one); random strolls prefer near spots.
- `excitement_cap()`: one species can only take a guest to 55% of full
  excitement; each further species seen adds 15%, full at four. This keeps a
  one-species starter park near 4 stars instead of 4.9 and makes variety matter.
- Every need that costs happiness now leaves a thought: `no_*` when nothing
  could be reached, new `far_*` thoughts when they were on their way but it
  was too far.
- `Game.rating_advice()` returns where stars are lost, biggest first, with
  what to do; the Feedback window shows it above the parts, with a star
  histogram (`Game.star_counts()`). `--feedback` prints it too.

**#12 Resort, function only** (`visitor.gd`, `game.gd`). A building may list
extra services in `"also"`; the resort has `["meal", "bladder", "rest"]` and a
`"meal_price"`. Any guest can use them (`Visitor._use` says which), and guests
caught in a storm now head for a resort as well as a shelter. It already kept
nearby guests dry.

**Test flags added**: `--load=SLOT` (load a save at start), `--brushtest`,
`--noplatform` (with `--scratch`).

## 3. Findings from research and experiments

### 3.1 Why the user's rating was stuck near 2 stars

The user's own saves are in
`~/.local/share/godot/app_userdata/Dinosaur Park/saves/`. `slot1.json` is a
Day 73 park on a 128 map: 25 dinosaurs, 6 species, 1,193 path tiles, 19
restrooms, 25 drinks stands, 46 viewing platforms, 22 resorts. Its stored
feedback (last 100 guests) averaged, in stars:

    Dinosaurs +2.51   Value +0.35   Amenities -2.63   Cleanliness -0.14   rating 1.23

while the comments were almost all positive (5% "couldn't find food"). So the
complaint was exact: good comments, bad rating.

Cause: needs (hunger, thirst, bladder) rise to their maximum in about 200
game-seconds, a guest walks 1.4 m/s, and a walk across that park takes longer
than that. Guests picked random destinations over the whole path network,
could not break off a walk for a need, and then walked the whole way back to
the entrance with every need climbing, so most left with two or three needs
maxed. That penalty carried no comment unless a building could not be reached
at all.

Measured on that save (copied to the `test` slot, `--load=test --speed=4
--simtest=12000`), old code against new:

| | Day 75 | Day 76 | Day 77 |
|---|---|---|---|
| Old code | 1.76 | 1.14 | 1.53 |
| New code | 4.00 | 4.23 | 3.76 to 4.22 |

Profit on that park roughly doubled as a side effect (rating drives arrivals:
`rating_f` in `ParkSim.report`). Guests there still say "too far" about
restrooms (63%), drinks (56%) and food (48%); that is now visible advice, and
is the real argument for buses (3.2).

`slot2.json` (Day 5, 256 map, 2 Edmontosaurus, 613 path tiles, 12 guests ever)
shows the new-park version of the same thing: its one departing guest saw
nothing ("Hardly saw any dinosaurs"), found the $100 ticket too dear, and
rated 0. Exhibit-seeking fixes the first half. The second half is still
open: **a new park's default $100 ticket is too high for two small
dinosaurs**, and a 0 rating then cuts arrivals to 40%. Suggested: start
`entrance_fee` at 50, or post a warning when more than 40% of recent guests
say "expensive". Not done; it touches the economy targets.

Scripted parks after the changes, for reference (old in brackets):
`--scratch` day 3 to 9 ratings and day-9 money are in section 6.

### 3.2 Walking range: the case for buses

- Guest speed 1.4 m/s (seniors 1.0), day 240 s (480 s since section 10), visits last 0.5-1.1 days.
  A guest covers about 170-370 m in a whole visit, there and back.
- Maps are 256 to 768 m a side. On the default 512 m map a guest who walks to
  the far side cannot get back in a day.
- A bus at 9 m/s crosses 512 m in under a minute.

So on the larger maps most of the island is unreachable on foot. Buses are
what make big parks work, and guest destination choice must be range-aware
(walk if under about 60 cells of path, otherwise ride).

### 3.3 Road routing cost (measured, Godot 4.7.2, 256 grid)

`AStarGrid2D.set_point_weight_scale` / `fill_weight_scale_region` exist and work:

    set all weights: 1.2 ms          one 370-cell route: 1.9 ms
    50 long routes, weighted (off-road 12x): 82 ms     unweighted: 51 ms
    route with weights: 362 of 370 cells on the road
    200 guest routes over 3,000 path tiles (AStar2D): 46 ms

So "prefer roads" is one weight per cell on the existing `vehicle_grid`: no
new graph needed for jeeps and trucks. Routes cost about 1.5 ms each; keep
re-planning rare (`Vehicle._chase` re-plans every second while chasing: fine
for two jeeps, do not copy that for buses).

### 3.4 Map-wide costs (baseline, `--bench`, 256 cells)

    regions 68 ms   trees 48 ms   fences 28 ms   graphs 206 ms

Anything new that floods the map (road graph, bus reachability) must use the
plain-array style and should be added to `--bench`.

### 3.5 The island

`--mapimg` shows several lakes 60-120 m across inside the island and a ragged
coast. Lakes split the land enough that bridges and causeways matter; none
needs a span over about 60 cells.

### 3.6 Vertex channels on the terrain are full

Terrain shader inputs: `UV` = dirt, sand; `UV2` = rock, paving; `COLOR.rgb` =
tint. `COLOR.a` is unused, so a road weight can go there. `Tex.ground()` is a
5-layer array (grass, dirt, sand, rock, paving); a 6th road layer is one more
256 x 256 image.

### 3.7 Things that will bite

- `terrain.raycast` hits the lake bed, not the water surface. Hovering over
  water therefore picks a cell some metres off at low camera angles. Bridges
  (and the pond tool) need the hover to use the nearer of the terrain hit and
  the water plane.
- 16 call sites outside `terrain.gd` read `terrain.height_at()` for an
  entity's y. Bridges need one `ParkMap.ground_y(x, z)` (deck height on a
  bridge cell, terrain otherwise) and those sites switched to it.
- `ParkMap.broken` is a set of edges; with two fence kinds it must remember
  the kind (make the value the kind, and save it).
- `Vehicle.riders` is `Array[Visitor]`, the tour seats 4, and each resort
  guest books a room of their own. Families (#6) change all three.
- The HUD build menu (`_make_categories`) is built once in `_ready`. R&D
  needs it rebuilt on unlock.
- `--demo` builds with `spawn_building` (free, unchecked); `--scratch` buys
  through `_buy_building`. R&D gating belongs in the tool and in
  `_buy_building`, not in `spawn_building`, or loading and the demo break.
- `--preset=N` writes to the user's real `user://settings.cfg`. Do not pass it
  in test runs. (It was passed once during this work and replaced the user's
  Custom graphics settings; they were reset to Medium and the user was told.)
  Test runs also share the user's `user://saves` folder: only ever write the
  `test` slot.
- The carcass of a dead dinosaur lies for 1.5 days and every passing guest
  loses stars for it. A ranger job to remove carcasses would be a cheap,
  welcome addition (not requested).
- A guest in need walks to the nearest building in a straight line, not by
  path distance (`_go_to_service`). On a park with lakes or long fences this
  picks badly. Worth fixing when buses go in (compare path lengths for the two
  or three nearest).

## 4. Plan for the remaining items

Recommended order: 13, 5a (fences), 3 (roads), 7 (bridges), 2 (buses), 6
(families), 5b (viewing tower and dome), 11 + 12 (buildings, big resort), 4
(walk mode). Each step leaves the game working; run section 6 after each.

Where a number below is a balance value, it is a starting point of mine, not
something the user specified.

### #13 R&D unlocks

Data, in `Game`:

    const TECH := {
      "hospitality": {"name": "Guest Services", "cost": 4000, "days": 0.5,
                      "unlocks": ["souvenir_shop", "garden", "shelter"]},
      ...
    }

Each entry may have `"needs": [tech ids]`. A building is a starter if no tech
lists it. Suggested starters: entrance, food stand, drinks stand, restrooms,
picnic area, viewing platform, both feeders, hatchery, fossil lab, ranger
station, plus paths, the basic fence, trees and terrain tools. Suggested tree:

| Tech | Cost | Days | Unlocks | Needs |
|---|---|---|---|---|
| Guest Services | 4,000 | 0.5 | souvenir shop, garden, storm shelter | |
| Sanitation | 3,000 | 0.4 | cleaning hut | |
| Engineering | 5,000 | 0.6 | maintenance workshop, roads, causeway tool | |
| Catering | 8,000 | 0.8 | restaurant | Guest Services |
| Safari | 8,000 | 0.8 | tour station, tour track | Engineering |
| Exhibits | 10,000 | 1.0 | fossil museum, viewing tower | Guest Services |
| Security | 12,000 | 1.0 | high-security fence | Engineering |
| Transit | 10,000 | 1.0 | bus depot, bus stop, bridges | Engineering |
| Hospitality | 20,000 | 1.5 | resort hotel | Catering |
| Immersion | 15,000 | 1.2 | viewing dome | Exhibits, Security |

State in `Research`: `unlocked := {}`, `project := {}` (`id`, `left`, `total`),
one project at a time; `start_project(id)`, `project_problem(id)`,
`is_unlocked(type_or_feature)`; a signal `unlocked_changed`. Save both in
`to_dict`/`from_dict`. A save with no `"unlocked"` key is an old park: unlock
everything for it.

UI: a "Park development" section at the top of the Research window (same
row style as dig sites: button with cost, name, what it unlocks, a progress
bar for the running project). In the build flyout show locked items disabled
with the tooltip "Research <tech name> first". `Hud` rebuilds `_categories` on
`unlocked_changed`. `BuildTool.set_tool` refuses a locked building.

Tests: `--demo` unlocks everything. `--scratch` must research Sanitation,
Engineering and the chain to Hospitality before it buys those buildings in
`_scratch_step`; then re-check the economy target (profitable by day 3, pays
back in about a week). Add an objective "Complete a research project".

### #5a Fence kinds

- `ParkMap`: `fence_kind_h`, `fence_kind_v` (`PackedByteArray`, same indexing
  as the hp arrays), `const FENCE_TYPES` with name, hp, cost and height
  (suggested: basic 400 hp, $60, 3.4 m; high-security 1,600 hp, $180, 5.5 m).
  `edge_kind(e)`, `edge_max_hp(e)`. Replace every `FENCE_HP` use: `add_fences`
  (takes a kind), `damage_fence`, `repair_fence`, `rebuild_all`,
  `park_visuals._build_fence_chunk`, `vehicle.gd` (repair check), `minimap`.
  `broken[e] = kind`. Save all of it.
- Tool: the Paths category gets "High-security fence"; `BuildTool` keeps
  `fence_kind`; dragging it over a basic fence upgrades it for the difference.
- Rule: species get `"security": 1` (brachiosaurus, spinosaurus,
  tyrannosaurus; bulk 1.4 and up) or 0. In `Dinosaur`: an animal with
  security 1 whose enclosure has any basic fence (check the nearest fence
  found by the existing search in `_start_rampage`) gets a comfort note
  "Needs a high-security fence", tests the fence about once a day whatever
  its mood, and does 4x damage to basic fence. Against a high fence nothing
  changes from today. Warn on release, like the "no water" warning.
- Visual: taller posts, five rails, a concrete footing, a yellow band. Same
  chunk mesh, so no new draw calls.

### #3 Roads

- `ParkMap.road: PackedByteArray`; `add_roads`, `remove_road`,
  `can_place_road` (dry or bridged, no building, no tour track). A cell may be
  both path and road: a crossing, which guests walk over. `SURFACE_ROAD` in
  `Terrain`, weight in `COLOR.a`, a sixth ground texture (3.6). Roads pass
  fences through a gate exactly as tour track does (`is_gate`: extend it).
  Save, checksum, minimap colour, bulldoze, `_on_heights_changed`.
- Routing: weights on `vehicle_grid`: 1 on road, about 12 elsewhere, set where
  `set_point_solid` is set today and when roads change (3.3). Speed 11 m/s on
  road, about 5 off it. This gives the requested behaviour: trucks and jeeps
  follow roads and leave them only for the last stretch to a fence or into an
  enclosure. With no roads at all everything works as before.
- Tool in Paths: "Road", right-drag a line like paths, about $25 a tile.
  Staff buildings prefer an access cell that is a road for parking
  (`Vehicle._park_cell`).
- Buses need a strict road graph: an `AStar2D` over road cells
  (`road_graph`), built like `visitor_graph`, refreshed in `add_roads` /
  `remove_road`.

### #7 Bridges and land bridges

Land bridge: a terrain tool "Causeway" in the Terrain category. Right-drag a
line; it raises a strip two cells wide (with a blended shoulder) to at least
0.8 m above the water, charged by height moved the way `_buy_terrain` in
`main.gd` charges. Uses `terrain.apply_brush(..., "flatten", ...)` along the
line or `blend_rect` per segment. After that it is ordinary land.

Bridge: a deck over water.

- `ParkMap.bridge: PackedByteArray` (0 none, 1 footbridge, 2 road bridge) and
  `deck: PackedFloat32Array` (deck height, level along a bridge: the higher
  bank, at least 1.2 m above water).
- Tool "Bridge" (footbridge in Paths; road bridge once roads exist): drag a
  straight line along one axis from a land cell, over water, to a land cell;
  limit about 60 cells; about $120 a cell. It sets `path` (or `road`) itself
  on the water cells.
- Rules to change: `is_visitor_cell` and the visitor part of `rebuild_all`
  accept water cells that have a bridge; `can_place_path` stays as it is;
  `_on_heights_changed` must not delete a bridged path; `is_vertex_locked`
  locks corners under a bridge; dinosaurs still cannot use bridge cells
  (`is_walkable` unchanged), so a footbridge over a lake inside an enclosure
  is a safe viewing walkway; vehicles need `is_drivable` = walkable or road
  bridge, used for `set_point_solid`.
- `ground_y` and the hover fix: see 3.7.
- Drawing: in `ParkVisuals`, per `VIS_CHUNK`, one merged mesh for all bridge
  cells of the chunk (`bridge_dirty`): deck, rails, a pile every second cell
  down to the lake bed. Minimap colour.

### #2 Buses

- Buildings: "Bus Depot" (kind `bus_depot`, salaries, one bus each, must touch
  a road) and "Bus Stop" (kind `bus_stop`, cheap, 1 x 2, must touch a path and
  a road). `Staff.CREW["bus_depot"] = 1`.
- Bus (extend `Vehicle` with `kind == "bus"`, or a small subclass): drives a
  loop of every stop it can reach on `road_graph`, in an order fixed when the
  set of stops changes (nearest-neighbour from the depot is enough). Waits
  about 6 s at each stop, sets down, picks up to 16. 9 m/s. Plan the loop's
  legs once, not every stop.
- Guests: in `Visitor._route_to_cell`, if there is no walking route, or it is
  longer than about 60 cells, look for a stop within about 25 cells of each
  end joined by road; if found, walk to the first, wait (new state
  `WAIT_BUS`, give up after 90 s with a "bus took too long" thought), ride
  hidden like the safari (`board_tour` / `finish_tour` are the pattern), get
  off at the second, and carry on to the goal. The same for the trip home.
- Path networks joined only by bus must count as reachable:
  `ParkMap._visitor_reachable()` floods through stop-to-stop links, otherwise
  a far enclosure is never "public" and guests never choose spots there.
- Fare: free by default, or priced through `Game.type_prices` under a new
  "Transport" income category (add it to `INCOME_CATEGORIES`).

### #6 Families

Keep `Visitor`; add a `Party` (RefCounted): `members`, `leader`, `surname`,
`kind`. Suggested mix (my estimate of a theme park's gate, not a sourced
figure; mean party 2.7, about a third children):

| Party | Share |
|---|---|
| Couple, no children | 25% |
| Couple + 2 children | 20% |
| Couple + 1 child | 16% |
| One adult alone | 12% |
| One parent + 1 or 2 children | 10% |
| Senior couple | 7% |
| Couple + 3 children | 5% |
| Grandparents + grandchild | 3% |
| Friends, 3 or 4 adults (surnames differ) | 2% |

- Arrivals (`ParkSim`): keep the rate in guests per second; spawn a party
  when the accumulator covers its size, so guest numbers and ticket income
  stay as tuned. Children pay the ticket unless the user wants child prices.
- Behaviour: the leader runs the existing state machine, deciding on the
  party's worst need (highest hunger, lowest energy). Split `_think` into
  perceiving (everyone: excitement, thoughts, own happiness) and deciding
  (leader only). Followers do no pathfinding: each steers to the leader's
  position plus a small slot offset turned by the leader's heading (within
  0.6 m keeps them on a 2 m path), up to 1.3x speed to catch up; when the
  leader uses a building, queues, rides, shelters, flees or leaves, so do
  they. This is cheaper per guest than today.
- Money: one purse on the leader; a purchase costs price x members who need
  it. Feedback stays one entry per member, so the rating code is untouched.
- Knock-on changes: tour jeeps board whole parties (raise `TOUR_SEATS` to 6);
  the resort books one room per party (re-tune `rooms` and the price with
  #12); a dead leader hands over to the next adult; the inspector shows
  "The Garcia family (4)" with each member clickable.
- Check with a headless run that prints, per day, the share of followers
  within 3 m of their leader (aim for 95%+) and the party mix.

### #5b Viewing tower and viewing dome

Both use one new idea: while a guest is "in" a viewing structure their eye is
somewhere else. Add `_eye` (Vector3, default their own position), and a range
and bonus override, to the viewing part of `Visitor._think`.

- Viewing Tower: 3 x 3, kind `viewing_tower`, touches a path, holds 12.
  Guests go there when not yet fully excited, stay about 15 s, see from its
  centre with range 70 m and bonus 2.5. Model: a lift shaft with a glazed
  car, a wide roofed deck at about 9 m.
- Viewing Dome: two buildings. The dome (3 x 3, kind `viewing_dome`) is placed
  inside an enclosure and need not touch a path. The entrance (1 x 2, kind
  `dome_entrance`, touches a path, outside the fence) links to the nearest
  unlinked dome within about 30 cells when placed; save the link by the dome's
  origin. Guests use the entrance, are hidden about 20 s, and see from the
  dome's centre with range 40 m and bonus 3. The tunnel is underground:
  draw a stair portal at the entrance and the dome itself, nothing between,
  so dinosaurs and fences are unaffected. A dome is a building, so animals
  already walk round it and it does not make the enclosure public.
- `_exhibit_spot()` should offer these as destinations too.

### #11 and #12 Building detail, and the big resort

- Each building is one mesh and one draw call; detail must stay inside that
  mesh. Print triangle counts per type first and set a budget (suggest 1,500
  for ordinary buildings, 4,000 for the resort and museum).
- Add to `MeshBuilder`: gable roof, steps, awning, arch. Add surface layers
  to `Tex.surface()` (plaster, roof tile, concrete, a sign board): the array
  has 8 layers of 128 x 128, more are cheap.
- Per building add what reads at game distance: eaves and fascias, plinths
  and steps, chimneys and vents, shutters, sign boards, lamp posts, bins,
  benches, planters, and seated figures on terraces with `Person.bake(...,
  seated = true)` (it exists and is used only for vehicles).
- Resort: 8 x 6 cells, four storeys, two wings round a pool terrace, an
  entrance canopy; 48 rooms, cost about $90,000, upkeep and salaries about
  2.5x. (The old 4 x 3 resort was removed on 2026-12-09; version 1 saves
  no longer load.)
- Look at each with a screenshot (`--demo --select=TYPE --cam=...`), one at a
  time, about 130 frames.

### #4 First and third person

- `Player` (Node3D) drawn with `Person.single`; `CameraRig.mode`: orbit,
  third person, first person. A key (suggest Tab) cycles; entering walk mode
  drops the player at the orbit camera's target on the nearest walkable cell.
- Movement: WASD relative to the view, Shift runs, mouse look with the mouse
  captured. No physics exists in this game; collide on the grid: move x then
  z, and refuse a step that enters water (unless bridged), a building cell,
  or crosses a fence (`ParkMap.can_step` already answers this). Height from
  `ground_y`. Third person: camera about 5 m behind, pulled in when the
  terrain is in the way. First person: eye at 1.65 m, `camera.near` 0.1.
- In walk mode hide the build bar and dock, disable `BuildTool`, show a
  crosshair and one prompt line for the nearest thing within 3 m in front.
- Talking: E on a guest shows a line built from their state and thoughts
  ("I'm starving", then their most recent thought text) and selects them so
  the inspector opens; staff give their `status`.
- Amenities: give the player light needs (hunger, thirst, energy, bladder)
  shown in the walk HUD. E on a shop serves them and counts as a customer;
  on a bench or picnic area they sit; on a tour station or bus stop they
  ride (camera follows the vehicle; do not add the player to `riders`); on a
  viewing platform or tower the camera goes to the deck; at a resort they
  can sleep to the next morning (run at speed 4 until the day turns).
- Leave the player invulnerable for now; say so to the user.
- Check that nothing assumes the camera is high: `VisitorRenderer` culls by
  camera distance (fine), `Clutter` builds round the camera (fine), rain
  follows `rig.target` (move it to the camera in walk mode).

## 5. Questions for the user

None of these blocks work; the defaults above are what I would build. Raise
them when the relevant item is shown:

- #10: plain wheel resizes and Ctrl + wheel zooms while an area tool is
  active. Is that the right way round?
- #10: area bulldoze spares buildings. Wanted?
- #9: the $100 default ticket in a brand-new park (3.1).
- #6: child ticket prices; one room per family.
- #4: can the player be hurt by a loose carnivore?
- #13: the starter set and the tech tree.

## 6. How to check your work

    godot --headless --path . --import                       # parse errors
    godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --savetest=3000     # SAVETEST PASS
    godot --headless --path . --fixed-fps 60 -- --demo --brushtest                   # BRUSHTEST PASS
    godot --headless --path . --fixed-fps 60 -- --scratch --speed=4 --simtest=30000 --feedback
    godot --headless --path . --fixed-fps 60 -- --load=test --speed=4 --simtest=12000 --feedback

The last one runs the user's Day 73 park: copy `slot1.json` over `test.json`
in the saves folder first (never write to `slot1`-`slot3` or `quick`; note
that `--savetest` overwrites `test.json`). It is the best regression test
for guest behaviour on a large park, and takes about ten minutes with 900
guests. A day is 3,600 frames at `--speed=4` (7,200 since section 10).

Reference results with the section 2 changes in place are appended below by
the last runs (section 7).

## 7. Reference results (2026-12-07, after the section 2 changes)

`--scratch --speed=4 --simtest=30000` (starter park, one species, cost $29,325):

| Day | 3 | 4 | 5 | 6 | 7 | 8 | 9 |
|---|---|---|---|---|---|---|---|
| Rating, old code | 4.56 | 3.55 | 3.54 | 3.95 | 4.30 | 4.36 | 4.30 |
| Rating, now | 4.52 | 4.28 | 4.21 | 4.22 | 4.17 | 4.08 | 4.06 |
| Profit, old code | 5,862 | 5,970 | 16,042 | 8,858 | 12,394 | 14,420 | 11,988 |
| Profit, now | 6,594 | 9,508 | 16,874 | 12,852 | 12,354 | 12,508 | 13,714 |

Money at the end of the run: $236,283 before, $243,071 now, so the economy
target still holds. The old run had one storm in 8 days and it cost a full
star on day 4; the new run had none. The starter park now sits near 4 stars
because of the one-species ceiling, and its advice list reads: Dinosaurs -0.8
(66% thrilled, one species), Crowding -0.4 (4.1 guests per path tile; the
scripted park has a single 26-tile path), Amenities -0.4, Safety -0.2.

`--demo` (two species, every building): 3.6-4.4 before, 4.6-4.8 now.

User's Day 73 park (`--load=test`): 1.1-1.8 before, 3.8-4.2 now (section 3.1).

One change was made after these runs and only checked with a short run: the
"too far" comments now wait until a need is above 0.9 (they fired at 0.78,
which caught guests who merely got hungry on the safari). Ratings are not
affected; the share of guests making those comments will be lower than the
figures in 3.1.

## 8. Second session: R&D, fences, roads, bridges (2026-12-07)

Built to the plans in section 4, with these differences and details.

**#13 Park development.** `Game.TECH` (seven projects; Security added),
`Game.tech_for(key)`, `Research.unlocked / project / projects_done`,
`is_unlocked`, `project_problem`, `start_project`, `unlock_all`, signal
`unlocked_changed`. Lock keys are building types or tool names:
`BuildTool.lock_key(tool, arg)` (`"high_fence"`, `"bridge_foot"`,
`"bridge_road"`, `"road"`, `"causeway"`, `"track"`). The flyout greys locked
items rather than rebuilding categories (`Hud._refresh_locks`). Old saves
(no `"unlocked"`) get everything. `--demo`, `--zoo`, `--models` unlock all;
`--scratch` researches Sanitation, Engineering, Guest Services, Catering,
Hospitality as money allows. Objective `tech1`. Transit (buses) is in
`TECH`; the Immersion (dome) project is not yet: add it with the dome.

Economy with R&D (`--scratch --simtest=30000`): ratings 4.57, 4.34, 4.19,
4.10, 3.95, 4.14, 4.15 (days 3-9), profit 6.5k-18.6k a day, end money
$207k vs $243k without R&D (the research spend). Target still met.

**#5a Fences.** `ParkMap.FENCE_TYPES` (basic 400 hp $60; high 2,400 hp $180;
2,400 because an enraged Tyrannosaurus deals about 1,600 before giving up),
`fence_kind_h/_v` (saved), `edge_kind`, `edge_max_hp`, `upgrade_fences`,
`broken` values are the kind, `region_weak` / `is_region_weak` (computed in
`ensure_regions`). Species with `"security": 1` (Brachiosaurus, Spinosaurus,
Tyrannosaurus): lose comfort in a weak pen, test basic fence about once a day
when grown (`_start_rampage(true)`), and do 4x damage to it. The high fence
tool drags over basic fence to upgrade it for the difference. Drawn with a
concrete footing, steel posts, five rails and a hazard band. `--fencetest`.

**#3 Roads.** `ParkMap.road` (saved), `add_roads`, `remove_road`,
`can_place_road` (may cross paths; gates where a road crosses a fence),
`OFFROAD_WEIGHT` 12 on `vehicle_grid` (set in bulk in `rebuild_all` with
`fill_weight_scale_region`: no measurable cost in `--bench`). Staff vehicles
park on a road beside home and drive at 60% off-road. Tarmac is the sixth
ground layer; the road weight is `1 - COLOR.a` (terrain.gd sets alpha 0 on
road vertices). The demo has a service road with a gate. `--roadtest`.
Buses do not exist yet, so only rangers and mechanics use roads.

**#7 Bridges.** `ParkMap.bridge` (kind 1 foot / 2 road, + 4 if it runs along
z) and `deck` (saved). `bridge_plan(a, b, kind)`, `add_bridge`,
`remove_bridge` (whole bridge; bulldoze does this), `bridge_cells`,
`is_drivable`, `ground_y(x, z)` (deck slopes cell to cell and meets the bank
at the ground height of the shared edge). Visitors, cleaners, vehicles,
litter and `cell_center` use `ground_y`; dinosaurs keep `height_at`. Hover
uses the water surface over water. Bridges are drawn in the fence chunk
meshes (no extra draw calls). Causeway: `Terrain.raise_rect` (raise only,
respects locked corners), refunded if it raised nothing. `--bridgetest`,
`--bridges` (builds one of each near the landing and prints where).

**#2 Buses.** Buildings `bus_depot` (one bus, `Staff.CREW`) and `bus_stop`
(must touch a path and a road), research project Transit. `Staff.bus_route`
(stops in nearest-next order from the first depot; empty unless a depot and
two usable stops), `stop_walk_cell`, `stop_road_cell`, recomputed every
staff tick (`_update_buses`); it hands `ParkMap.set_bus_links` the stops'
pavement cells, and `_visitor_reachable` floods across them, so a network
joined only by bus is reachable and its enclosures public. Vehicle kind
`"bus"`: loops the route, 9 m/s (60% off-road), 6 s at each stop, 16 seats.
Guests (`Visitor._route_to_cell`): walk if the route is 60 cells or less;
otherwise (or with no walking route) `_plan_bus` tries the three stops
nearest each end (at most 30 cells' walk each) and takes the bus if it beats
85% of the walk. States `WAIT_BUS` (gives up after 120 s: "bus_slow" comment,
no rating penalty) and `RIDE` (hidden). Repaths use `_walk_route` so a trip
survives graph changes. Fare: free (no "Transport" income yet). `--bustest`.
Not done: several depots each running their own loop (all buses share one
route), and bus stops in `--scratch`.

**#6 Families.** `scripts/entities/party.gd`: `Party.KINDS` (the mix in the
plan, mean about 2.7, a third children), `roll`, `members`, `leader`,
`followers`, `worst(field)`, `slot(m)`, `label`, `remove` (passes the lead
and purse to the next adult; `Visitor.take_lead`). `ParkSim.spawn_party`
(one surname except friends, one home, purse pooled on the leader, everyone
pays the ticket); arrivals still run at the tuned guests-per-second rate.
The leader runs the state machine using `_need(field)` (the party's worst);
followers (`is_follower`) run `_follow` instead of the state machine: copy
the leader's state, activity and hidden flag, walk to a slot behind them
(1.3x speed to catch up, snap if over 10 m away), and perceive for
themselves (excitement, comments, happiness). Services in `_finish_wait`
apply to each follower who `_wants` it, paid per head from the purse
(`_apply_service`). Tours seat whole parties (6 seats), buses count party
sizes, one resort room per party, the party leaves together. `--scratch`
prints a `parties` line each day: followers within 3 m of their leader 100%.
Economy (`--scratch`): profit days 3-9 5.1k, 9.4k, 9.4k, 13.6k, 15.7k,
9.7k, 11.2k; ratings 4.6 to 4.0; target still met.

**#5b Viewing tower and dome.** `viewing_tower` (3 x 3, Exhibits project),
`viewing_dome` (3 x 3, anywhere, e.g. inside a pen) and `dome_entrance`
(1 x 2, touches a path; Immersion project, needs Exhibits and Security).
Buildings with a `"view"` entry (`range`, `bonus`, `height`, `time`) serve
`"view"`: `Building.view_eye()` is where a guest inside sees from (a dome
entrance uses `linked_dome()`, the nearest dome within 30 tiles, worked out
when needed, so nothing extra is saved). `Visitor._think` uses that eye,
range and bonus while the guest (or their leader) is using it. Guests go
once (`_viewed`), when below 80% of their excitement ceiling. Not done: a
tower capacity limit (it holds any number), and a stair or tunnel mesh
beyond the entrance kiosk. `--viewtest`.

**#12 The big resort.** `resort` is now 8 x 6 cells, 48 rooms, $90,000,
upkeep 3,000 and salaries 1,000 (`Building._grand_resort`: a four-storey
main block, three-storey wings round a pool courtyard with balconies,
loungers and sunshades, an entrance canopy; `_flat_window` is a two-box
window for big facades). The old 4 x 3 hotel was removed for good on
2026-12-09 (Matt): version 1 saves no longer load. `--scratch` (it buys the hotel once money is over
$150,000, on day 5): profit days 6-10 18.4k, 26.3k, 16.1k, 17.1k, 18.0k
(was 13.6k to 11.2k), about 100 guests staying, $217k on day 10 (was
$196k), rating 3.9 to 4.3. The hotel pays back in about five days. The
extra guests outrun two cleaners (litter 42% of tiles); the scripted park
never adds a third.

**#4 Walk mode.** `scripts/entities/player.gd` (`Player`, `Game.player`,
always in the scene, drawn only while walking). Tab cycles
`CameraRig.mode`: orbit, third, first. Entering drops the player on the
nearest path to the view; leaving centres the view on them. Mouse captured
(released while the menu is open or the window loses focus); third person
pulls the camera in front of hills, buildings and trees; first person uses
`camera.near` 0.1 (third keeps 0.3). Movement: WASD relative to the view,
Shift runs, x then z so walls slide; blocked by buildings, open water, the
map edge, fences, and stepping onto a bridge from the side; height from
`ground_y`. E (or F) uses `Player.target()`: talk to a guest
(`Visitor.speech()`: a pressing need, else their newest thought) or staff
(their status), selecting them; at a building: eat, drink, restroom, sit,
souvenirs, museum, tour (the jeep leaves 4 s after they board, even
empty: `Vehicle.player_aboard`), viewing platform, tower and dome (camera
to the view eye), bus stop (the bus picks them up; E at a later stop gets
off), resort (sleep at speed 4 until the day turns). Needs grow only while
walking. The player is invulnerable. In walk mode `BuildTool.set_walking`
switches the tool off (Esc still opens the menu), the HUD hides the dock,
build bar and camera buttons and shows a crosshair (first person), the
prompt, the last reply and the needs; the sun uses one unsplit shadow map
over a shorter range (`main._apply_shadows`). Flags: `--walk[=first]`
(screenshots), `--walktest`. Not done: the player's bus ride is untested
by a script; no collision with dinosaurs or guests; rain still follows
`rig.target` (which tracks the player, so it works).

**Fence inspection and water fences** (asked for after the plan). Clicking
a fence opens it in the inspector (`FencePart`, `Hud._fill_fence`): its
health or that it is destroyed; whether it is incomplete (the same area on
both sides), separates open areas, is part of one exhibit's fence or
divides two; for each exhibit its name (from the species inside), size, the
state of its whole fence (sections, high-security, damaged) and an upgrade
button with the total price for the sections still ordinary; and the fence
line as a whole (with an upgrade for the line when it closes off nothing).
`--fenceinspect` splits the demo's predator pen: the 20-section divider is
in both halves' fences; upgrading the west half charged 56 sections, the
east then 36. Fences can be built in water (`can_place_fence` only refuses
bridge decks); they do not change regions, since animals never enter water.

Noticed, not fixed: at ground level a thin dark line can cross the view
(seen from walk mode and from a very low orbit camera, never from the usual
height); not tracked down: it is not the shadow splits, terrain chunk seams
or the person shader.

Noticed, not fixed: in `--demo --breach` the Allosaurus starts at hunger 0.7
and starves on day 2 after recapture; the committed code does the same.

## 9. Guest reach and the length of the day (experiment, 2026-12-07)

Question: guests rarely reach the far side of a big park, even with buses.
Would a longer day help? Measured on the user's Day 96 park (256 cells, gate
on the west edge, five buses on one 15-stop loop, Tyrannosaurus about 220 m
from the gate) with `--load=test --speed=8 --disperse=N`, which now prints
`REACH` lines (per departing guest: farthest point from the gate, species
seen, bus use; money per day and per minute of play). One run per variant,
so differences under about 10% are noise. Day guests only unless said.

| Variant | Stay (game-s) | Median farthest | Reached 250 m | Saw Tyrannosaurus | Resort guests saw it | Species seen | Bus trips a guest | Income per minute |
|---|---|---|---|---|---|---|---|---|
| Day 240 s (now) | 279 | 117 m | 5% | 5% | 28% | 1.58 | 0.11 | $25.3k |
| Day 480 s | 485 | 147 m | 19% | 21% | 50% | 2.15 | 0.24 | $26.1k |
| Day 720 s | 664 | 176 m | 32% | 33% | 55% | 2.23 | 0.32 | $21.7k |
| Day 240 s, visits twice as long | 465 | 147 m | 19% | 21% | 40% | 2.06 | 0.24 | $26.7k |
| Day 240 s, walking 1.5x faster | 284 | 122 m | 10% | 12% | 52% | 1.75 | 0.15 | $28.5k |
| Day 240 s, buses skip empty stops | 274 | 108 m | 5% | 4% | 33% | 1.38 | 0.15 | $27.7k |
| The same, and new arrivals ignore 80% of the distance to an unseen species | 280 | 112 m | 6% | 8% | 42% | 1.71 | 0.15 | $27.4k |

Time in the park is what limits guests: a bus trip to the far stops takes
about 120 game-seconds each way, most of a day guest's visit. Bus and
destination changes alone do nothing at 240 s. Doubling the day (or the
visit) quadruples the share who see the far star; tripling it gives less
again and costs 14% of income per minute. The longer-day runs left daily
costs alone, so their profit per day is not comparable; with a 600 day-guest
ceiling (`ParkSim.MAX_VISITORS`) tickets per minute fell 32% at 480 s and
resort and food income rose to make it up.

Done since: see section 10. Not run: 360 s, a larger walking budget, more
buses, 480 s with the bus changes.

## 10. The 480-second day and no guest ceiling (2026-12-07)

`Game.DAY_LENGTH` is 480 game-seconds and `ParkSim.MAX_VISITORS` is gone: the
only limit on day guests is what the dinosaurs draw (`BASE_CAP` + attraction x
`CAP_PER_WOW`), with resort guests on top.

Scaled so that a minute of play costs what it did:

- doubled: every building's `upkeep` and `salaries`, `DINO_UPKEEP`,
  `Staff.WAGES`, breakdown and illness chances per day, the profit objective
  ($10,000 a day);
- halved: research and dig `days`, `Game.GROW_DAYS`, `Grounds.GROW_DAYS` and
  `CARE_DAYS`, `Events.STORM_GAP_DAYS` (5 to 2) and `FIRST_STORM_DAY` (3 to
  2), carcass time, `Manager.DISMISS_DAYS` and `POST_DAYS`, the guest
  services report interval, exercise deadlines (5, 2, 4, 4, 5, 4 days to 3,
  1, 2, 2, 3, 2; Storm Season's four storms fall in two days; Red Ink asks
  for $5,000 a day);
- left alone: everything timed in game-seconds (needs, walking, staff work,
  incubation, lab time, weather), dinosaur lifespans (far longer than any
  park), `Visitor.MAX_NIGHTS`, and the ticket and room prices. A first
  version raised the ticket to $125-150 and doubled room rates; the user's
  park then made $6k a minute against $1-4k before, so they went back. With
  prices unchanged about a third fewer guests come through the gate in a
  minute, each spends about twice as much inside, and more book rooms.
- `Medical.GUEST_DAYS_PER_EMERGENCY` is still 1,000 (so emergencies are half
  as frequent per minute of play); `MEAN_RISK` is 1.2 (guests are tired and
  thirsty for more of a longer visit).

Saves are version 3 and record `day_length`. A version 2 save loads through
`SaveSystem._migrate_v2` (the manager's quiet periods) and
`Grounds.from_dict` (grass and garden clocks, via `Game.day_rescale`); the
day number, money, prices and research in progress are kept as they are.

Measured (one run each, `--speed=8`; differences under about 10% are noise).

User's park, three 480 s days from the old save (two whole days counted):

| | 240 s day, 600 cap (four runs) | 480 s day, no cap |
|---|---|---|
| Day guests drawn at once | 600 (the cap) | 655 |
| Guests in all | 880-1,030 | about 1,150 |
| Income per day | $101k-114k | $218k |
| Running costs per day | $97k | $195k |
| Profit per day | $4k-17k | $23k |
| Income per minute of play | $25.3k-28.5k | $27.2k |
| Profit per minute of play | $1.1k-4.2k | $2.9k |
| Day guests: median farthest point | 108-122 m | 140 m (147 m in the tuning run) |
| Day guests who reached 250 m | 5-10% | 18% |
| Day guests who saw the Tyrannosaurus | 4-12% (5% in the plain run) | 14% (22% in the tuning run, 21% in the six-day experiment) |
| Rating (mean over the run) | 3.64-3.88 | about 3.6 |

`--scratch`, nine days (starter park $29,325; the script buys more as money
and days allow, and its purchases are gated by day number, so they come
later in play time than before):

| Day | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 |
|---|---|---|---|---|---|---|---|---|---|
| Profit, 240 s day | 92 | 4,074 | 8,644 | 8,580 | 12,496 | 20,910 | 16,798 | 17,320 | 14,970 |
| Profit, 480 s day | 2,644 | 14,540 | 11,140 | 31,640 | 32,840 | 23,872 | 23,310 | 25,526 | 29,762 |

The starter park is in profit from day 1 and has paid back its cost early on
day 4 (about 25 minutes of play; it was day 5, about 19 minutes). Over the
first 36 minutes of play it made about $76k against $104k before: the first
quarter of an hour is level and the gap is the day-gated purchases.

Not verified: each exercise was only checked to set up, fail and win
(`--exercisetest`), not played, so the new deadlines and Red Ink's $5,000 are
estimates; frame rate with the larger crowd was not measured (the draw rose
from 600 to 655, which did not seem to need it; a park with more animals has
no ceiling now); the user's save holds no grass data, so the grass-clock
conversion in `Grounds.from_dict` ran on no real save (`--migratetest` checks
the rest); emergencies came out at 3 in 2,250 guest-days, too few to judge.

## 11. Exhibits that matter (plan agreed 2026-12-09)

From a comparison with OpenRCT2's design, checked against `dev`. Matt agreed
that trees and hills block the view and that exhibit quality changes how many
guests come. Taken: exhibit quality, map overlays, per-building books, guest
memories, a test runner. Dropped, with reasons: a game-action system (pays
for undo, replays and multiplayer, none planned; Dave already acts through
the player's own functions), a central scheduler (decisions are already
staggered), content in `.tres` files, a split of simulation and scene (350 to
700 guests by design), a new price model (limits already differ per guest),
supply deliveries. Staff zones: later, once overlays show where cover is thin.

| Phase | What | State |
|---|---|---|
| 0 | `tools/test/run_all.sh`; `LEDGER` check in `--simtest` | done |
| 1 | `ParkMap.sight`, `Dinosaur.showing`, thoughts `hidden_dino`, `unhappy_dino`, `saw_hunt`, `saw_swim`, `--sighttest` | done |
| 2 | `scripts/exhibit.gd`: one `Exhibit` per exhibit region with four scores (Welfare = mean comfort; Visibility and Show = averages of what guests there really got; Access = viewing places against guests wanting them) and a mark out of 10, refreshed one exhibit a second; shown in the fence inspector with the weakest score's cause; `ParkSim.report` scales each animal's draw by its exhibit's mark, 0.7 to 1.25, centred so today's parks come out where they are; Dave advice `exhibit:<region>:<score>`; an "exhibit" intent for the question box | next |
| 3 | Minimap modes and a large view: guests (crowd blocks), unmet needs (where "too far" thoughts were formed), viewing (path cells by sight of an animal), takings, staff reach. Tints in the map picture, since the terrain's vertex channels are full (3.6) | |
| 4 | `Building` keeps seven days of income, customers and refusals; a cost line (upkeep + wages); a Buildings table in Finances; price-change days in the inspector; Dave on a building losing money three days running | |
| 5 | Optional: guest traits `nature` and `comfort` beside `_thrill` | |

Measured for phase 1 (same seed, before and after):

| | Before | After |
|---|---|---|
| `--scratch` profit, days 2 to 6 | 4,898 / 5,830 / 10,878 / 12,630 / 31,152 | 7,226 / 4,454 / 13,778 / 18,718 / 17,906 |
| `--scratch` rating, days 3 to 7 | 4.89 / 4.79 / 4.70 / 4.68 / 4.37 | 4.62 / 4.91 / 4.90 / 4.56 / 4.27 |
| `--demo` rating, day 3 | 4.65 | 4.77 |
| A guest 20 m from one Edmontosaurus, 20 s | 0.110 excitement in the open | 0.013 through 9 cells of trees |

Not measured: the user's Day 144 park (its save is not in the repository:
run `--load=test --speed=4 --simtest=30000 --feedback` and look for
"could hardly see the animals"), and the frame rate on the laptop.
