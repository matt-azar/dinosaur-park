# Dinosaurs and livestock: engine/ against the shipped game

Read-only comparison on `dev` (2026-12-16). Every claim was checked in code. "Game" means what ships: GDScript plus `native/src`.

## What is already one copy

`engine/build.zig` imports `native/src/standalone.zig`, so these run the same Zig in both hosts. There is nothing to choose for them:

| Mechanic | One copy |
|---|---|
| Hunger, thirst, aging, growth, starving and healing, `hunt_rest` decay, death trigger | `native/src/animals.zig:2129` `dinoNeeds` / `:2150` `needsOne` (engine calls it from `dinos.zig:562`) |
| Who decides on which tick (reserve every third tick) | `animals.zig:2245` `dinoDue` |
| Walking, steering, body turns | `animals.zig:2297` `dinoMove`, `body_route.zig` |
| "Who is near" | `spatial.zig` (`Animals.index`) |
| Choosing a bank to drink at | `animals.zig:1871` `bank` (the game reaches it through `animal_kernel.zig:818` `dinoFindWater`) |
| Livestock needs, alarms, stride, grazing bites, keeping clear, making room | `stockSense`, `stockMove`, `keepClear`, `makeRoom`, `eat`, `Pasture` |

The overlaps below are in the decision layer on top of these: `engine/behavior.zig`, `hunting.zig`, `hatch.zig` and `building_feed.zig` against `Dinosaur`, `DinoRoutine`, `Predation`, `Carcass`, `Stock`, `Livestock` and `Research`.

## Overlaps

### 1. The dinosaur's decision loop (think, drink or eat, idle routine, rest)

- **Engine:** `behavior.zig:64` `step`, `:160` `live`, `:198` `decide`, `:433` `act`
- **Game:** `dinosaur.gd:1069` `Herd.sim_tick`, `:1244` `_live`, `:1860` `_decide`, `:3762` `_act`; `dino_routine.gd:81` (fatigue), `:96` `choose`, `:492` `_seek_bed`, `:671` `_roam`, `:718` `act`

**Port of a small subset.** These numbers match step for step:
- a think every 0.5 to 0.9 s
- thirsty from 0.55, and drinks first past 0.8 (THIRST_FIRST)
- appetite 0.5
- fatigue rises with effort over a day and recovers over 85 s, with a rest threshold of 0.84
- watch with chance 0.2, for 4 to 9 s
- roam 12 or 7 cells in 10 tries, else watch 4 s
- after a walk, investigate 3 to 7 s or watch 2 to 5 s
- `STILL_GIVE_UP` 8 s
- drink: 6 s at thirst minus dt/4
- feeder: 8 s at hunger minus dt/6 × 1.5

**What the engine lacks:**
- The time of day: the 0.32 foraging appetite, the 0.24 rest threshold at midday, dusk and in storms, and nights.
- Beds. It dozes where it stands for 14 to 24 s.
- The whole social routine: companions, sparring, greeting, play, sentinels, wallowing, basking, crowding the fence, temperament.
- Herbivore fear, fleeing, defense and `_keep_clear`.
- Rampages, reactions to the owner and vehicles, and starting a swim or wade.

The engine merges the game's two memories of failed goals into one list (`behavior.zig:134`):
- It keeps the PASS rule: 60 s, 10 m from where it gave up, 8 slots.
- It drops MISS: 120 s from anywhere, 4 slots, added by Matt on 2026-12-15 for the Brachiosaurus starving by a fence.

**Engine-only:**
- At most 16 path searches a tick (`Turn.searches`). The game runs A* on every `_route_to`.
- Decisions draw from `rng.at(seed, number, tick, "dino")` (`behavior.zig:97`). The game draws them all from one sequential `Animals.rng` (`animals.gd:315`), and livestock from `Livestock.rng`. Only the native kernels use the counter-based `rng.at`.

**Tests:**
- Engine: `behavior_test.zig` (8 tests), but `run_all.sh` and CI never run `engine/` tests (`engine/run.sh test` only).
- Game: `--behaviortest`, `--dinostucktest`, `--containtest`, the `tickrates` and `tickreserve` checksums.

**Recommendation:** keep the game's. When the loop moves to Zig, build on the engine's `Plan` rows and routine shape, but with the game's rules. Two engine design pieces are worth keeping:
- The per-tick search budget. `docs/principles.md` §2 says to put a limit on path searches.
- Counter-based random numbers, which give the same result at any thread count.

Both change every run's checksums, so new baselines are needed. **Matt's pick**, because the budget delays some decisions.

### 2. Herbivores eating

- **Engine:** `behavior.zig:310` `open`, `:320` `goFeeder`, `:454-470`; `building_feed.zig:20` `Sides` (a port of `ParkMap.access_cells` order) and `:190`
- **Game:** `dinosaur.gd:2213` `_go_feeder`, `:2248` `_feeder_coverage`, `:2280` `_land_eat`, `:2337` `_go_browse`, `:3993` `_crop`, `:3727` `_cell_fits`

**Engine:** feeders only. It takes the nearest feeder side by 3D distance where the straight body fits at one of 8 headings. That is a faithful port of `_go_feeder` plus `_cell_fits`.

**Game:** herbivores eat the land in every mode:
- Feeder coverage roll: `FEEDER_KG` 400, `LAND_SHARE` 0.15 (Matt, 2026-12-15).
- Browse share from `Wildlife.ECO`; giant trees.
- Graze if the pasture under it is at least 0.25.
- Fresh ground within 9, 28 or 60 cells.
- The MISS memory.

**Consequence:** in the engine, a herbivore exhibit without a feeder starves, and nothing overgrazes or browses trees to death.

**Recommendation:** keep the game's.

### 3. Carnivores feeding, hunting, killing and eating

- **Engine:** `hunting.zig:151` `nearest`, `:42-117` `Target` (`canTouch`, `choose`, `rush`, `bite`, `eat`); `behavior.zig:366` `goHunt`, `:374` `hunt`
- **Game:** `dinosaur.gd:1994` `_hunter_eat`, `:2825` `_start_hunt`, `:2840` `_stalk`, `:3899-3932` (HUNT in `_act`), `:3963` `can_bite`, `:3971` `bite`, `:939` `_eat_meat`, `:2499` `chase_spent`; `predation.gd` `pick` / `_park_stock` / `_park_dino`; `carcass.gd:74` `nearest`

**Ported exactly:**
- Bite reach 3.4 × size + 1.2.
- Stand-off at a carcass 6 m, at a goat 2 + 3.4 × size.
- The rush starts within 10 m plus its reach.
- `MEAL_TIME` 50 s at a park kill (5/8 of that at a dinosaur carcass). Reserve 5 or 10 s.
- Damage attack × lerp(0.4, 1, growth) × dt / (hp × lerp(0.4, 1, prey growth)).
- Kilograms come off the carcass, never off its health.
- Ladder order: a dinosaur carcass, then a goat or pig carcass, then live livestock.

**Differences that matter:**

| | Game, park | Game, reserve or mission | Engine (every park) |
|---|---|---|---|
| Chase time limit | none: `hunts_give_up` is `RESERVE \| MISSION` (`game.gd:1116`) | `Wildlife.CHASE` 32 s for the rush only (the stalk has its own 45 s `STALK_MOST`); each bite resets it (`dinosaur.gd:3975`) | 32 s for stalk and rush together; a bite does not reset it (`behavior.zig:388-404`, literals 32 and 45) |
| Rest after a failed chase | none before the next goat | `HUNT_REST` 45 s, gates the hunt steps | 45 s, blocks all live prey; it can still drink and scavenge |
| Thirst stops a hunt | `thirst > 0.85 and thirst > hunger` (`dinosaur.gd:1904`), which can never fire at hunger 1.0 | same | `thirst > 0.85` (`behavior.zig:206`) |
| Search reach | whole region (`stockNearest`, every carcass) | `SENSE` 70 m, ×2 when desperate | 240 m through the index, same region |
| Prey | the kinds above, plus a Quetzalcoatlus foray, fish, and herbivores it lives with (once hunger is past 0.85 if there is a Livestock Feeder) | scored prey, nests, eggs, prowling | carcasses and livestock only |
| Pack | joins a packmate's target and partner limit | band mates | none |

**Verified:** `docs/zig-engine.md` is right that the engine applies CHASE and HUNT_REST in parks while the game keeps its own rule for each mode.

The 232-second chase was measured in the engine's simplified loop. But the game in parks has the same two holes:
- no time limit, by design;
- a drink gate that is dead at saturated hunger.

Whether the game actually loses animals to this was not measured.

**Tests:**
- Engine: `hunting_test.zig` (10, including the thirst and spent-chase cases that failed before the fix).
- Game: `--preytest`, `--swimpreytest`, `--reservetest`, `--wildtest`, `--foraytest`.

**Recommendation:** keep the game's ladder (`Predation`, `Carcass`). Two **Matt's picks**:
- (a) add `PARK` (and `EXERCISE`) to `hunts_give_up`, one line in `Game.RULES`;
- (b) drop `and thirst > hunger` at `dinosaur.gd:1904`.

Do not carry over the engine's drift (the stalk counting toward CHASE, bites not resetting it). It is a reading of the rule, not a choice anyone made.

### 4. Carcasses and death

- **Engine:** `hunting.zig:27` `fallen`, `:34` `spoil`, `:172` `perish`, `:204-207` (livestock carcasses removed); `behavior.zig:71-86`; `population.zig:157` (row released after the last bite)
- **Game:** `dinosaur.gd:4320` `die`, `:1266` `Carcass.rot`, `:200` `spoil_days`; `carcass.gd:58` `rot`; `stock.gd:489` `_perish`, `:528` `rot`

**Port:**
- Meat on a dinosaur: 0.5 × mass × build³ × lerp(0.4, 1, growth)³.
- Livestock meat ×0.6 when starved (not for thirst or old age).
- Spoils after 0.75 day for a dinosaur, 0.5 day for livestock.
- `GONE` 0.05 kg.

**Engine lacks:**
- Vultures: on wild livestock carcasses in parks, on dinosaur carcasses in reserves (`livestock.gd:788`).
- The reserve's slower spoiling by weight and with company.
- The cause of death and its message.

**Recommendation:** one rule, `Carcass.rot` (the game's). The engine's numbers already agree.

### 5. Livestock decisions (goats and pigs)

- **Engine:** `hunting.zig:260-387` (`Herd.choose`, `plan`, `move`)
- **Game:** `stock.gd:570` `_choose`, `:1011` `_stand_up`, `:1064` `_contact`, `:1263` `_lead`; `livestock.gd:438` `_step`

**An independent stub.** It flees (pigs too), drinks by water past 0.55, makes for a bank with the herd spread, keeps clear, makes room, grazes, and wanders 16 or 4 m.

**Game has, engine lacks:**
- Breeding (`stock.gd:608` `Breeding.clock`).
- Herds, the leader and its ground, the young following mother.
- A pig standing up to a hunter of 250 kg or less, and goring it.
- Males butting.
- Pigs scavenging.
- Night rest, storm shelter, wallowing, watch, shade.
- Shyness of people, stepping off for traffic.
- Water patience of 90 s and remembering bad water.
- Dread of kill sites, thunder.
- Drinking from 0.3 thirst when already by water.

**Tests:**
- Engine: `stock_test.zig` (3).
- Game: `--herdtest`, `--dinotest`, `--animaltest`, `--breedtest`, `threadreserve`.

**Recommendation:** keep the game's. Retire the engine's.

### 6. Livestock Feeders (release clock and limits)

- **Engine:** `hunting.zig:188` `supply`; `building_feed.zig:57` `Demand`, `:108` `updateStock`, `:170` `prepare`
- **Game:** `livestock.gd:24-44`, `:171` `demand`, `:273` `limits_region`, `:510-557` (release loop), `:561` `_release_cell`

**A faithful port of the game's rules:**
- `FIRST` 8 s, `RELEASE_DAYS` 0.25.
- Limits: `STOCK_DAYS` 2, `STOCK_LEAST` 6, `STOCK_FLOOR` 3, `GRASS_SHARE` 0.75 per 4×4 patch, low limit = high/3. A paused feeder holds its clock at 8 s or less.
- Swimmers count for half the demand.
- `CEILING` 1000.

**Differences:**
- Goat or pig and its sex come from `rng.at(seed, feeder index, tick)`, not `Livestock.rng`.
- The engine releases before the dinosaurs decide, the game after.
- The engine's building path sets `on = cell >= 0`, so there is no player on/off switch.

**Recommendation:** game's rules. The engine's Zig is a good starting point when this moves into `native/`. Prove it against the `tickrates` and `tickreserve` checksums, after a re-baseline for the new random numbers.

### 7. Hatching and release

- **Engine:** `hatch.zig:75` `prepare`, `:24-38` `profiles`; `construction.zig:155` `incubate`
- **Game:** `research.gd:491` `hatch`, `:117-133` (egg timers); `build_tool.gd:1741` `_place_dino`, `:1770` `spawn_dino`; `dinosaur.gd:312` `setup`, `:351` `_fill_row`, `:868` `lifespan`; `wildlife.gd:168` `life_days`, `:179` `genome_life`

**Ported:**
- Traits by the same djb2 hash of "species/number/what": build 0.92 to 1.08, pace 0.94 to 1.06, sex.
- Hunger and thirst start at 0.1 to 0.3.
- Life drawn from the species range.
- Starve 720 s for a hunter of 1,000 kg or more, else 300.
- Armed when defense is at least 18.
- Girth clamp(hip × 0.55).
- Incubation 30 s (450 ticks).

**Duplicated tables:** life days, `DinoModel.BODY` and hip heights are hand-copied as literals in `hatch.zig:25-37`. They match today.

**Engine lacks:**
- Genome shortening life (`genome_life` 0.4 to 1.0).
- Cost, embryology, and 2 eggs per Hatchery.
- Choosing the release spot after hatching. The engine fixes the spot when the egg is laid.

**Engine adds checks:** the release cell must be in an exhibit, not water, bridge, tree, path, road or track, nobody within 1.5 m, the body must fit a heading, and the 1,500-animal ceiling. The game allows any walkable cell, warns if it is loose, and has no ceiling in a park.

**Tests:**
- Engine: 4 tests in `hatch.zig`.
- Game: `--paleotest`, `--breedtest`.

**Recommendation:** keep the game's flow. Read the tables from one source (the catalog export). The stricter site checks are **Matt's pick**.

### 8. Drinking and leaving the water (callers of the shared code)

**Drinking:**
- Engine `behavior.zig:280`: busy drinkers within 30 m through the index, and no `_bad_water`.
- Game `dinosaur.gd:2423`: every dinosaur, and `_bad_water`.

Keep the game's meaning. The index query is fine if the reach is wide enough that no bank's penalty changes.

**Back to a bank:**
- Engine `behavior.zig:508`: straight steps toward the nearest bank.
- Game `water_habitat.gd:273` `step`, `:412` `_find_exit`: a search through the water.

Keep the game's.

## Only one side has it

**Game only:**
- Breeding and nests in parks and reserves (`Breeding`, `wildlife.gd:374`).
- Rivals and fights.
- Herd defense and alarms; herbivores fleeing.
- Fence rampages.
- Swimming, wading, the Deinosuchus ambush, and the swim survey (`water_habitat.gd`, `water_survey.zig`).
- Fishing (`Fishery`).
- Flight and the Quetzalcoatlus foray.
- Attacks on visitors and the owner.
- Giving way at a kill.
- Vultures.
- Dusk calls, play, sparring, wallowing.
- Reserve desperation, scored prey and prowling.
- Illness, darts and carrying.
- Animals that stray.
- Seasons (`Season.rate` drives pasture regrowth; the engine's pasture clock is plain time).
- Comfort.

**Engine only:**
- `Plan` rows saved with routes and active body turns in `DIN1`, with every row validated on load.
- The 16-search budget.
- Counter-based random numbers for decisions.
- Remapping feeder approaches by building ID after a move (`building_feed.zig:222` `install`).
- Releasing carcass rows after the last feeding job.
- A 30 m, 6 s scare at a kill (`hunting.zig:98`).
- The 60-tick reference replay (`dinos.zig:655` `verify`).

## Engine commits that touched the shared native animal files

Only three commits from items 56 to 73 touched these files, all by Codex@cloud-35d9.

| Commit | Files | Change | Changes the game? |
|---|---|---|---|
| `0bfb64dc` | `animals.zig`, `spatial.zig` (plus `jobs`, `rows`, `guests`) | Imports go through `storage.host`; `jobs.each` runs in order outside Godot | No. In the extension `storage.host` is `gdext` (`main.zig:7`, `storage.zig:4`), and the new branches are compiled out. |
| `c4636d6b` | `animals.zig` (plus `standalone.zig` exports) | `defaultDino()` taken out of `dinoAdd` | No. `rows.Table.add` already zeroes the row (`rows.zig:54`), and the same fields are set. |
| `ba1aa664` | `animals.zig` | `defaultStock()` taken out of `stockAdd` | No, for the same reason. |

`docs/handoffs/zig-dinos.md` records identical `TICKS` lines before and after:
- demo, 4,000 ticks at 30 and 144 FPS;
- showcase and reserve, 2,000 ticks with 1 and 8 threads;
- the game suite at 128 of 128.

No engine commit touched `animal_kernel.zig`, `body_route.zig` or `water_survey.zig`. The 2026-12-16 commits on those files (`40678a5e`, `28e7c3b2`) are Codex@cloud-a883's game work.

## Speed (from the structure only)

**Game:** each due dinosaur decides in GDScript, and several steps loop over everything:
- `_go_drink` over all dinosaurs;
- `_feeder_coverage` over all buildings and dinosaurs on each herbivore meal;
- `_go_feeder` over all buildings;
- `Carcass.nearest` over all carcasses;
- `_park_stock` over all dinosaurs.

**Engine:** compiled, with index queries and a budget on searches. It still scans every feeder side (up to 8 body checks each) on a herbivore decision, and `Stock.remove` is linear.

By `docs/principles.md` §4, the decision layer belongs in Zig eventually. The engine's row shape is the scaffold for it; the rules to put in it are the game's.
