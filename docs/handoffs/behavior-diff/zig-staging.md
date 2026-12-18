# Staging behavior scenarios headlessly in the Zig game (0.4.0+, branch `dev`)

Repo: `/home/user/dinosaur-park` (HEAD `1c50a66c`, 2026-12-18). Zig 0.17.1 at `/root/.local/bin/zig`.
Paths below are relative to the repo. "Validated" means I compiled and ran it on 2026-12-18 (scratch probes
in `/tmp/simdiff-probe/`, outside the repo; the full staging recipe is reproduced in section 8).

Units and conventions used everywhere:
- Clock: `clock.HZ = 15` ticks a second, `clock.TICK = 1/15` (`src/integration/clock.zig`). One `s.step()` is
  exactly one tick, whatever `s.time.speed` says (speed only matters for `frame(ns)`).
- Park day = `settings.day_length` 480 s = **7200 ticks** (`economy.dayTicks(data)`, `src/game/economy/economy.zig:17`).
  Parks have **no night** (`wildlife.dark(s)` is false). Reserve day = 7200 daylight + 3600 night = **10800 ticks**
  (`reserve.dayTicks(&s)`, `src/game/survival/reserve.zig:20`); `reserve.clockMinutes(&s)` (:30) reads 06:00 at tick 0.
- Map: cell = 2 m. Cell (x,z) spans meters [2x, 2x+2); its center is (2x+1, 2z+1). Sea level y = 0. Sizes 128/192/256/384.
- Heading `h` in radians, forward vector = (sin h, cos h): heading 0 faces +z.
- Entity positions (`Entity.x/y/z`, dino and stock rows, guest rows) are meters.

---------------------------------------------------------------------------------------------------
## 1. Creating a Simulation

### Boilerplate (every probe)
```zig
const std = @import("std");
const park = @import("park");                                   // src/kernels/standalone.zig
const sim = @import("src/game/simulation/simulation.zig");
const island = @import("src/world/island.zig");
const Catalog = @import("src/integration/catalog.zig").Catalog;
const Capture = @import("src/saves/format.zig").Capture;

pub fn main(init: std.process.Init) !void {
    const a = init.gpa;
    var catalog = try Catalog.defaults(a);                      // catalog.zig:106
    defer catalog.deinit();
    defer park.world.shutdown();                                // the native World is a process singleton
    try park.jobs.start(init.io, 1);                            // jobs.zig:217, worker threads (1 = caller only)
    const land = try island.create(a, &catalog, 12345, 128);    // bytes must outlive the Simulation
    defer a.free(land.bytes);
    var s = try sim.Simulation.init(try Capture.parse(land.bytes), a);   // simulation.zig:101
    defer s.deinit();
    const data = s.catalog.?.data();                            // species, buildings, settings
    ...
}
```
`island.*` installs the map into the World itself: do **not** call `sim.loadMap` after it. Only a save read from
disk needs `try sim.loadMap(input, a)` (simulation.zig:48) before `Simulation.init` (see `tools/comparison/litter.zig`).

### Which island (`src/world/island.zig`)
| Want | Call | Notes |
|---|---|---|
| Empty park, tick 0, sandbox | `island.create(a, &catalog, seed, size)` :51 | `progress.mode = .sandbox`, `s.research == null`, cash 250000. Natural terrain (hills, trees, lakes) – flatten it yourself (section 2). |
| Empty island in a mode | `island.createMode(a, &cat, seed, size, mode)` :88, `createAt(..., mode, tick)` :92 | `mode`: `.park`, `.sandbox`, `.reserve` (`island.Mode`). |
| Fresh reserve with stock | `island.start(a, &cat, seed, size, .reserve, stock)` :60 | `island.Stock = enum { normal, empty, full }` :56. Tick 0 (06:00). |
| Same, at a chosen tick | `island.startAt(..., mode, stock, tick)` :70 | Stocking runs through the `stock_island` command. |
| What the real game uses | `island.openingTick(&catalog)` :66 | 30% into day 1; `view.zig:4563` passes it to `startAt`. |
| Showcase layout (raw) | `island.showcase(a, &cat, seed, size, mode)` :101 | Layout only. The shipped recipes are below. |

Shipped recipes (`src/game/openings/showcase.zig:13`, `create(init, args, out)`):
- **showcase**: `island.showcase(3, 192, .park)`, clock jumped to day 13, animals installed, then half a day of
  real play. Result: tick 90226, 30 animals, 212 guests. From a probe:
  `try @import("src/game/openings/showcase.zig").create(init, &.{ args[0], "showcase", "--save", path }, &w.interface);`
  (exactly what `tools/comparison/herd.zig:368` does; 0.65 s), then load the save (`readFileAlloc`, `Capture.parse`,
  `sim.loadMap`, `Simulation.init`). CLI: `tools/run.sh showcase --save F`.
- **starter**: `island.showcase(12345, 128, .sandbox)` + `data/examples/operations.json` (sandbox grants) advanced 3320 ticks.
  CLI: `tools/run.sh starter --save F`.
- **There is no `--scratch` equivalent.** The closest "bought at full price" park is
  `park new 12345 128` (mode park) + `park commands start.save data/examples/park.json 41200` (as `tests/year.sh` does:
  expeditions, studies, paid hatching; opens around day 6). `data/examples/open.json` (15 commands, opens at
  tick 495) is the quickest small open park; the `visitor_test` `Fixture` uses it with credit.

### Clock, time of day, season
- `s.time.tick` (u64) is the clock; `park.world.get().tick` mirrors it (set at the start of every step).
- Step: `try s.step();` (simulation.zig:253). Step N: `for (0..n) |_| { try s.step(); drain(&s); }`.
- Park time of day = `(tick % 7200) / 7200`. Day number = `1 + tick / dayTicks` (`Economy.init`, economy.zig:32).
  Reserve: `wildlife.prepare` copies `day`, `day_fraction`, `storm`, `severe`, `dark` into `p.herd.ecology` /
  `p.herd.kernel.env` each tick (wildlife.zig:52).
- Season (weather.zig): a 24-day year, wet first half, dry second. Read it as `weather.at(s.input.seed, tick, 0, day).wet`
  in a park and `reserve.season(&s).wet` (reserve.zig:37) in a reserve; the `season` event fires on change.
- **Jump to a time of day / season:** best, create at that tick (`island.createAt(..., mode, tick)` or `startAt`).
  To jump an existing sim, copy the showcase pattern (showcase.zig:34): before any step,
  ```zig
  s.time.tick = T; park.world.get().tick = T;
  s.economy = @import("src/game/economy/economy.zig").Economy.init(data, T);   // cash resets to start money
  ```
  Jumping mid-run skips day closes and per-day bookkeeping; do it once, at the start.

---------------------------------------------------------------------------------------------------
## 2. Editing the world in code

All changes go through commands or `edit.apply`; both pay. Money: `try s.submit(.{ .grant = 1_000_000 });` (10_000,
100_000 or 1_000_000; sandbox only, else `SandboxRequired`, command.zig:137); in park mode write
`s.economy.?.cash = X;` as the adviser tests do (adviser_survey_test.zig:69).
`s.submit(action) !void` (simulation.zig:204) executes immediately and **returns the refusal as an error**
(it also emits a `.rejected` event). The `command.Action` union (command.zig:14) has: `edit`, `line`, `bulldoze`, `grass`,
`sculpt`, `remove`, `sell`, `build`, `relocate`, `demolish`, `hatch`, `incubate`, `expedition`, `study`, `project`,
`wildlife`, `owner`, `staff`, `dispatch`, `open`, `feeder`, `price`, `borrow`, `repay`, `grant`, ...
In a reserve only terrain/tree/rock edits and `carnivore_feeder` builds are allowed (command.zig:150).

### Terrain, water, trees, fences, paths: `edit.apply(&s, &.{...})` (`src/world/edit.zig:141`)
`edit.Action{ tool, x, z, width = 1, depth = 1, amount = 1, axis = .x, length = 1, shape, size }` (:77), in cells.
`edit.Tool` (:27): `raise, lower, level, smooth, path, road, track, bollard, remove_*, bridge_*, tree, giant_tree, rock,
clear, fence, high_fence, gate, open_gate, close_gate, ungate, remove_fence`.
- `level` sets an **absolute height in meters** (`amount`), range sea−6 .. sea+72. `amount = -1` on a few cells digs a
  pond (as `open.json` does). `raise`/`lower` move by `amount`.
- `clear` removes trees and rocks on the rectangle; `tree`, `giant_tree`, `rock` place them.
- `fence` with `axis = .x` at (x,z) is the edge on the north side of cell (x,z), running +x for `length` cells.
  `axis = .z` is the west edge of (x,z), running +z. A rectangle x0..x1 × z0..z1 is four calls (see below).
  `high_fence` is the taller kind. `gate` (length 2) goes on an existing fence; `open_gate`/`close_gate` toggle it.
- `path` / `road` with `width`/`depth` paint a rectangle. Straight runs can also use
  `s.submit(.{ .line = .{ .tool = .path, .x, .z, .to_x, .to_z, .width } })` (edit_line.zig:25) or `edit.line(&s, req)` (:189).
- `edit.purchase(&s, actions)` (:148) publishes the edit and returns the `Invoice` unpaid (`apply` = `purchase` + `pay`);
  `edit.quoteBatch(&s, actions)` prices without publishing.
- Validated rectangle exhibit with a pond, gate and paths (cells 44..84 × 34..74):
```zig
const edit = @import("src/world/edit.zig");
try edit.apply(&s, &.{
    .{ .tool = .level, .x = 40, .z = 4, .width = 48, .depth = 76, .amount = 2 },   // flat at 2 m
    .{ .tool = .clear, .x = 40, .z = 4, .width = 48, .depth = 76 },                // no trees or rocks
    .{ .tool = .level, .x = 60, .z = 50, .width = 4, .depth = 4, .amount = -1 },  // 4x4 pond
    .{ .tool = .fence, .x = 44, .z = 34, .axis = .x, .length = 40 },               // north side
    .{ .tool = .fence, .x = 44, .z = 74, .axis = .x, .length = 40 },               // south side
    .{ .tool = .fence, .x = 44, .z = 34, .axis = .z, .length = 40 },               // west side
    .{ .tool = .fence, .x = 84, .z = 34, .axis = .z, .length = 40 },               // east side
    .{ .tool = .gate, .x = 62, .z = 34, .axis = .x, .length = 2 },
    .{ .tool = .path, .x = 64, .z = 12, .depth = 20 },                             // entrance spur
    .{ .tool = .path, .x = 44, .z = 32, .width = 40 },                             // along the north fence
});
```
**Regions are recomputed automatically**: `Draft.install` (edit.zig:323) bakes a new map (`g.bake`), bumps
`region_rev` and the other revisions, refreshes routes (`routes.refresh`) and feeders. Query afterwards with the map:
```zig
const m = &park.world.get().map;           // kernels/map.zig
m.regionOf(cx, cz) (:1638)  m.isExhibit(r) (:1671)  m.regionLargest() (:1666)
m.isWater(cx, cz) (:851)    m.isWalkable(cx, cz) (:887)  m.treeAt(cx, cz) (:847)  m.groundY(x_m, z_m) (:744)
```
(Validated: inside = region 1, `isExhibit` true; outside = region 0; pond cell `isWater`.)
An exhibit is a fenced region that is neither the largest region nor public.

Caveats:
- **Edit before you spawn.** `install` runs `visitResidents(..., protect)`; brushes over people, vehicles and animals are refused or skip them.
- **Do not use kernel-level `m.setCell` / `m.setEdge` / heights** (as `behavior_test.habitat` does) in a full Simulation:
  they are not in `s.input.map`, so the checkpoint loses them and the next `edit.apply` (`Draft.init`, :281, restores
  from `s.input.map`) silently discards them.
- `edit.apply` returns `error.NoChange` when nothing changes.

### Buildings: `s.submit(.{ .build = construction.Build{...} })`
`Build{ type, x, z, rotation = 0, door, dome, food_theme }` (`src/game/buildings/construction.zig:18`), `build(s, req) !u32` (:89) returns the lot id.
- The building's **front must touch a path** or it fails with `BuildingNeedsPath`. Validated: a `food_stand` at
  (58,30) and a `cleaning_hut` at (70,30) with the path row at z = 32, rotation 0. `open.json` puts viewing platforms at
  z = 29 with `rotation = 2` and the path at z = 28, so rotation 0 faces +z, 2 faces −z.
- Construction takes `HZ * min(10, 1 + area/4)` ticks (building_records.zig:77): 2 s for a small stand, then a
  `completed` event; staffed buildings then emit `hired`.
- **The first `entrance` needs a completed `park_hq` and an exhibited dinosaur** (`canOpen`, construction.zig:46,
  else `HeadquartersRequired` etc.). The park **opens itself** when the first entrance completes (`park_opened`);
  a later `.open = true` returns `NoChange` (catch it). `setOpen(s, yes)` :234.
- Ids (data/source.json): `entrance, park_hq` (unique, free), `food_stand, drinks_stand, restaurant, restroom,
  picnic_area, shelter, souvenir_shop, playground, first_aid, helipad, bus_stop, bus_depot, ranger_station,
  ranger_station_small, maintenance, maintenance_small, cleaning_hut, landscaping_shed, guest_office,
  security_post, staff_lodge, hatchery, herbivore_feeder (1x1), carnivore_feeder (2x2, "Livestock Feeder": lets out a live
  goat or pig four times a day), tour_station, viewing_platform, viewing_tower, viewing_dome, resort`.
- Feeders: put them inside the exhibit; toggle with `s.submit(.{ .feeder = .{ .id = lot, .on = true } })`.
- Research unlocks apply in park mode (`available`, :74); sandbox (`island.create`) has no research.

---------------------------------------------------------------------------------------------------
## 3. Spawning and configuring

`const p = &s.population.?;` (`Population{ registry, herd: DinoBatch }`, population.zig). Rows live in the native kernel
`p.herd.kernel` (`src/kernels/animals.zig`); plans and ecology in `p.herd.plans[i]` / `p.herd.ecology`.

### Dinosaurs (`src/game/dinosaurs/hatch.zig`)
- `hatch.spawn(p, data, .{ .species = "triceratops", .x = cx, .z = cz }) !Handle` (:223): the park incubator path, free,
  no research check, **hatchling** (growth 0, juvenile), must be in an exhibit in a park (`ExhibitRequired`).
  The paid command is `s.submit(.{ .hatch = .{ .species, .x, .z } })` (research-gated in park mode).
- `hatch.founder(p, data, req, male: ?bool)` (:234): reserve only (`ReserveRequired`), an **adult** founder, sex chosen or random.
  Command form: `s.submit(.{ .wildlife = .{ .release = .{ .species = "edmontosaurus", .x, .z } } })`.
- `hatch.spawnWithGenome` (:229), `hatch.hatchNest` (:240) for nest hatchlings.
- Species ids: `edmontosaurus, deinonychus, thescelosaurus, deinosuchus` (aquatic), `stegosaurus, allosaurus,
  ankylosaurus, triceratops, quetzalcoatlus` (flies), `brachiosaurus, spinosaurus` (aquatic), `tyrannosaurus`.
  `data.species[p.herd.plans[i].wild.species].id` gives the id back.
- Adult in a park (validated):
```zig
const h = try hatch.spawn(p, data, .{ .species = "triceratops", .x = 50, .z = 40 });
const d = p.herd.kernel.dinoRow(h.index);
d.growth = 1; d.shown = 1; d.age = d.grow;          // grown up
p.herd.plans[h.index].growth.resize(d);             // dinos.zig:67, mass, girth, speed follow
```
- Sex: incubator spawns take it from a hash of species and hatch number (seed-independent, hatch.zig `prepare` :71).
  Force it: `d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | sp.MALE);` (clear with `& ~sp.MALE`), where
  `sp = park.spatial` (MALE = 2048). Prefer `founder(..., male)` in a reserve.
- Needs and health are plain `f64` row fields, 0..1: `d.hunger`, `d.thirst`, `d.health`, plus `d.age`, `d.life`, `d.growth`.
  `prepare` sets hunger 0.1–0.3 (incubator), 0–0.1 (founder), thirst 0.1–0.3. Overwrite after spawning.
  Illness: `wildlife.startIllness(&s, h)` (wildlife.zig:536) or the `DF_SICK` bit in `d.dflags`
  (`tools/comparison/staff.zig:96`). Hunger or thirst ≥ 1 drains health (90 s in a park); `health <= 0` or `age > life` kills (animals.zig:2298).

### Goats and pigs
- Any mode: `const number = try stock_birth.grown(&p.herd, sp.GOAT, cx, cz);` (`src/game/wildlife/stock_birth.zig:30`,
  `sp.PIG` for a pig). Needs a cell with `region >= 0`. An adult; validated in an exhibit.
- Reserve command: `.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x, .z } } }` (wildlife.zig:400/406).
- Naturally: a switched-on `carnivore_feeder` releases them.

### Fish
Fish are not entities. Pools and their replenishing stocks come from connected water on the map (`src/game/wildlife/fishery.zig`);
fished patches are recorded in `p.herd.ecology.fish` and `fish_caught` events. To stage fishing, dig water (section 2) and add a
piscivore (spinosaurus, deinosuchus).

### Guests (`src/game/visitors/`)
Needs an entrance (`map.gate[0] >= 0`), i.e. after the entrance completes:
```zig
const arrival = @import("src/game/visitors/visitor_arrivals.zig");
const people = @import("src/game/visitors/visitor_people.zig");
const seq = s.visits.stats.sequence + 1;
var group = arrival.rollSelected(data, &s.economy.?.prices, seq, 1, .{});   // :239, index into arrival.kinds
group.members[0].hunger = 0.9;            // Member (:21): age, taste, wealthy, cash, male, hunger, thirst, bladder, energy
group.purse = 500;                        // pooled spending money; tourist, duration also settable
try people.admit(&s, &group, seq);        // visitor_people.zig:50
s.visits.stats.sequence = seq;
try s.population.?.sync(&s.visitors);
```
`arrival.kinds` (:67): 0 couple, 1 family 2+2, 2 family 2+1, 3 alone adult, 4–5 single parent, 6 seniors,
7 family 2+3, 8 grandparents, 9–12 friends, 13 alone senior. `arrival.roll(data, prices, seq)` (:235) is the weighted draw.
Natural arrivals (`people.arrive`, :116) run inside `step()` once the park is open, paced by the accumulator
`s.visits.stats.credit` (guests owed; visitor_people.zig:129). `visitor_test` sets it to 100 for an immediate burst; zeroing
it after every step should hold natural arrivals for a hand-admitted crowd (untested). Validated: a family of 4 admitted at tick 260, the hungry
member queued and was served at the food stand by tick 804.

### Staff and vehicles
Built staffed buildings hire automatically (`hired` events): cleaning_hut → 2 cleaners (validated), landscaping_shed → gardeners,
guest_office → surveyors, security_post → guard on foot + security cart, park_hq → manager (Dave), ranger_station → ranger jeep,
maintenance → truck, tour_station → tour vehicle, bus_depot → bus, first_aid → medic buggy, helipad → helicopter
(`staff_posts.zig` `worker` ~:69). Head count: `s.submit(.{ .staff = .{ .role = .cleaning, .count = 3 } })`
(`Staffing{ role: payroll.Role, count }`, staff_roster.zig:18; roles `ranger, maintenance, tour, bus_depot, cleaning,
landscaping, guest_services, security, hq, lab`). Staff commute and hand over shifts (`commute`, `handover` events).
Jobs: `s.submit(.{ .dispatch = .{ .task = .rescue, .lot = ..., .subject = h } })` or `operations.request(&s, .{...}) !u32`
(operations.zig:78); a guest emergency: `operations.emergency(&s, guest_handle, .heart) !bool`
(dispatch_medical.zig:190; causes `faint, fall, allergy, asthma, heart, panic, fright_fall, mauled`).
Litter pile for cleaners: `try s.visits.litter.append(s.allocator, .{ .cell = m.index(cx, cz), .tick = s.time.tick, .amount = 300 });`
(`tools/comparison/litter.zig`).

### The owner (`src/game/player/owner.zig`)
`try owner.place(&s, x_m, z_m, yaw);` (:318) puts the owner on foot; set `s.owner.first = false`.
Move: `try owner.steer(&s, .{ .forward = 1, .yaw = yaw, .running = true, .stance = .prone, .ticks = 75 });` (:497,
`Input` :22), or schedule `.owner = .{ .move = Input }` commands with
`try s.commands.schedule(a, s.time.tick, &.{ .{ .tick = t, .action = ... } })` (core/simulation/command_queue.zig:109).
Swimming happens by itself in deep water (`s.owner.swimming`); `tools/comparison/field.zig` `bank()` (:101) walks the owner across a lake.

### Weather
Weather is a pure function of `(s.input.seed, tick)` (weather.zig:86 `at`, :93 `reserveAt`) with no saved state;
`weather.advance` (:209) rewrites `s.forecast` at the top of every tick, so it cannot be set from a probe. Options:
1. Find a storm tick and start there (validated: first storm for seed 12345, 128 cells, at tick 30450, day 5):
```zig
const day = economy.dayTicks(data);
var t: u64 = 0;
while (t < 24 * day) : (t += clock.HZ) if (weather.at(s.input.seed, t, 0, day).kind == .storm) break;
```
   `kind` is `clear, cloudy, shower, storm, severe`; `State{ wet, day, rate, dryness, kind, rain, severe }` (:29).
2. Use a mission scenario with authored storms (`scenario.zig` `forecast` :288 feeds parks).
3. Try other `input.seed` values (also changes terrain if you change the island seed).

---------------------------------------------------------------------------------------------------
## 4. Reading state each tick

### Dinosaurs (kernel rows)
```zig
const ai = @import("src/game/dinosaurs/behavior.zig");
const k = p.herd.kernel;
for (k.d_live, 0..) |live, i| {
    if (live == 0) continue;
    const d = k.dinoRow(i);                 // *park.animals.Dino (animals.zig:152)
    const plan = &p.herd.plans[i];          // dinos.Plan (dinos.zig:76)
    const dead = d.has(sp.DEAD);
    const state = if (dead) "dead" else @tagName(ai.state(d));      // behavior.zig:176
    // d.number, d.x/y/z, d.heading, d.speed, d.turn, d.hunger, d.thirst, d.health, d.age, d.life,
    // d.growth, d.target (stock row), d.skip (dino row target), d.flags (sp.*), d.dflags (DF_SICK/CONTROLLED)
    // plan.wild: species, band, leader, group_size, food, kills, pursuit, killed_tick, kill_x/z, loose, name
    // plan.routine (errand: none, mud, dust, bask, crowd, ranger), plan.goal, plan.timer, plan.fatigue, plan.food_kg
}
```
`ai.State` (behavior.zig:25): `idle, wander, to_food, eat, to_water, drink, hunt, flee, rampage, sleep, to_rest, doze,
watch, follow, greet, patrol, investigate, to_swim, swim, fish, return_bank, wade, fight, ambush, defend, yield, spar,
play, wallow, bask` (value 10 is the dead sentinel: test `sp.DEAD` first).
Spatial flags (`park.spatial`, spatial.zig:65–80): `DEAD 1, CARRIED 2, CARNIVORE 4, IN_WATER 8, ASLEEP 16`
(tranquilized), `DOZING 32, HUNTING 64, STALKING 128, GUARD 256, FLEEING 512, GONE 1024, MALE 2048, GROWN 4096,
AFTER_STOCK 8192, BASKING 16384, MOVING 32768`.
Velocity: `d.x - d.px` per tick (the row keeps last tick's `px/py/pz`, `pheading`), or the registry entity's `vx/vz`.

### Goats and pigs
`for (k.s_live, 0..) |live, i| { if (live == 0) continue; const st = k.stockRow(i); ... }` (`Stock` row, animals.zig:82):
`number, kind (sp.GOAT=1 / sp.PIG=2), x/y/z, heading, speed, state, age, life, growth, health, hunger, thirst, mud,
region, band, mother, herd, goal, threat, flags` (`SF`: DEAD, HEAD_DOWN, GOAL, TROT, PLANNED, RUSHING, THREAT, CENTER,
ANCHOR, BOLTER, GONE, MALE, CONTROLLED; `st.has(bit)`). `st.state` is an `ST` code (`ST`, animals.zig:349):
`0 GRAZE, 1 MOVE, 2 FOLLOW, 3 REJOIN, 4 FLEE, 5 REST, 6 WATER, 7 DRINK, 8 FORAGE, 9 SCAVENGE, 10 WATCH, 11 WALLOW,
12 BUTT, 13 DEFEND, 14 WARY, 15 ASIDE, 16 SHELTER, 17 SHADE, 18 SHY, 19 CURIOUS, 20 TRAFFIC`.

### Guests
```zig
const g = park.guests;                         // kernels/guests.zig
for (s.visits.parties.items) |*party| {        // visitor_records.zig:55
    // party.id, kind, tourist, purse, budget, size, phase, goal.service, goal.lot, due, queued, served
    for (party.people()) |member| {             // Person (:22): handle, age, taste, ticket, spent, rating, mood
        const row = member.row(&s.visitors);
        // row[g.SX], row[g.SY], row[g.SZ], row[g.SYAW], row[g.STATE], row[g.SPEED],
        // row[g.HUNGER], row[g.THIRST], row[g.BLADDER], row[g.ENERGY], row[g.FLAGS]
    }
}
```
Row states (guests.zig:177): `S_WALK 0, S_PAUSE 1, S_USE 2, S_LEAVE 3, S_FLEE 4, S_QUEUE 5, S_RIDE 6, S_WAIT_BUS 7, S_DOWN 8`.
Party `Phase` (:37): `choosing, walking, queuing, serving, riding, leaving, stranded, transit, assisted`.
Goal services (data/building.zig:42): `hunger, thirst, meal, bladder, souvenir, rest, first_aid, play, museum, room, view, tour, shelter`.
Flags (:150): `IN_PARK 16, DEAD 32, DOWN 64` (patient), `HURRY 128` (storm), `GROUP 4096, STAYING 32768`.
Counts: `s.visits.count()` (:299), `s.visitors.kernel.table.used`; rating: `s.visits.rating()` (:307) is `?f64`, **null until
someone has left** (last 50 leavers). Litter: `s.visits.litter.items` (`cell, tick, amount`). Totals: `s.visits.stats` (`Summary` :156).

### Staff and vehicles
```zig
for (s.ops.actors.items) |*actor| {            // operation_records.zig:113
    const e = p.registry.get(actor.duty.person) orelse continue;   // a vehicle handle for crews
    // actor.duty.post.role (entities.Role), actor.duty.phase, actor.duty.job.task, e.x, e.z, e.vx, e.vz, e.visible, e.target
}
```
`Phase` (:39): `idle, outbound, working, returning, boarding, touring, calling, driving, delivering`.
`Task` (:20): `patrol, sweep, tend, survey, assist, inspect, repair, care, medical, security, mend, mow, spay, rescue,
collect, shield, settle`. Office totals: `s.ops.stats` (`Totals` :160: swept, care, treated, incidents, ...).
Any entity: `const r = &p.registry; for (0..r.slots(.vehicle)) |i| if (r.handle(.vehicle, i)) |h| { const e = r.read(h).?; }`
(`Kind {guest, dinosaur, staff, vehicle}` entities.zig:9, `Role` :29, `Entity{number, role, visible, x,y,z, vx,vz,
half_width, leader, standby, vehicle, target}` :73). `Population.sync` (population.zig:142) refreshes positions every tick.

### Deaths and their cause
A death flips `sp.DEAD` and state 10 on the row (dino_damage.zig:40 `injure` for kills; `needsOne` animals.zig:2250 for the rest).
Classify the tick it flips exactly as the reserve records do (reserve_records.zig:154):
`killed` if `plan.wild.killed_tick == s.time.tick` of some predator (it also gets `kills`, `kill_x/z`), else
`old_age` if `d.age > d.life`, `thirst` if `d.thirst >= 1`, `starved` if `d.hunger >= 1`, else `other`.
In a reserve the day's `Flow` (`p.herd.ecology.records.today`: born, causes[killed, starved, thirst, old_age, other],
kills[hunter], lost[victim]) does it for you; records are kept only in reserves. Carcasses are removed when eaten (`sync`).

### Events (`src/game/simulation/events.zig`)
`s.events` is a ring of **256** (`capacity`, :146): when full the oldest is dropped and `s.events.dropped` counts it.
Drain after every step:
```zig
while (s.events.pop()) |e| switch (e.kind) {       // Event{ tick, kind, id, subject: ?Handle, value, detail, history_only }
    .transaction => {},                            // detail = finance category, value = signed delta
    else => std.debug.print("EVENT {d} {s} {d} {s}\n", .{ e.tick, @tagName(e.kind), e.value, e.detail }),
};
```
Useful kinds: `kill, hunt, meal, meat_meal, drink, rest, blocked, death, release` (per-tick counts from
`command.activity`, command.zig:326), `day` (park day number, emitted on the 7200-tick boundary even in a reserve),
`season, storm_warning, storm_started, storm_passed, rain_shower, lightning, fence_damaged, fence_broken`,
`animal_fled` (escape; `wildlife.escaped(&s, h)` :101), `animal_sick, animal_call, fish_caught, challenge, nest_laid,
nest_hatched, stock_born, stock_died, hatched`, `admitted` (detail = party kind), `departed` (detail = main mood),
`escorted, litter, queue_entered, queue_left, service` (detail = service), `declined, sighting` (detail = species),
`emergency, urgent, rescued, theft, hired, handover, commute, requested, dispatched, work_done, completed,
park_opened, rejected` (detail = error name). `s.events.write(w)` emits JSONL (as `park events` does).

### Money, guests, rating
`s.economy.?`: `cash, debt, day, peak, today, lifetime, history` (economy.zig:21). By category:
`s.economy.?.today.get(.tickets)` (finance.zig:63); categories (:12) `tickets, food, souvenirs, tours, museum, resort,
staff_rent, upkeep, salaries, staff_work, staff_transport, compensation, marketing, construction, incubation, refunds,
sales, interest, borrowed, repaid, grants, research, fossil_sales, rewards, theft`. Closed days: `history` (60 days,
`Day.inspect` prints `DAY day= cash= debt= fee= peak= stars= ...`, finance.zig:200).
Census in any mode: `reserve.census(&s)` (reserve.zig:99): `herbivores, carnivores, livestock, eggs`,
`animals[i]{males, females, eggs, herds}` with species indexes then `reserve.goat`, `reserve.pig`.
Hash for equality: `try s.digest(a)` (`[32]u8`, simulation.zig:441).

---------------------------------------------------------------------------------------------------
## 5. Probes, tests and build times

### Probes (recommended for traces)
`tools/comparison/probe.py SOURCE BINARY [-O Debug|ReleaseSafe|ReleaseFast|ReleaseSmall]` symlinks `src/` next to your
source in a temp dir and runs `zig build-exe -j3 -O ... --dep park --dep content -Mroot=<probe> -Mpark=src/kernels/standalone.zig
-Mcontent=data/root.zig` with cwd = repo. So a probe can live anywhere and imports `@import("src/...")`, `@import("park")`,
`@import("content")`. No repo file changes; keep the compiler cache out of the repo:
```sh
cd /home/user/dinosaur-park
export ZIG_LOCAL_CACHE_DIR=/tmp/simdiff-zcache
python3 tools/comparison/probe.py /home/user/simdiff-work/probes/stage.zig /tmp/stage -O Debug && /tmp/stage
```
Measured (4 cores): ReleaseSafe build of `herd.zig` **2 min 19 s** with a cold cache; a Debug probe about **4 s**
once the cache is warm. Run time: one reserve day (192 cells, normal stock) **0.64 s ReleaseSafe, 4.0 s Debug**;
900 ticks of the showcase 0.25 s; showcase creation 0.65 s. Debug is fine for short scenarios and catches safety bugs.

Templates (`tools/comparison/`):
- **`herd.zig` (best general template)**: `herd {save|empty|normal|full} TICKS WORKERS [SEED] [DIR] [NUMBER]`, or
  `herd showcase OUT.save`. Builds a 192-cell reserve with `island.start` (seed default 987) or loads a save, runs
  `wildlife.validate`, prints `START`, a `CENSUS` (+`HUNTS`, `NEEDS`, `BREED`, `DIET` in reserves) at every day boundary,
  a `TRACE` line per second for one animal number, and `RESULT ticks= hash= ...` with stuck/penetration totals. Note it does
  not drain `s.events`.
- `herd_life.zig` (injured, dozing, sedated, dead staged), `herd_motion.zig` (gait per foot), `herd_traffic.zig` (stock lanes).
- `staff.zig` (illness → ranger visit phases), `staff_emergency.zig` (rescue + medical on the operations island),
  `litter.zig` (pile + cleaner), `patrons.zig` (admit a family, follow to a door), `open_operate_crowd.zig` (admission
  burst + litter), `open_operate_upkeep.zig`, `field.zig` (owner swimming, reserve island), `drive.zig`.
- The 0.3.1 side: `tools/comparison/reference.py REFERENCE --probe X.gd --marker 'PASS' -- <godot flags>` runs a GDScript
  probe in an imported 0.3.1 tree; `docs/handoffs/comparison/herd.md` (:113–148) has paired commands.

### Unit tests
- `zig build test` (build.zig:43) runs the core, `park`, `content` and `unit` (src/unit.zig) test modules. Not timed here.
- `zig build test-inputdiff` (build.zig:68) = the unit module filtered to "input diff" (key mapping vs 0.3.1), about 2 min per its doc.
- build.zig declares no test-filter option. Filter with a direct `zig test` (validated, 65/65 in 12.9 s incl. compile; the command in
  herd.md is outdated: it needs the three inputdiff modules and no `-lSDL3`):
```sh
zig test -j3 -lc src/ui/clay/layout.c --dep content --dep park --dep sdl --dep inputdiff_godot --dep inputdiff_accepted \
  --dep inputdiff_known -Mroot=src/unit.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -Msdl=src/web/sdl.zig \
  -Minputdiff_godot=tests/fixtures/inputdiff/godot-0.3.1.tsv -Minputdiff_accepted=tests/fixtures/inputdiff/accepted.tsv \
  -Minputdiff_known=tests/fixtures/inputdiff/known.tsv --test-filter 'herd life'
```
- Test-style staging helpers: `src/game/dinosaurs/behavior_test.zig` (`exhibit`, `habitat(width)`, `at(x,z)`, `run(batch, ticks)`
  :23–55, kernel-only pens), `life_test.zig` `Scene` (:24; `island.create(128, 987)` + flat habitat + reserve + `founder` +
  `fence(lo, hi)`), `hatch.zig` `pen()`, `hunting_test` (`paddock`, `hunter`, `goat`), `stock_day_test` (`animal`, `time`, `step`, `pond`),
  `visitor_test` `Fixture` (island + `open.json`, stepped to 959).
- To turn a comparison into a regression test against 0.3.1 numbers, copy the `input_diff_test.zig` pattern: a fixture
  `.tsv` under `tests/fixtures/`, `unit.addAnonymousImport(name, ...)` in build.zig, `_ = @import(...)` in src/unit.zig,
  `@embedFile(name)` in the test, and a step with `.filters` (build.zig:57–68).

---------------------------------------------------------------------------------------------------
## 6. Determinism

- All simulation randomness is counter-based: `rng.at(seed, id, tick, salt)` (splitmix, kernels/rng.zig) through
  `World.random(id, salt)` (kernels/world.zig:32). There are no shared streams; only research uses its own Pcg.
  `Simulation.init` sets `world.seed = input.seed` (kernels/world.zig:50).
- **Reproducible across runs, thread counts and optimize modes**: `herd normal 10800 1 987` and `... 4 987` and the
  Debug build all gave hash `712b57a2...`; the staging probe gave `6651ff90...` twice. `tests/year.sh` relies on the same
  (it `cmp`s event streams from runs with `--threads 1/2/4` and a save/resume).
- Variation across seeds without changing the island: after `Simulation.init`, `park.world.get().seed = N;` (validated:
  seeds 7 and 8 gave different hashes and trajectories). Weather still follows `s.input.seed` (weather.zig:211); setting
  `s.input.seed` too should move the weather, untested.
- Incubator sexes ignore the seed (species + hatch number). Founders use the RNG unless `male` is given.
- Wall-clock (`frame(ns)`) is never needed headlessly; use `step()`.

---------------------------------------------------------------------------------------------------
## 7. Multi-day runs from the CLI

`tools/run.sh ARGS` builds `src/main.zig` ReleaseSafe into `~/.cache/dinopark/engine` and runs it (not built during this
survey; expect a build of a few minutes the first time, like the probe). Usage (main.zig:19):
```sh
R=tools/run.sh
$R new 987 192 --mode reserve --stock normal --save /tmp/r0.save      # island.start at tick 0
$R run /tmp/r0.save 259200 --threads 4 --stats --save /tmp/r24.save   # 24 reserve days (10800 ticks each)
$R reserve /tmp/r24.save      # census + "history day N ..." rows (120 days kept): births, causes, kills
$R wildlife /tmp/r24.save     # nests, fish, records
$R new 12345 128 --save /tmp/p0.save                                  # park mode
$R commands /tmp/p0.save data/examples/park.json 41200 --threads 1 --save /tmp/open.save
$R run /tmp/open.save 72000 --save /tmp/p10.save                      # 10 park days (7200 ticks each)
$R finance /tmp/p10.save      # one "DAY day= cash= debt= fee= peak= stars= <category totals>" line per day (60 kept)
$R visitors /tmp/p10.save; $R operations /tmp/p10.save; $R inspect /tmp/p10.save dinosaur 0
$R events /tmp/open.save 7200 > day.jsonl                              # every event as JSONL
```
`run` prints one `RUN tick= steps= guests= dinosaurs= staff= vehicles= livestock= sha256=` line, plus with `--stats`
`ACTIVITY guest_routes= decisions= dinosaur_routes= meals= meat_meals= hunts= kills= releases= drinks= rests= blocked= deaths=`.
There is **no per-day DAY line during `run`**: read days from the save afterwards (`finance`, `reserve`), or run in
one-day chunks, or use `herd` (a CENSUS per day). Seeded population batches: loop `herd normal 259200 4 SEED` over seeds
(about 15 s per 24-day, 192-cell reserve run in ReleaseSafe, from the 0.64 s/day measured). Shell examples of chained runs: `tests/year.sh`, `tests/economy.sh`,
`tests/park.sh`.

---------------------------------------------------------------------------------------------------
## 8. Complete validated staging probe (park: exhibit, pond, 2 triceratops + 1 deinonychus, a goat, a family)

Imports as in section 1 plus `edit`, `hatch`, `ai`, `stock_birth` (as `stock`), `visitor_arrivals` (as `arrival`),
`visitor_people` (as `people`), `weather`, `economy`, `clock`, `entities`, `const g = park.guests; const sp = park.spatial;`.
```zig
    if (argv.len > 1) park.world.get().seed = try std.fmt.parseInt(u64, argv[1], 10);
    try s.submit(.{ .grant = 1_000_000 });
    try edit.apply(&s, &.{ ... the exhibit from section 2 ... });
    try s.submit(.{ .build = .{ .type = "park_hq", .x = 54, .z = 9 } });
    try s.submit(.{ .build = .{ .type = "food_stand", .x = 58, .z = 30 } });
    try s.submit(.{ .build = .{ .type = "cleaning_hut", .x = 70, .z = 30 } });
    const p = &s.population.?;
    for ([_][]const u8{ "triceratops", "triceratops", "deinonychus" }, 0..) |name, i| {
        const h = try hatch.spawn(p, data, .{ .species = name, .x = @intCast(50 + 6 * i), .z = 40 });
        const d = p.herd.kernel.dinoRow(h.index);
        d.growth = 1; d.shown = 1; d.age = d.grow;
        p.herd.plans[h.index].growth.resize(d);
    }
    _ = try stock.grown(&p.herd, sp.GOAT, 70, 60);
    for (0..60) |_| { try s.step(); drain(&s); }                       // HQ completes at tick 45
    try s.submit(.{ .build = .{ .type = "entrance", .x = 62, .z = 6 } }); // completes at 180, park opens
    for (0..200) |_| { try s.step(); drain(&s); }
    s.submit(.{ .open = true }) catch {};                              // NoChange: already open
    ... admit a family (section 3) ...
    for (0..900) |n| {
        try s.step(); drain(&s);
        if (n % clock.HZ != 0) continue;                               // one sample a second
        ... print D (dinos), S (stock), G (guests), W (staff) lines (section 4) ...
    }
    std.debug.print("END tick={d} guests={d} rating={?d} cash={d} hash={x}\n",
        .{ s.time.tick, s.visits.count(), s.visits.rating(), s.economy.?.cash, try s.digest(a) });
```
Observed: `completed` food_stand/cleaning_hut at 30, park_hq at 45 (manager hired), entrance at 180 + `park_opened`;
cleaners hired at 30, commute, hand over at 369; `meal` events from the herbivores; `sighting` of both species at 599;
the hungry guest `queue_entered` 803, `service hunger` 804; END tick 1160, guests 4, rating null.
At t = 261 one triceratops was in `to_swim` (toward the 4x4 pond), the other in `patrol`, the deinonychus in `watch`,
and the goat in ST 5 (REST).

Reserve variant (validated): `island.start(a, &catalog, 987, 128, .reserve, .empty)`, find a cell with
`m.isWalkable`, `!m.isWater`, `m.treeAt == 0`, `m.regionOf == m.regionLargest()`, then
`s.submit(.{ .wildlife = .{ .release = .{ .species = "edmontosaurus", .x, .z } } })` twice and a goat; after 900 ticks
both founders were adults and `reserve.clockMinutes` read 480 (08:00).

---------------------------------------------------------------------------------------------------
## 9. Gotchas checklist

1. Free the World: `defer park.world.shutdown()`; only one Simulation a process at a time (`island.create` needs a free world).
2. `island.*` bytes must outlive `s`; do not `loadMap` after `island.*`; do `loadMap` for saves from disk.
3. Drain `s.events` every tick or lose events past 256 (`s.events.dropped`).
4. `s.submit` errors are refusals: print `@errorName(err)`. Common: `BuildingNeedsPath`, `HeadquartersRequired`,
   `ExhibitRequired`, `ReserveRequired`, `ParkRequired`, `NoChange`, `InsufficientFunds`.
5. Never edit the map with kernel setters in a full sim. Edit before spawning.
6. Parks have no night; dark, sleep at night and the 10800-tick day exist only in reserves.
7. `hatch.spawn` gives hatchlings; grow them by hand. `founder` is reserve-only.
8. Rating is null until departures; guest needs live in the row, not in `Person`.
9. In a reserve the `day` event still counts 7200-tick park days; use `reserve.day(&s)` (:23) for reserve days.
10. Weather cannot be forced; choose the tick or the seed.
