# Animal behavior catalog: Dinosaur Park 0.3.1

Source: the code at `/home/user/g031` (commit 0ac406c5), read directly. The parity ledgers were not used. Every file:line below is in that checkout. Paths are relative to it (`dinosaur.gd` is `scripts/entities/dinosaur.gd`; `animals.zig` is `native/src/animals.zig`).

Purpose: each entry is one behavior that another agent can stage as a scripted scenario and measure with numbers in both 0.3.1 and the 0.4.0 Zig rewrite. The figures given are the code's constants, not measurements. Nothing here has been run.

## How to read this

- **Modes.** `park` = a park (`Game.reserve` false), `exercise` = a park exercise, `reserve` = the nature reserve, `mission` = a mission (missions run with `Game.reserve` true, so reserve code paths apply; `Game.mode_bit`, `game.gd:1124-1127`). Mode-gated rules are in `Game.RULES` (`game.gd:1098-1120`): `park_events` (illness) is park and exercise only; `giant` (Moby) is park only; `wary`, `stealth`, `nights`, `hunts_give_up` are reserve and mission.
- **Time.** One game day is `Game.DAY_LENGTH` = 480 game-seconds (`game.gd:27`). A cell is 2 m (`game.gd:16`). A reserve night lasts `NIGHT_LENGTH` 240 s (`game.gd:924`).
- **Randomness.** `Animals.seed_all(n)` reseeds the animals' generator (`animals.gd:325`). Livestock (`Livestock.rng`), wildlife (`Wildlife.rng`, `Sim.seed_of("wildlife")`), events (`Events.rng`) and Moby (`Titan._rng`, `Sim.seed_of("titan")`) draw from their own generators. Seed every generator a scenario touches. Report means over many seeds (at least 20) for anything chance-driven.
- **Stepping.** Real play steps dinosaurs on the `Sim` tick (`Dinosaur.Herd.sim_tick`, `dinosaur.gd:1070-1109`). Needs come first (kernel `dino_needs`). Then the due list (`dino_due`): in a park every animal is stepped every tick. In a reserve each is stepped every 3rd tick, staggered by number, unless busy (hunting, ambush, carnivore eating, fleeing, fighting, swimming, return to bank, or within 40 m of the owner: `animals.zig` `reserveBusy` ~2222-2235, `dinoDue` ~2245-2272). Then the kernel walker (`dino_move`). Decisions (`_decide`) come every 0.5-0.9 s (`dinosaur.gd:1342`). The existing behavior tests step animals by hand (`Dinosaur._process`, `dinosaur.gd:1164-1186`: needs, `_live`, then the walker). That skips the reserve stagger, and its dt is `Game.sim_dt(delta)` = delta x `Game.speed` (`game.gd:1400-1401`). For 0.3.1-vs-0.4.0 comparisons, prefer the live tick with `--ticks=N` so both builds go through the same scheduler. Use hand stepping only for unit-level checks.
- **Common staging helpers in 0.3.1.**
  - `BehaviorTest` (`scripts/behavior_test.gd`, `--demo --behaviortest`):
    - `_make_pen()` (`:68-101`) builds a 26 x 26 cell high-fence pen with no trees on open ground of the largest region.
    - `_spawn(sp, dx, dz, growth)` (`:104-112`) sets hunger and thirst to 0.1, fatigue 0.1, social cooldown 0 and temperament EASYGOING.
    - `_run(seconds, watch, dt=0.1)` (`:125-136`) hand-steps each animal's `_process`. `_clear()` is at `:115-122`. `_seeded(n, part)` reseeds with `Animals.seed_all(3000+n)` (`:47-49`).
  - `HerdTest` (`scripts/herd_test.gd`, `--demo --herdtest`):
    - `_open_ground()` (`:68-81`).
    - `_animal(kind, c, male)` (`:84-93`) calls `Livestock.release_grown`, sets hunger and thirst 0.1, and sets the butting, wallow and pool timers to 9999. `_dino(sp, c)` (`:96-104`) disables the dinosaur's process and leaves it IDLE.
    - `_run(seconds)` (`:127-132`) calls `Game.livestock._step(0.05)` by hand. Dinosaurs stay where the test puts them.
  - `DinoRoutineTest` (`scripts/dino_routine_test.gd`, `--demo --dinotest`) provides `_stand(d, c)`, `_run_stock`, and the STOCKRUN driver `wild_run`.
  - Generic tools:
    - `BuildTool.spawn_dino(sp, cell, 1.0, growth)` and `Game.livestock.release_grown(kind, cell)`.
    - `Game.day_time = t` (0..1), `Game.events.force_storm(duration, strength)` (`events.gd:96`) and `Game.events._lightning()` (`events.gd:200`).
    - `Animals.refresh()` rebuilds the spatial index after placing animals by hand (`animals.gd:484-488`).
- **Common gotchas.**
  - `--demo` has its own animals and feeders. Build the scenario in an isolated pen (`_make_pen`), or remove the demo's animals.
  - Dinosaurs read the shared index, so call `Animals.refresh()` after teleporting.
  - Many decisions run only every Nth think (`_think_n % 2`, `% 4`). Set `_think_n` or run long enough.
  - Comfort is recomputed only every 3 s (`dinosaur.gd:1557-1560`).

## Summary table

| # | id | area | what | modes |
|---|---|---|---|---|
| 1 | dino-hunger-clock | needs | hunger rises over `meal` days, slower asleep at reserve night | all |
| 2 | dino-thirst-clock | needs | thirst rises at `thirst_rate`, x0.4 in a reserve, x0.3 asleep | all |
| 3 | dino-starve-parch-damage | needs | health drains once hunger or thirst hits 1, by different clocks | all |
| 4 | dino-heal | needs | health regrows when fed and watered | all |
| 5 | dino-growth | needs | hatchling to adult in 1 day (park) or ECO grow days (reserve) | all |
| 6 | dino-old-age | needs | death at lifespan = ECO life x life_factor x genome_life | all |
| 7 | dino-vigor-slowdown | needs | speed falls with age, hurt, starving, lame, sick | all |
| 8 | dino-illness-onset | needs | random illness by genome, comfort, storm | park, exercise |
| 9 | dino-sick-effects-treatment | needs | sick lose health and speed, rangers cure | park, exercise |
| 10 | dino-comfort | needs | park comfort from space, company, cover, water, threats | park (reserve: wild comfort) |
| 11 | dino-dehydration-warning | needs | thirsty animal in a dry pen warns, then dies of thirst | park |
| 12 | dino-show-value | guests | state-dependent show factor and spectacle kinds | park |
| 13 | herb-appetite-feeding-times | eating | herbivores eat from hunger 0.32 at feeding times, else 0.5 | all |
| 14 | herb-graze | eating | graze pasture on the spot, else walk to fresh ground | all |
| 15 | herb-browse | eating | browse trees by score, crop and strip leaves | all |
| 16 | herb-giant-tree-browse | eating | grown Brachiosaurus feeds in giant trees | all |
| 17 | herb-feeder | eating | herbivore feeder covers what the land does not | park |
| 18 | herb-fresh-ground-range-far | eating | reach for grass grows with hunger, desperate range far | all / reserve |
| 19 | trees-browsed-to-death | vegetation | strained trees die, become snags, regrow | all |
| 20 | pasture-regrow-overgrazing | vegetation | pasture patches eaten down and regrow over 12 days | all |
| 21 | season-cycle | vegetation | 24-day wet and dry cycle scales growth and storms | all |
| 22 | dino-drink | water | walk to a drinking edge and drink | all |
| 23 | dino-thirst-overrides | water | thirst beats hunger and hunts past thresholds | all |
| 24 | dino-wade | water | waders stand and walk in shallow exhibit water | park |
| 25 | dino-swim | water | swimmers swim and float in their water | all |
| 26 | dino-return-to-bank | water | an animal in water out of a water state heads out | all |
| 27 | dino-bask | water | shore species bask on the bank in the morning | all |
| 28 | fish-diet-balance | fish | fishers take about half their food as fish | all |
| 29 | fish-swim-fishing | fish | swimmers fish from the water | all |
| 30 | fish-shore-fishing | fish | Quetzalcoatlus fishes standing on the bank | all |
| 31 | fish-stock | fish | logistic fish stock per 8x8 patch, catch odds by density | all |
| 32 | hunt-park-prey-choice | hunting | park hunter picks livestock first, then weaker dinos | park |
| 33 | hunt-reserve-prey-choice | hunting | reserve might/takes/pick scoring, respite for rare species | reserve, mission |
| 34 | hunt-stalk | hunting | walk-paced stalk, seen late, rush from close | all |
| 35 | hunt-chase-give-up | hunting | run down prey; reserve chase ends after 32 s, rests 45 s | all / reserve |
| 36 | hunt-bite-kill | hunting | bite reach and damage, kill | all |
| 37 | hunt-pack | hunting | packmates join and share a target | all |
| 38 | hunt-feeder-livestock | hunting | park feeder releases goats and pigs that hunters kill | park |
| 39 | hunt-feeder-restraint | hunting | with a feeder a hunter spares pen-mates until hunger 0.85 | park |
| 40 | hunt-reserve-scavenge-first | hunting | a reserve hunter takes a carcass in 70 m from hunger 0.15 | reserve, mission |
| 41 | hunt-reserve-opportune | hunting | easy prey within 30 m from hunger 0.25 | reserve, mission |
| 42 | hunt-reserve-prowl | hunting | hunter walks toward quarry or herds when nothing is near | reserve, mission |
| 43 | hunt-reserve-desperation | hunting | past hunger 0.8, double senses, quicker recovery, range far | reserve, mission |
| 44 | deinosuchus-ambush | hunting | lurk in water, lunge at prey on the bank | all |
| 45 | carcass-meal | hunting | eat kilograms off a carcass, full in 5 s of meal time | all |
| 46 | kill-rank | hunting | weaker hunters give way at a kill by clout | all |
| 47 | egg-raid | hunting | hungry hunter eats unguarded eggs | all (reserve wider) |
| 48 | loose-hunter-guests | hunting | a loose carnivore hunts guests within 40 m | park |
| 49 | herb-threat-detect | defense | radius at which herbivores notice hunters | all |
| 50 | herb-flee | defense | flee distance and route | all |
| 51 | herd-alarm | defense | a fleeing animal warns herd-mates in 12 or 28 m | all |
| 52 | herd-defense | defense | armed adults confront hunters, strike, drive off | all |
| 53 | young-run-to-guard | defense | young and unarmed run to an armed adult | all |
| 54 | hunter-driven-off | defense | struck hunter breaks off and rests 25 s | all |
| 55 | mother-guards-brood | defense | mother or sire defends young or nest within 16 or 24 m | all |
| 56 | young-hunter-hides | defense | a young carnivore goes to its mother when a hunter comes | all |
| 57 | keep-clear-of-hunters | defense | herbivores step away from idle carnivores nearby | all |
| 58 | thunder-fright | defense | lightning makes some bolt and big carnivores roar | all |
| 59 | gunfire-fright | defense | shots make herbivores bolt and warn | all (rifle reserve/mission) |
| 60 | hunter-comes-to-shot | defense | hungry carnivore within 70 m goes to the shot | reserve, mission |
| 61 | shot-reaction | defense | stagger, lameness, wounded charge, flyer falls | reserve, mission (+heli gun park) |
| 62 | temperament | routine | four temperaments from the hash of the number | all |
| 63 | fatigue-doze | routine | fatigue clock, midday or storm rest, doze 14-24 s | all |
| 64 | herd-beds-together | routine | beds chosen beside kin | all |
| 65 | reserve-night-sleep | routine | day animals sleep at night, wake for hunger 0.75 or thirst 0.8 | reserve, mission |
| 66 | nocturnal-day-rest | routine | night hunters rest 0.3-0.75 of the day | reserve, mission |
| 67 | greet | routine | sociable animals greet each other with a reply | all |
| 68 | follow-companion | routine | walk with a chosen companion for 20 s | all |
| 69 | sentinel-and-watch | routine | one keeps watch while others eat, idle watching | all |
| 70 | spar | routine | armed adult males lock horns, winner gains | all (reserve males only) |
| 71 | young-play | routine | young chase each other in turns | all |
| 72 | young-practice-hunt | routine | young carnivore rushes livestock without harm | all |
| 73 | mud-dust-bath | routine | mud wallow at a bank, dust bath elsewhere | all |
| 74 | come-to-crowd | routine | curious animals walk to guests at the fence | park |
| 75 | roam | routine | idle wandering, shore species to the shore | all |
| 76 | dusk-chorus | routine | carnivores call at dusk and others answer | all |
| 77 | gaze | routine | head turns toward guests, vehicles, the helicopter | all |
| 78 | park-breeding-gate | breeding | who may lay in a park | park |
| 79 | reserve-breeding-gate | breeding | reserve gates: prey days, hunger, island full | reserve, mission |
| 80 | lay-clutch | breeding | breeding clock and clutch size | all |
| 81 | nest-hatch | breeding | incubation, hatchlings, nest losses | all |
| 82 | mother-tends-nest | breeding | a fed mother returns to her nest | reserve, mission |
| 83 | young-fed-by-mother | breeding | a young carnivore's hunger is capped near its mother | reserve, mission |
| 84 | traits-inheritance | breeding | build, pace, life inherited with mutation | all |
| 85 | spay-neuter | breeding | rangers spay in 10 s, the animal stops breeding | park |
| 86 | reserve-release-stocking | reserve herds | released ages and stocking plan | reserve, mission |
| 87 | reserve-band-join | reserve herds | animals join bands within 60 m | reserve, mission |
| 88 | reserve-herd-part | reserve herds | an oversized herd splits along its long axis | reserve, mission |
| 89 | reserve-young-follow | reserve herds | young keep within 3 cells of their mother | reserve, mission |
| 90 | reserve-range-anchor | reserve herds | herd anchor moves to food and water, territory range | reserve, mission |
| 91 | reserve-rival-fight | reserve herds | rival males fight, the loser is beaten 2 days | reserve, mission |
| 92 | reserve-lone-male-seeks-mate | reserve herds | a lone male hunter roams toward females | reserve, mission |
| 93 | reserve-pack-leader-female | reserve herds | only the leading female of a pack lays | reserve, mission |
| 94 | rampage | fences | an unhappy animal attacks its fence | park |
| 95 | fence-leaning | fences | high-fence species lean on weak fences about twice a day | park |
| 96 | escape-detect | fences | loose and contained alerts, home cell | park |
| 97 | ranger-recapture | staff | jeep darts and returns loose animals | park |
| 98 | dart-sleep | staff | dart dose, onset and sleep length | all |
| 99 | helicopter-dart-sling | staff | helicopter darts and slings animals home | park |
| 100 | lightning-fence-damage | fences | storms damage fences that animals can then break | all (fences) |
| 101 | vehicle-shy-yield | people | step off moving vehicles, yield to a stopped one | park |
| 102 | owner-react-park | people | shy animals step off and curious ones look at the owner | park |
| 103 | owner-wary-reserve | people | wild herbivores flee the owner within 45 m | reserve, mission |
| 104 | flight-long-walk | flight | Quetzalcoatlus flies walks of 50 m (36 m reserve) or more | all |
| 105 | flight-stray-storm | flight | storm flights blown out of the exhibit | park |
| 106 | flight-stray-fish | flight | fished-out flyer leaves to fish | park |
| 107 | flight-foray | flight | flies out for a wild goat or pig and carries it home | park |
| 108 | flight-shot-falls | flight | darted or shot flyer falls limp or dives | all |
| 109 | stock-feeder-release | livestock | feeder release rate, pause limits, ceiling | park |
| 110 | stock-needs-death | livestock | goat and pig hunger, thirst, health, death | all |
| 111 | stock-graze-forage | livestock | head-down grazing and moving to fresh ground | all |
| 112 | stock-water | livestock | seek water at 0.55, drink 8 s, bank patience 90 s | all |
| 113 | stock-herd-cohesion | livestock | regroup, follow the lead, anchor | all |
| 114 | stock-herd-join-split | livestock | small herds merge, large herds split | all |
| 115 | stock-alarm-flee | livestock | alarm radius, sight factors, relay 3 hops | all |
| 116 | stock-stalker-late | livestock | stalking hunters seen at 0.55 of range | all |
| 117 | stock-pig-defense | livestock | sow or boar gores a small hunter | all |
| 118 | stock-keep-clear-make-way | livestock | keep clear of idle carnivores, bolt from runners | all |
| 119 | stock-butting | livestock | billies butt heads to settle the lead | all |
| 120 | stock-pig-wallow | livestock | pigs wallow at a bank at midday | all |
| 121 | stock-goat-shade-rest | livestock | goats seek shade at midday and rest | all |
| 122 | stock-lookout | livestock | a herd of 4+ posts a lookout | all |
| 123 | stock-night-bed | livestock | herd beds down at dusk | all |
| 124 | stock-storm-thunder | livestock | bunch up and shelter in storms, thunder scares | all |
| 125 | stock-kill-dread | livestock | herd keeps 28 m off a kill site for half a day | all |
| 126 | stock-company-guard | livestock | graze near herbivores and armed dinos | all |
| 127 | stock-people-traffic | livestock | shy of the owner on foot, curious goats, vehicles | all |
| 128 | stock-breeding-young | livestock | births, litters, suckling, kids follow mother | all |
| 129 | stock-old-age | livestock | lifespan death, old animals slow | all |
| 130 | stock-pig-scavenge | livestock | pigs eat carcasses with no dino within 10 m | all |
| 131 | wild-livestock-catch | livestock | wild goats and pigs, ranger catching, reserve stocking | park, reserve |
| 132 | dino-carcass-rot | carcasses | dino carcass spoils and vultures strip it | all |
| 133 | stock-carcass-rot | carcasses | goat and pig carcass spoils in half a day | all |
| 134 | owner-hunted-land | owner as prey | carnivores hunt the owner on foot | all |
| 135 | owner-hunted-water | owner as prey | hunters follow the owner into water and wait at the bank | all |
| 136 | owner-stealth | owner as prey | stance, cover, night and wind change detection | reserve, mission |
| 137 | night-raptor-pack | owner as prey | Deinonychus pack rallies and circles the owner at night | reserve, mission |
| 138 | campfire-guard-shield | owner as prey | a fire (9 m) and a guard (12 m) protect him | reserve / park |
| 139 | moby-visit | Moby | visit odds, stay, leave | park |
| 140 | moby-rampage | Moby | targets, trampling, kills, scares dinos | park |
| 141 | mission-played-animal | missions | the player as a T. rex or pig | mission |
| 142 | mission-herds | missions | mission animal populations and hunts | mission |

---

# A. Needs, health, aging, illness (dinosaurs)

All of A1-A7 are computed in the native kernel, `Animals.needsOne` (`animals.zig:2150-2202`), from row fields that the script fills in `Dinosaur._fill_row` (`dinosaur.gd:351-368`). These are the most direct regression probes because they are pure arithmetic per tick.

### 1. `dino-hunger-clock`
- **What:** Hunger runs from 0 (full) to 1 (empty) over the species' `meal` days. In a reserve's dark, an animal asleep or dozing burns at `NIGHT_BURN`.
- **Code:** `hunger += burn*dt/(meal*DAY_LENGTH)` (`animals.zig:2163`). `burn` = `Dinosaur.NIGHT_BURN` 0.5 (`dinosaur.gd:2881`) when reserve, dark and SLEEP or DOZE, else 1 (`animals.zig:2157`). `meal` per species is in `game.gd:106-229` (e.g. Edmontosaurus 0.75, Deinonychus 4.0, T. rex 2.0, Brachiosaurus 0.6). Food per day = `food x lerp(0.25,1,growth) x build^2` (`dinosaur.gd:686-687`). Stomach is at `:691-692`.
- **Modes:** all. A played mission animal (`DF_CONTROLLED`) is exempt (`animals.zig:2161`).
- **Scenario:** One grown animal of each species, alone, fed nothing (remove food sources, or set its state SLEEP for the night variant), with hunger 0. Run 1 game day.
- **Metrics:** (1) hunger after exactly 0.25 day, per species (expect 0.25/meal x 1 = e.g. 0.333 Edmontosaurus, 0.0625 Deinonychus). (2) Same with SLEEP in a reserve night (expect half). (3) Time in game-seconds to reach hunger 1.
- **Staging (0.3.1):** `BuildTool.spawn_dino`. Freeze the decision (`d.state = SLEEP; d.sleep_left = 1e9`) so it does not eat. Use `Game.reserve = true` plus `Game.dark()` true (`--reserve --night`) for the night variant. `animal_test.gd` `_needs` (`:100-150`) already compares the kernel to a GDScript reference (`_ref_needs`, `:152-194`). Reuse it as the oracle.

### 2. `dino-thirst-clock`
- **What:** Thirst rises linearly at the species' `thirst_rate` per game-second. It runs at 0.4 of that in a reserve and at 0.3 while asleep.
- **Code:** `thirst += thirst_rate*dt*slow` (`animals.zig:2164`), `slow` = 0.3 asleep (`:2155`). Row rate = `thirst_rate x Wildlife.THIRST` (0.4) in a reserve (`dinosaur.gd:362`, `wildlife.gd:87-122` block). Species rates are 1/260 to 1/220 per s (`game.gd`: Deinosuchus and Spinosaurus 1/220, Stegosaurus 1/270, Quetzalcoatlus and Brachiosaurus 1/240).
- **Modes:** all.
- **Scenario:** As A1, a pen with no water.
- **Metrics:** (1) Seconds from thirst 0 to 1, park, awake (expect 260 for most species). (2) Same in a reserve (expect 650). (3) Ratio asleep to awake (expect 0.3).
- **Staging:** as A1. `--drypen` gives a pen with no pond (testing-flags.md).

### 3. `dino-starve-parch-damage`
- **What:** Once hunger or thirst reaches 1, health drains. The drain is in units of the health fraction per second.
- **Code:** `animals.zig:2186-2191`. In a reserve, starving but not parched: `health -= dt/starve`. `starve` = `Wildlife.STARVE` 300 s, or `STARVE_HUNTER` 720 s for a carnivore with mass of at least `BIG_HUNTER` 1000 kg (`dinosaur.gd:364`). Everything else (any park case, any thirst 1): `health -= dt/90`. Death is `DE_END` at health 0 (`:2199`). The cause is chosen in `_needs_event` (`dinosaur.gd:1203-1216`): "starvation" if hunger >= 1, else "dehydration" if thirst >= 1, else "illness" if sick, else "its injuries".
- **Modes:** all.
- **Scenario:** A grown Edmontosaurus, Deinonychus and Tyrannosaurus with hunger 1, thirst 0.5, health 1. A second set with thirst 1.
- **Metrics:** (1) Seconds to death per case: park 90 s; reserve hunger-only 300 s (Edmontosaurus, Deinonychus) and 720 s (T. rex); thirst 90 s. (2) The death cause string recorded (`Wildlife.note_death`, `wildlife.gd:1318-1334`).
- **Staging:** Pin the needs by setting `hunger`/`thirst` each step, or block food and water. In a reserve, take the cause from the history row key `died_<cause>` or from the `DEATH` lines (`Wildlife.log_deaths`, `wildlife.gd:1332`).

### 4. `dino-heal`
- **What:** A dinosaur that is not sick and has hunger < 0.7 and thirst < 0.7 regains health at 1/240 of full per second. There is no regen while sick or starving.
- **Code:** `animals.zig:2192-2196`. Sick drain is `dt/420` (`:2193`), which replaces healing.
- **Modes:** all.
- **Scenario:** Health 0.3, hunger and thirst 0.2, not sick, kept still.
- **Metrics:** (1) Health after 60 s (expect 0.55). (2) Seconds to full (expect 168). (3) With `sick = true`: health after 60 s (expect about 0.157).
- **Staging:** As A1.

### 5. `dino-growth`
- **What:** A hatchling grows from its starting growth to 1 over the growth time. Growth scales size, speed (`lerp(0.6,1,growth)`), bite and food.
- **Code:** `growth += day_dt/grow` (`animals.zig:2180-2185`). `grow` = `Game.GROW_DAYS` 1.0 day in a park (`game.gd:62`), or `Wildlife.ECO[sp].grow` 4-9 days in a reserve (`wildlife.gd:43-59`, `dinosaur.gd:363`). A redraw event fires every 0.004. Speed factor is `animals.zig:2507`. Bite scale is `lerp(0.4,1,growth)` (`dinosaur.gd:3971-3987`).
- **Modes:** all.
- **Scenario:** One hatchling (growth 0.05) per species, fed and watered.
- **Metrics:** (1) Game days to growth 1 (park 0.95 d; reserve ECO grow days x 0.95). (2) Walk speed at growth 0.5 relative to adult (0.8). (3) Number of DE_GREW events per day (about 237 in a park).
- **Staging:** `BuildTool.spawn_dino(sp, c, 1.0, 0.05)`. Keep hunger at 0.1 by hand.

### 6. `dino-old-age`
- **What:** An animal dies of old age when its age passes its lifespan. Lifespan = ECO life days x the individual `life_factor` x `genome_life(genome)`. This applies in parks too (since 2026-12-13).
- **Code:**
  - Lifespan: `dinosaur.gd:868-869`. Set in the row: `:372-375`. `life_factor` = randf 0.85-1.15 at setup (`:326`).
  - `Wildlife.life_days` is at `wildlife.gd:168-170`. `genome_life` is `GENOME_LIFE_LOW` 0.4 at the lowest genome (`:178-180`). ECO life ranges are at `:43-59` (Thescelosaurus 16-22 days, Brachiosaurus 50-64).
  - The end is in `animals.zig:2199`. `breed_test.gd` `_lifespans` (`:362-378`) checks "a whole genome lives the reserve's days", "half a genome lives ...", "three quarters ... 70%".
- **Modes:** all.
- **Scenario:** Spawn 50 grown animals of one species with age set to 0.99 x lifespan.
- **Metrics:** (1) Mean and min/max lifespan in days over 200 spawns per species (genome 1). (2) Lifespan ratio at genome 0.5 and 0.75. (3) Share of deaths with cause "old age" in a 40-day reserve run.
- **Staging:** Set `d.age` directly. In a park, `d.genome` can be set before `_set_life()`.

### 7. `dino-vigor-slowdown`
- **What:** Speed multiplier from condition. Old age takes it to `aged` 0.65 over the last 20% of life. Low health takes it to 0.55 at health 0 (full speed at health 0.6 or more). Hunger or thirst of 0.95 or more gives 0.8. Lame takes `LAME_SLOW` 0.6 x `lame` off. Sick multiplies by 0.6. Stagger slows by up to 0.85.
- **Code:**
  - `vigorBy`: `animals.zig:1477-1482`. `vigorOf`: `:2677-2679`. Applied in the walk step: `:2506-2508`.
  - Lame and stagger constants: `dinosaur.gd:4267-4273` (STAGGER 0.5, STAGGER_MAX 1.2, STAGGER_SLOW 0.85, LAME_HIT 0.5, LAME_MAX 0.9, LAME_SLOW 0.6, LAME_HEAL 0.5 per day). Lame heals in the kernel at `animals.zig:2177`.
- **Modes:** all (lameness and stagger come from rifle hits: reserve and mission).
- **Scenario:** A grown Edmontosaurus on a 60 m straight route at walk and at run. Variants: age 0.9 x life, health 0.3, hunger 0.96, sick, lame 0.5.
- **Metrics:** (1) Steady speed as a fraction of base (expect 0.825 old at 90%, 0.80 at health 0.3, 0.8 hungry, 0.6 sick, 0.7 lame 0.5). (2) Lame after 1 game day from 0.5 (expect 0).
- **Staging:** Route with `d._route_to(cell)`, state WANDER for walk or FLEE for run. `breed_test.gd` checks "the very old slow down in a park".

### 8. `dino-illness-onset`
- **What:** Every 10 s each healthy dinosaur may fall sick, with a daily chance of 0.06 x (2 - genome) x (1.6 - comfort) x 1.5 during a storm (storm > 0.5).
- **Code:** `events.gd:259-266`, the roll every `_ill_t` 10 s (`:155-158`). Gated by `Game.has(&"park_events")` (`:153`). `start_illness` posts the notice (`:269-276`).
- **Modes:** park, exercise.
- **Scenario:** 100 grown Edmontosaurus with fixed comfort (0.5) and genome 1. No rangers. Seed `Game.events.rng`.
- **Metrics:** (1) Animals sick after 1 day (expect about 6.4, from p = 0.06 x 1 x 1.1). (2) The same with genome 0.5 (x1.5) and in a forced storm (x1.5).
- **Staging:** `Game.events._roll_illness(10.0)` called directly in a loop gives the pure rate. `--sick` makes animals sick (testing-flags.md). Comfort is recomputed every 3 s, so pin it.

### 9. `dino-sick-effects-treatment`
- **What:** A sick animal loses health at 1/420 per s, moves at 0.6 speed, shows at half wow, and its comfort drops 0.2. A ranger jeep treats it: `cure()` gives +0.15 health and clears `sick`. While a ranger comes, the animal stands still for treatment.
- **Code:**
  - Drain: `animals.zig:2193`. Speed: `:2507`. Wow: `dinosaur.gd:746-753`. Comfort −0.2: `_compute_comfort` `:1585-1651`.
  - `cure`: `:1755-1757`. `_stand_for_treatment`: `:3392-3418`. Ranger jobs (treat after loose tranq): `staff.gd:974-1009`.
- **Modes:** park, exercise.
- **Scenario:** Demo park with one ranger station. Make one Triceratops sick at t=0.
- **Metrics:** (1) Seconds from sick to cured. (2) Health lost meanwhile. (3) Seconds the animal stands still (state) before the jeep arrives.
- **Staging:** `Events.start_illness(d)`. The `--sick` flag. Rangers need a gate into the exhibit (`staff.gd` `_assign`, `map.drive_zone`).

### 10. `dino-comfort`
- **What:** A park animal's comfort (0..1), recomputed every 3 s. It drives rampages, breeding, guest show value and illness. A reserve animal uses `_wild_comfort`.
- **Code:**
  - `_compute_comfort` (`dinosaur.gd:1585-1651`): lack of space −0.45, social shortfall −0.15/−0.1 per missing companion (capped 0.3), forest shortfall −0.3 (cover below `COVER_OK` 0.9 of the species' "forest", trees within `COVER_REACH` 6 cells), weak fence for a high-fence species −0.15, predators sharing the pen −0.35, swim area under `REQUIRED` 48 cells −0.75 (under `LIKED` 120 −0.15; `water_habitat.gd:25-26`), no water −0.1, hunger or thirst > 0.6 x0.6, sick −0.2, storm −0.15, plus `EASE_COMFORT` 0.06 x `routine.ease` (`:1683`).
  - `_wild_comfort`: `:1656-1679`.
- **Modes:** park (reserve: wild comfort).
- **Scenario:** A grid of single-factor pens: Edmontosaurus alone vs. with 2 others, pen of 20 vs. 60 cells per animal, 0 vs. 30% trees, with or without a pond, with or without an Allosaurus.
- **Metrics:** (1) Comfort after 10 s for each variant (exact constants). (2) Delta per factor.
- **Staging:** `_make_pen()` gives a bare high-fence pen. Add trees with `map.add_tree`. A pond comes from `Game.terrain.apply_brush(..., "flatten", 1.0, -2.8)` as `behavior_test._baths` does (`:339-343`).

### 11. `dino-dehydration-warning`
- **What:** In a park, a contained animal whose thirst passes 0.75 with no reachable water posts one warning (re-armed below 0.5). With no water it then dies of dehydration (A3).
- **Code:** `dinosaur.gd:1544-1549`. `has_water` is at `:2412`.
- **Modes:** park.
- **Scenario:** Allosaurus in a pen without a pond.
- **Metrics:** (1) Game-seconds to the warning (expect about 195 s at 1/260 per s from 0). (2) Seconds to death by dehydration (about 260 + 90 s from 0). (3) Warnings posted (1).
- **Staging:** `--demo --drypen` (testing-flags.md).

### 12. `dino-show-value`
- **What:** How good a show an animal puts on for guests at a moment, by state, plus the spectacle kinds that make guests walk over.
- **Code:**
  - `SHOW` table (`dinosaur.gd:760-766`): HUNT 1.6, AMBUSH 1.6, EAT 1.25 (carnivore 1.5), FISH 1.5, SWIM 1.4, DEFEND 1.5, SPAR 1.45, PLAY 1.35, DOZE 0.6, and so on.
  - Comfort under `UNHAPPY` 0.35 multiplies the show by 0.7 (`:767-768`, `showing` `:771-781`).
  - `spectacle()` (`:788-805`) returns hunt (also while carrying a foray kill), giant (browsing a giant tree), swim, or newborn (`Game.NEWBORN_DAYS` 2, `NEWBORN_WOW` 1.5, `game.gd:867-868`).
  - `wow()`: `:746-753`.
- **Modes:** park.
- **Scenario:** Any exhibit over 1 game day, sampling every 1 s.
- **Metrics:** (1) Share of time each species spends in each state (state histogram). (2) Mean `showing()`. (3) Share of seconds with a non-empty `spectacle()`.
- **Staging:** The state histogram is a strong broad regression probe for everything in sections C to G. The `--simtest` DAY line prints a state count per day (`main.gd:5050-5072`).

---

# B. Herbivore feeding and vegetation

### 13. `herb-appetite-feeding-times`
- **What:** A herbivore goes to eat once hunger passes 0.32 during its feeding times (day_time < 0.29 or 0.66-0.89, shifted by its own clock offset), otherwise 0.5. In a reserve's night a day animal waits for 0.75.
- **Code:** `_decide` `dinosaur.gd:1920-1927` (forage 0.32 / 0.5; `NIGHT_APPETITE` 0.75 `:1834`). `DinoRoutine.feeding_time` `dino_routine.gd:91-93`. The ladder order (drink first if thirst > 0.55 and thirst >= hunger or > 0.8; eat; drink) is at `:1930-1934`.
- **Modes:** all.
- **Scenario:** One grown Edmontosaurus in a grassy pen with a pond. Sample from day_time 0.0 to 1.0.
- **Metrics:** (1) Mean hunger at which EAT or TO_FOOD starts inside vs. outside feeding times (expect about 0.32 vs 0.5). (2) Number of meals per game day. (3) Share of time in EAT.
- **Staging:** `BehaviorTest._make_pen` plus `_spawn`. Live tick for 1-3 days. Log `state_name()` per second.

### 14. `herb-graze`
- **What:** If the pasture under it is 0.25 or more, it grazes on the spot (EAT, timer 8 s). Each second it crops up to stomach/20 kg from the 4 x 4-cell pasture patch and stops when the patch gives under 30% of the bite. Otherwise it walks to fresh ground (`Wildlife.fresh_ground`, 8 samples, best score above 0.25) within 9 cells, 28 if hunger > 0.7, or 60 if desperate.
- **Code:**
  - `_land_eat` `dinosaur.gd:2280-2309`; `_crop` `:3993-4000` (`PASTURE_KG` 90, `wildlife.gd:69`).
  - `fresh_ground` `wildlife.gd:690-704`. Pasture graze and regrow in the kernel: `animals.zig:644-712`.
  - Feeder chance first: coverage x (1 − `LAND_SHARE` 0.15) (`:2242`, `:2287-2289`).
- **Modes:** all (since 2026-12-15 one path for park and reserve).
- **Scenario:** A grazer species (Triceratops, browse share 0) alone on a full-grass 10 x 10 pen. A second run on a pen grazed to 0.2.
- **Metrics:** (1) kg eaten per game day vs. `food_per_day` (expect about 190 kg for a grown Triceratops). (2) Pasture level of the patch after a 30 s meal. (3) Distance walked to fresh ground when the patch is below 0.25.
- **Staging:** `Game.livestock.pasture(c)` reads and `Game.livestock.graze(c, share)` sets (eat to a level). `dino_routine_test` `_check_needs` shows hand-setting a patch. `--forest` with `--simtest` prints `grazed=` (patches under 0.25).

### 15. `herb-browse`
- **What:** Browsers (ECO `browse` share: Edmontosaurus 0.25, Thescelosaurus 0.3, Stegosaurus 0.6, Ankylosaurus 0.15, Brachiosaurus 1.0) take a tree with that probability. A pure browser browses unless hunger reaches 0.85.
- **Code:**
  - Tree choice `_nearest_tree` (`dinosaur.gd:2659-2687`): score (d² + 4)/left⁴. It avoids trees with less than `STRAIN_BELOW` 0.4 of their leaves while hunger < `THIN_FROM` 0.6, and below that takes anything with a quarter left (`:954-955`).
  - Order (`_go_browse`, `:2337-2386`): a giant first (within 24 cells, if leafier than `LEAFY` 0.6), else within 10 cells, else 24 cells when hungry > 0.5 or the near tree is thin. It stands on an adjacent cell its body fits.
  - Eating `_strip` (`:4004-4011`): stomach/20 kg a second from `BROWSE_KG` 350 kg per tree (`wildlife.gd:66`). Leaves regrow over `BROWSE_DAYS` 8 (`:67`).
  - Missed trees: `MISS_TIME` 120 s, `MISS_MOST` 4 (`dinosaur.gd:3658-3659`).
- **Modes:** all.
- **Scenario:** A Stegosaurus in a pen with 6 trees at known distances. A second run with 3 of them stripped to 0.3.
- **Metrics:** (1) Share of meals from trees vs. grass over 2 days (expect about 0.6). (2) Leaves left on each tree after a day. (3) Number of distinct trees used.
- **Staging:** `Game.wildlife.browse(c)` reads leaves. `take_browse(c, share)` (`wildlife.gd:1408-1418`) strips them. `--demo --scenerytest` covers it.

### 16. `herb-giant-tree-browse`
- **What:** Only a grown Brachiosaurus reaches giant trees (`reaches_giants`, `dinosaur.gd:911`). A giant counts as `GIANT_LEAVES` 5 trees of leaves (`wildlife.gd:1406`). It is stripped `GIANT_BITE` 1.8x faster (`dinosaur.gd:951`). Guests see a show of `GIANT_SHOW` 1.45 and the "giant" spectacle (`:950`, `:788-805`).
- **Modes:** all.
- **Scenario:** A grown and a half-grown Brachiosaurus next to one giant tree and two ordinary trees.
- **Metrics:** (1) Share of browse meals at the giant per animal (half-grown 0). (2) kg per second while browsing the giant vs. an ordinary tree (expect 1.8x). (3) Seconds with spectacle "giant".
- **Staging:** `--demo --giants` gives giant trees round a hungry Brachiosaurus. `--scenerytest` checks "feed only a grown Brachiosaurus".

### 17. `herb-feeder`
- **What:** A Herbivore Feeder counts as `FEEDER_KG` 400 kg a day. Coverage = feeders x 400 / the exhibit herbivores' daily need, capped at 1. With coverage c, a herbivore first tries the feeder with probability c x 0.85. At the feeder, hunger drops by 1.5 x dt/6 per second (a full stomach in about 4 s). With full cover, about 15% of meals still come from the land.
- **Code:** `_go_feeder` `dinosaur.gd:2213-2236`; constants `:2240-2242`; `_feeder_coverage` `:2248-2269`; feeder bite `:3859-3860`.
- **Modes:** park (any mode with feeder buildings; a reserve normally has none).
- **Scenario:** An exhibit of 4 Edmontosaurus (need 4 x 130 kg = 520 kg) with 0, 1 and 2 feeders.
- **Metrics:** (1) Share of meals at the feeder (expect 0, about 0.65, 0.85). (2) Pasture eaten per day. (3) Trees browsed to death in 8 days.
- **Staging:** Measured on the showcase with `--showcase --simtest=1 --forest --ticks=3600 --deterministic` (livestock.md). The FOREST line gives trees died and grazed patches.

### 18. `herb-fresh-ground-range-far`
- **What:** A herbivore with nothing to eat in reach walks to fresh ground (B14). A desperate one (reserve, growth > 0.3, hunger > 0.8 or herbivore thirst > 0.8) sets off 25-60 cells in a random direction on its own land (PATROL, `_prowl_t` 20 s).
- **Code:** `_range_far` `dinosaur.gd:2314-2328`; `desperate()` `:1856-1857`, `DESPERATE` 0.8 `:1850`.
- **Modes:** reach for fresh ground: all. Range-far: reserve and mission.
- **Scenario:** Reserve. One Triceratops at hunger 0.85 on bare ground (pasture 0 in 60 cells).
- **Metrics:** (1) Distance of each PATROL trip (expect 50-120 m). (2) Time until the first meal. (3) Survival time vs. the A3 clock.
- **Staging:** Zero the pasture with `Game.livestock.graze` over an area.

### 19. `trees-browsed-to-death`
- **What:** A tree eaten below `STRAIN_BELOW` 0.4 of its leaves builds strain. After `STRAIN_DAYS` 8 days of strain it dies and becomes a snag for `SNAG_DAYS` 4, then falls. Strain heals over `HEAL_DAYS` 8. A sapling returns after `RETURN_DAYS` 12 if the ground's grass is at least `SAPLING_GRASS` 0.6 and leaves at least `SAPLING_LEAVES` 0.3. Trees are tended every `TEND_EVERY` 1 s, `TEND_SOME` 48 at a time.
- **Code:** constants `wildlife.gd:1444-1452`; `_strain_now` `:1493-1496`; `_tend_trees` `:1532-1577`; `_kill_tree` `:1580-1589`; `forest_text` `:1473-1484`; history key `trees_died` (`_close_day` `:1700-1729`).
- **Modes:** all.
- **Scenario:** 6 Stegosaurus (browse 0.6) in a pen with 10 trees and no feeder, 20 days.
- **Metrics:** (1) Trees died by day 10 and 20. (2) Mean leaves per tree per day. (3) Snags standing per day.
- **Staging:** The `--forest` FOREST line: `FOREST <day> died=<n> <forest_text> grazed=<n>` (`main.gd:5073-5075`). `--demo --scenerytest`.

### 20. `pasture-regrow-overgrazing`
- **What:** Pasture is kept per 4 x 4-cell patch (`Livestock.PATCH`). An eaten-off patch regrows over `REGROW_DAYS` 12 at the season's rate. Goats, pigs and herbivores share it.
- **Code:** `livestock.gd:42-43`; kernel `Pasture` `animals.zig:644-712` (regrow, `at`, `graze`). The grass clock runs at `Season.rate()` (`season.gd:40-41`). Wildlife's leaf clock is `wildlife.gd:1367-1370`.
- **Modes:** all.
- **Scenario:** Graze one patch to 0, then leave it.
- **Metrics:** (1) Pasture after 3, 6 and 12 days at season phase 0 and in the dry season. (2) `Livestock.bare_patches(0.25)` per day in a 20-day reserve run.
- **Staging:** `--overgraze=X,Z[,R]` paints an overgrazed area (reserve.md). `--season=F` sets the season phase.

### 21. `season-cycle`
- **What:** A 24-day year (`Season.DAYS`). Rate = 1 + `SWING` 0.6 x sin(2π phase): wet when phase < 0.5. Growth of grass and leaves and storm odds follow it.
- **Code:** `season.gd:22-50`; storms `events.gd:183-188` (`STORM_CHANCE` 0.3 x `Season.rate()`, `CLOUDY_CHANCE` 0.65 ± `CLOUDY_SWING` 0.2 x swing).
- **Modes:** all.
- **Scenario:** No animals. Read `Season.rate()` at phases 0, 0.25, 0.5 and 0.75, and count storms over 48 days.
- **Metrics:** (1) `rate()` at the four phases (1, 1.6, 1, 0.4). (2) Storms per wet vs. dry half-year over 10 seeds.
- **Staging:** `--seasontest` (`season_test.gd:25`). `--season=F`.

---

# C. Drinking, wading, swimming

### 22. `dino-drink`
- **What:** A thirsty animal asks the kernel for a bank (`dino_find_water`, the same finder the goats use). Banks other drinkers are heading to count as busy, and a companion's bank pulls it alongside. It walks there (TO_WATER), turns to the water and drinks (DRINK, timer 6 s): thirst falls by dt/4 per second until 0.02 or the timer ends.
- **Code:** `_go_drink` `dinosaur.gd:2423-2448`; arrival and DRINK `:3876-3896`; `_drinking_edge` `:4164`. Kernel bank scoring: `animals.zig` `bank` `:1871-1919` (occupied penalty 100, spread hash, near-companion bonus) and `Ground.drinkEdge` `:574-598`. Thresholds are in A13 / `:1924-1934` (dry 0.55, `NIGHT_THIRST` 0.8, `THIRST_FIRST` 0.8).
- **Modes:** all. The sea is not drinkable (reserve_test "the sea's shore is no place to drink").
- **Scenario:** A pen with a pond. 5 Edmontosaurus at thirst 0.6, placed 20 m from the pond.
- **Metrics:** (1) Time from decision to DRINK. (2) Thirst at the end of the drink (expect 0 after 2.4 s from 0.6 when thirst reaches 0.02, since dt/4 per s). (3) Count of distinct bank cells used by the 5 (spread). (4) Mean distance between drinkers.
- **Staging:** `BehaviorTest`'s pond (`_baths`, `:339-343`). `dino_routine_test` `_check_interruptions` checks "it makes for a bank it can drink at, as goats do".

### 23. `dino-thirst-overrides`
- **What:** Several thirst overrides:
  - A hunter or animal heading to food with thirst > 0.85 and thirst > hunger abandons the hunt to drink (`dinosaur.gd:1904`).
  - Thirst > 0.55 (0.8 at a reserve night) is drunk before food when thirst >= hunger or > 0.8 (`:1930-1931`).
  - Dozing is interrupted by thirst (dinotest "thirst interrupts dozing").
  - A companion going to drink pulls one with thirst > 0.26 along (`dino_routine.gd:129-131`).
- **Modes:** all.
- **Scenario:** An Allosaurus hunting a goat with thirst set to 0.9, hunger 0.6.
- **Metrics:** (1) Seconds until the state leaves HUNT for TO_WATER. (2) Share of hunts abandoned for water in a 3-day run.
- **Staging:** `allo._start_hunt(goat)` as in `behavior_test._stalking`. Then set thirst.

### 24. `dino-wade`
- **What:** In a park exhibit (never in a reserve), an idle non-swimmer may go wading.
  - **Chance:** each idle decision, `water_chance()`: the species' `wade` value (Edmontosaurus 0.14, Brachiosaurus 0.12, default 0.07), x1.6 at midday (0.36-0.62), x1.5 if thirst > 0.3, 0 if growth <= 0.3.
  - **Entry:** it picks a bank within about 30 cells with water no deeper than `wade_depth()` = 0.8 x head height. It floods up to `WADE_REACH` 9 steps (at most `WADE_CELLS` 260 cells). It skips the trip if the pool has fewer than 10 x (company+1) cells and there is company. It wades out to a far cell.
  - **In the water:** it stands 5-12 s drinking (thirst −dt/5), then makes 0-2 more legs within 5 steps, then goes out to the nearest exit (or a random one with p 0.6). Its speed is walk x lerp(0.6,1,growth) x lerp(0.9,0.45,depth/wade_depth).
  - **Cooldown:** 45 s after a wade (`finish`).
- **Code:**
  - `water_chance` `dinosaur.gd:2400-2408`; `wade_depth` `:966-967`; `_start_wade` `water_habitat.gd:522-584`.
  - `_wade_flood` `:502-519`; `_step_wade` `:655-770` (stand and drink `:698-704`; legs `:705-716`; speed `:728-731`).
  - `_wade_out` `:584-619`; `finish` cooldowns `:483-491`; constants `:25-36`.
- **Modes:** park only (reserve disabled: `water_habitat.gd:526-531`).
- **Scenario:** One Edmontosaurus in a pen with a shallow pond (0.5-1.5 m deep), day_time 0.45, thirst 0.4. Run 2 game days.
- **Metrics:** (1) Wading trips per game day. (2) Mean seconds in water per trip. (3) Maximum depth stood in / `wade_depth()` (must be ≤ 1). (4) Share of trips that exit on the exhibit's own bank (must be 1).
- **Staging:** `--demo --wade` (dinosaurs.md). `dino_routine_test` `_check_wading` (`:1298-1333`): "it wades in", "never deeper than its chin", "comes out in its own exhibit". `--containtest` checks a wader keeps its exhibit.

### 25. `dino-swim`
- **What:** Swimmers (Deinosuchus and Spinosaurus, `aquatic`) go into the water when idle.
  - **Chance:** `water_chance` 0.9 for the ambusher, 0.65 otherwise.
  - **Target cell:** when it wants fish, the pool cell with the most fish (`Fishery.best_of`); in a reserve, the nearest of 10 random lake cells; otherwise a random one.
  - **In the water:** it swims at 2.4 m/s and floats 30-70 s (lurker) or 8-18 s (others), losing thirst at dt/6 while floating. A lurker waits again for 20-40 s. With no bank it floats 20-40 s.
  - **Cooldown:** 16 s after a swim.
- **Code:** `water_habitat.gd` `start` `:108-139`; `step` `:273-377` (speed `:363`); `finish` `:483-491`. Pool survey: `survey` `:72-98`. Comfort needs `REQUIRED` 48 / `LIKED` 120 swim cells (`:25-26`, A10).
- **Modes:** all (a reserve's swimmers use any lake, pond or the sea).
- **Scenario:** A Spinosaurus in a pen with a 150-cell pool, fed and watered. 2 game days.
- **Metrics:** (1) Swim trips per day. (2) Mean seconds per trip. (3) Share of time in SWIM, FISH, TO_SWIM or RETURN_BANK. (4) Max distance from the bank.
- **Staging:** `dino_routine_test` `_check_swimming` (`:192-232`): "small pond counts only its swimming area", "enlarging a pond improves welfare", "swims, catches food and returns to dry land". `--demo --dinotest` prints SPINOTEST.

### 26. `dino-return-to-bank`
- **What:** An animal that wakes or is set down in water outside a water state goes to RETURN_BANK, in swim mode for swimmers and wade mode for others, and leaves by the exit finder (`_find_exit`, `EXIT_SEARCH` 20000 cells). A wader whose fences change mid-wade re-plans the way out. One shut in waits 3 s and looks again.
- **Code:** `dinosaur.gd:1329-1335`; `water_habitat.gd` `_find_exit` `:412-447`; `_step_wade` `:669-696`.
- **Modes:** all.
- **Scenario:** Drop a sleeping Triceratops (dart, A98) at the center of a pond 1 m deep and let it wake.
- **Metrics:** (1) Seconds from wake to dry land. (2) Whether it lands in its own exhibit (1/0). (3) Path length.
- **Staging:** `d.place_at(cell)` (`dinosaur.gd:1813`) and `d.dart(5.0)`.

### 27. `dino-bask`
- **What:** A swimmer in the morning (routine time < 0.3) may bask on the shore within 24 cells for 25-45 s (`BASK_CHANCE` 0.35 per routine choice, after the social, watch and wallow options). Ease rises by dt/8 while basking. Show factor 0.9.
- **Code:** `dino_routine.gd:151-152` (choice); `_go_bask` `:415-437`; act `:718-792`; `BASK_CHANCE` `:44`.
- **Modes:** all.
- **Scenario:** A fed Deinosuchus in a pen with a pond, day_time 0.1. Run until 0.3.
- **Metrics:** (1) Bask bouts per morning. (2) Mean seconds per bout. (3) Distance from the bask spot to water.
- **Staging:** `behavior_test._baths` checks "a Deinosuchus goes to bask on the bank" (`:357-363`).

---

# D. Fish

### 28. `fish-diet-balance`
- **What:** Fishers (Deinosuchus and Spinosaurus as swimmers, Quetzalcoatlus from the shore) take about half their food as fish. `fish_balance` tracks fish vs. meat. It wants fish when hunger > 0.75, or > 0.5 with the balance ≤ 0, unless the water came up empty lately (`fish_poor` > 0, `FISH_POOR` 90 s). Without fish due, a park swimmer waits until hunger 0.75 before meat (a reserve one until 0.6, if it has a pool).
- **Code:** `wants_fish` `dinosaur.gd:702-705`; `fish_due` `:709-710`; `ate_fish` `:713-715`; `FISH_POOR` `:160`; `_go_eat` fisher branch `:1965-1976`; `_hunter_eat` starving fisher `:2043-2044`.
- **Modes:** all.
- **Scenario:** A Spinosaurus in a pen with a stocked pool and a Livestock Feeder. 4 game days.
- **Metrics:** (1) kg fish / (kg fish + kg meat) (dinotest checks "fish is half the diet"). (2) Fishing trips per day.
- **Staging:** `dino_routine_test` `_check_fish` (`:304-417`) and `_check_goats` ("a Spinosaurus that has had its fish hunts livestock", "one that has had its meat goes fishing").

### 29. `fish-swim-fishing`
- **What:** A swimmer fishing in water tries a catch every 2.2 s (`Fishery.catch_at`, wanting a share of its stomach). Each try lowers thirst by 0.4 x dt for a swimmer. After `MISSES` 4 empty tries it sets `fish_poor` (90 s). It keeps fishing while hunger > 0.25 and fish are due.
- **Code:** `water_habitat.gd` `fish_tick` `:386-407`; `_go_fish` `dinosaur.gd:4106-4139` (reach 320 cells for a flyer, otherwise 90; best score 0.15).
- **Modes:** all.
- **Scenario:** A hungry (0.8) Spinosaurus at a full pool, then at a pool fished to 10%.
- **Metrics:** (1) kg caught per minute. (2) Tries per catch. (3) Seconds until `fish_poor` is set at a near-empty pool.
- **Staging:** Set fish with `Game.fishery._stock[patch] = Vector2(kg, clock)` (see `fishery.gd:122-133`). dinotest "fishing runs a patch down".

### 30. `fish-shore-fishing`
- **What:** A Quetzalcoatlus (non-swimmer fisher) stands on the bank with its head down to the water (FISH state, `_fish_cell` at a fishing edge). It tries every 2.2 s, and each try lowers thirst by 0.15 x dt for a shore fisher. It flies to far fishing spots (D29 reach 320 cells, K104).
- **Code:** `dinosaur.gd:1315-1321`; `_fishing_edge` `:4157`; `_water_beside` `:4142`; `fish_tick` `water_habitat.gd:386-407`.
- **Modes:** all.
- **Scenario:** A Quetzalcoatlus in an exhibit with a pond, hunger 0.8.
- **Metrics:** (1) kg fish per day. (2) Share of time in FISH. (3) Whether it stays on its own land (1/0).
- **Staging:** dinotest checks "the Quetzalcoatlus fishes from the bank and flies", "it fishes from the bank and eats", "and stays on its own land".

### 31. `fish-stock`
- **What:** Fish stock per 8 x 8-cell patch (`PATCH`). The cap is `KG_PER_CELL` 10 kg per open-water cell. It regrows on a logistic curve at `GROWTH` 0.35 per day. `SEED` 0.04 of the cap always survives. A try catches with probability min(1, density x `CATCH_ODDS` 1.6) and takes min(want, stock − seed).
- **Code:** `fishery.gd:26-30`; `capacity` `:102-119`; `stock` `:122-133`; `catch_at` `:145-158`; `best_of` (score density − dist/400) `:164-176`.
- **Modes:** all.
- **Scenario:** One 64-cell patch (cap 640 kg). Fish it down to seed, then wait 6 days.
- **Metrics:** (1) Density after 1, 3 and 6 days from the seed (logistic from 0.04 at r = 0.35). (2) Catch rate at density 0.5 (expect 0.8). (3) Kg never below 25.6 (the seed).
- **Staging:** Pure functions: call `Game.fishery.catch_at` in a loop with seeded `Animals.rng`. dinotest checks "a few are always left to breed", "it grows back over days".

---

# E. Hunting and predation

The hunter's meal ladder is one function for every mode, `_hunter_eat` (`dinosaur.gd:1994-2067`). In order:
1. Meat lying about: a dinosaur carcass, then a goat or pig. A reserve hunter looks only within `SENSE` 70 m, doubled when desperate.
2. Reserve only: a nest to tend.
3. Lurking in water (park: until hunger 0.75; reserve: until desperate).
4. A chase: park livestock first, then (Quetzalcoatlus) a foray; reserve `pick` from `HUNT_FROM` 0.5, else easy prey from `OPPORTUNE` 0.25.
5. Reserve only: an egg raid.
6. A starving fisher fishes.
7. Park: wait for the feeder until 0.85, then pen-mates. Reserve: prowl toward quarry or herds, leave an islet, range far when desperate.

Carnivores enter the ladder when hunger passes the appetite: park 0.5; reserve `SCAVENGE` 0.15 (`dinosaur.gd:1920-1923`).

### 32. `hunt-park-prey-choice`
- **What:** A park hunter takes livestock first: a goat or pig a packmate is already after, else the nearest in its region. It turns on dinosaurs only when there is no livestock and no feeder in the region, or when hunger is 0.85 or more. Dinosaur prey must be a herbivore with `rated_health` (health x lerp(0.4,1,growth)) at most the limit: 2.4 x its own rated health (4.0 when hunger > 0.85), plus 1.1 x a hunting partner's. Of those it takes the nearest, or the partner's target.
- **Code:** `Predation._park_stock` `predation.gd:175-181`; `_park_dino` `:186-204`; `_park_limit` `:100-104`; `takes` (park branch) `:61-63`; ladder `dinosaur.gd:2017-2024` and `:2046-2055`.
- **Modes:** park.
- **Scenario:** A pen with an Allosaurus at hunger 0.6 plus (a) 2 goats and an Edmontosaurus, (b) only an Edmontosaurus and a Triceratops, (c) the same at hunger 0.9.
- **Metrics:** (1) Which target is chosen (category) over 50 seeds. (2) Whether the Triceratops (rated 420 vs. a limit of 2.4 x 260 = 624) is taken: yes. (3) Whether the hunter waits for the feeder (E39).
- **Staging:** `Predation.pick(allo, r, Predation.STOCK)` / `Predation.DINOS` can be called directly (`behavior_test._defense` uses it). Remove the demo's feeders, or build the pen apart.

### 33. `hunt-reserve-prey-choice`
- **What:**
  - **Might:** max_health x 1.6 (2.2 if hunger > 0.85), plus 1.1 x max_health of each band packmate of the same species within `PACK_REACH` 60 m that is grown ≥ 0.5 and awake.
  - **Takes:** not its own species and not over its might. Always takes a darted sleeper. No carnivore over 0.4 x its health, and no carnivore at all unless hunger ≥ `STARVING` 0.85. No grown "safe" species (Brachiosaurus) with growth ≥ 0.8 and health > 0.4. No species with population under `RESPITE` 10 unless starving. Defense counts the band's armed guards within 24 m. No prey with defense ≥ 18 when the hunter's health < 0.55 and hunger < 0.85. Finally the fight ratio must hold: defense x prey health ≤ hunter health x 0.4 (0.6 starving).
  - **Pick:** score = dist x 0.6 (young) x 0.7 (hurt) x (1 + def/25) x clamp(`RARE` 16/population, 1, 3) x quarry pull. The search is within `SENSE` 70 m (x2 desperate). Livestock competes at dist x 0.6 for a small hunter (stomach < 60 kg) or x1.6 otherwise. A packmate's current target wins outright.
- **Code:** `might` `predation.gd:40-53`; `takes` `:61-95`; `pick` `:137-170`; `_quarry_pull` `:300-303`; constants `wildlife.gd:61-62, 70-72, 83-89`.
- **Modes:** reserve, mission.
- **Scenario:** A reserve with an Allosaurus (hunger 0.6) 40 m from (a) a herd of 6 Edmontosaurus with a calf, (b) 3 Triceratops, (c) 5 Thescelosaurus, (d) 9 Edmontosaurus only (under RESPITE).
- **Metrics:** (1) Chosen target class over 50 seeds (the calf vs. adults). (2) Fraction of cases where the Triceratops herd is refused. (3) Whether (d) is refused until hunger 0.85.
- **Staging:** `Predation.pick(h, r)` directly after `Animals.refresh()`. `Game.wildlife.count_species()` is called inside. Population counts come from `wildlife.population`, refreshed once a day (`wildlife.gd:823-831`). Set or force-refresh it in the test.

### 34. `hunt-stalk`
- **What:** A hunt starts as a stalk if the prey is further than `rush_reach()` = 10 + 3.4 x size m and not already on guard (fleeing or defending). It does not stalk if a packmate is already running at the prey. The stalk is at `STALK_PACE` 0.85 x walk. The rush (whole pack at once, a roar for bulk ≥ 1) comes when within rush reach, when the prey is on guard, or after `STALK_MOST` 45 s. Prey sees a stalker at `STALK_SEEN` 0.55 of its normal threat distance: x1.6 when watching or watchful, x0.7 while eating, drinking, dozing, wallowing, basking or sparring, x0.75 if the hunter stands in trees (tree fraction > 0.3 within 1 cell).
- **Code:** `dinosaur.gd:2804-2861`; walker pace `animals.zig:2506`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_stalking`: an Edmontosaurus and an Allosaurus (hunger 0.8) 15 cells apart in the pen at day_time 0.15.
- **Metrics:** (1) Max speed while stalking / (walk x pace) (≤ 1.01, expect about 0.85). (2) Distance at the rush (≤ rush_reach + 1.5 unless seen; Allosaurus rush reach = 13.4 m). (3) Detection distance of a stalker by resting vs. watching prey (expect 16 x 0.55 = 8.8 m vs. 25 x 0.88 = 22 m in a park). (4) Seconds of stalk before the rush.
- **Staging:** Exactly `behavior_test.gd:154-192`.

### 35. `hunt-chase-give-up`
- **What:** Once running, the hunter replans its route every 0.7 s toward the prey's cell. In modes with `hunts_give_up` (reserve, mission), a chase not won within `Wildlife.CHASE` 32 s is dropped and the hunter rests `HUNT_REST` 45 s (`_hunt_rest`, which decays x3 when desperate). A bite resets the chase timer. A chase also ends if the prey becomes invalid (other region, dead, out of the region).
- **Code:** `chase_spent` `dinosaur.gd:2499-2506`; HUNT act `:3899-3935`; constants `wildlife.gd:90-91`; rest decay `animals.zig:2172`. The walker's "no headway for `HOLD_MOST` 15 s" blocks a route (`animals.zig:2528-2552`).
- **Modes:** all; give-up in reserve and mission.
- **Scenario:** Reserve. A grown Tyrannosaurus (run 5 m/s in a reserve, `ECO.run`) after a Thescelosaurus (run 8 m/s), 40 m apart.
- **Metrics:** (1) Seconds until the hunt is dropped (expect 32 s). (2) `_hunt_rest` right after (45). (3) Success rate of 100 chases by species pair (e.g. Deinonychus on Thescelosaurus, Allosaurus on Edmontosaurus).
- **Staging:** `h._start_hunt(prey); h.stalking = false`. Run on the live tick. Seed `Animals.seed_all`.

### 36. `hunt-bite-kill`
- **What:** Bite reach = 3.4 x size + 1.2 m, plus prey bulk x 1.5 for a dinosaur, with clear ground between. Damage per second = attack x lerp(0.4,1,growth), applied as a share of the prey's max_health. A dinosaur prey with defense hits back for defense x lerp(0.3,1,growth) x amount/attacker attack. A kill turns the hunt into TO_FOOD on the carcass. A guest kill takes 0.35 off hunger.
- **Code:** `can_bite` `dinosaur.gd:3963-3967`; `bite` `:3971-3987`; `take_damage` `:4206-4228`; `lose_health` `:4194-4203` (counts `note_kill` in a reserve); species attack, defense and health in `game.gd:106-229`.
- **Modes:** all.
- **Scenario:** A grown Deinonychus (attack 16) biting a still Thescelosaurus (health 70, `max_health` = 70 x build²) and a Triceratops calf (growth 0.3).
- **Metrics:** (1) Seconds of contact to kill (Thescelosaurus: 70/16 ≈ 4.4 s at build 1). (2) Damage the hunter takes back from a grown Stegosaurus (defense 20). (3) Bite reach in meters per species pair.
- **Staging:** Freeze the prey (`process_mode` disabled or SLEEP). Put the hunter adjacent. Call `h._start_hunt(p); h.stalking=false`.

### 37. `hunt-pack`
- **What:** Park: a social hunter (social min > 1, i.e. Deinonychus) takes as partner the nearest hungry (> 0.5) packmate of its species within `PARTNER_REACH` 24 m, or one already hunting. The partner adds 1.1 x its rated health to the limit, and the pair share the target. Reserve: band packmates within `PACK_REACH` 60 m add to might (E33). A packmate's target is taken first. The rush is synchronized (E34). At night the Deinonychus pack rallies on the owner (N137).
- **Code:** `partner` `predation.gd:110-129`, `PARTNER_REACH` `:30`; `pick` packmate check `:141-145`; `_stalk` pack rush `dinosaur.gd:2843-2846`.
- **Modes:** all.
- **Scenario:** 3 Deinonychus at hunger 0.6 and one adult Edmontosaurus (health 300) in a pen.
- **Metrics:** (1) Number of raptors with the same `_target` within 5 s of the first hunt. (2) Time to kill vs. a lone raptor. (3) Whether a lone raptor declines the adult (dinotest "lone raptor declines adult herbivores": 300 > 2.4 x 90).
- **Staging:** `BehaviorTest`. Set hunger by hand.

### 38. `hunt-feeder-livestock`
- **What:** A Livestock Feeder opening into a carnivore exhibit releases goats or pigs. Hunters chase them (E32), kill them and eat a full stomach in `MEAL_TIME` 50 s at a park kill (10 s in a reserve, `STOCK_FULL_IN`). A fed hunter leaves goats alone (it needs hunger > 0.5).
- **Code:** release `livestock.gd` `_step` `:438-556`; demand and limit `:171-176, 262-279`; meal `dinosaur.gd:922-947`.
- **Modes:** park.
- **Scenario:** The demo's predator pen (Allosaurus plus feeder), 2 game days.
- **Metrics:** (1) Goats or pigs killed per hunter per day. (2) kg eaten per hunter per day / `food_per_day` (dinotest "eats a believable share of its weight a day", Allosaurus food 30 kg = 1.7%). (3) Live livestock in the pen at day end.
- **Staging:** `dino_routine_test` `_check_goats` (`:494-621`): "a fed hunter leaves the goat alone", "a hungry one hunts it", "the meal counts in kilograms".

### 39. `hunt-feeder-restraint`
- **What:** In a park region with a Livestock Feeder, a hunter that found no goat waits (returns false) until hunger 0.85 before hunting pen-mate dinosaurs. A Deinosuchus lurking in a feeder exhibit strikes only livestock.
- **Code:** `dinosaur.gd:2046-2049`; `Predation.ambush` `predation.gd:282-283`.
- **Modes:** park.
- **Scenario:** An Allosaurus at hunger 0.6 with an Edmontosaurus and a switched-off feeder (no goats).
- **Metrics:** (1) Hunger at which the first hunt of the Edmontosaurus starts (expect > 0.85). (2) With no feeder: expect about 0.5.
- **Staging:** Switch a feeder off (dinotest "a feeder switched off lets nothing out").

### 40. `hunt-reserve-scavenge-first`
- **What:** A reserve carnivore's appetite is `SCAVENGE` 0.15. From there it goes to any carcass of its region within `SENSE` 70 m (140 when desperate), a dinosaur's before a goat's. It skips a carcass it is shunning after giving way.
- **Code:** `dinosaur.gd:1922-1923`; `_hunter_eat` `:1997-2004`; `wildlife.gd:70, 79`.
- **Modes:** reserve, mission.
- **Scenario:** A reserve Allosaurus at hunger 0.2 with a fresh Edmontosaurus carcass 50 m off, then 90 m off.
- **Metrics:** (1) Whether it goes (yes at 50 m, no at 90 m). (2) Time to arrive. (3) kg eaten.
- **Staging:** `BuildTool.spawn_dino` then `die("test")` makes the carcass (`behavior_test._kill_rank`).

### 41. `hunt-reserve-opportune`
- **What:** With hunger between `OPPORTUNE` 0.25 and `HUNT_FROM` 0.5 and no rest pending, a reserve hunter takes easy prey within `EASY_REACH` 30 m. Easy means young (< 0.7), hurt (health < 0.6) or natural quarry; quarry looks nearer by 0.45 or 0.8. Livestock counts when its population is ≥ `RESPITE`. A small hunter with quarry in scent leaves goats for the quarry.
- **Code:** `Predation.easy` `predation.gd:224-244`; ladder `dinosaur.gd:2031-2035`.
- **Modes:** reserve, mission.
- **Scenario:** A Deinonychus at hunger 0.3 with a Triceratops calf 20 m off and an adult Edmontosaurus 10 m off.
- **Metrics:** (1) Target chosen (the calf). (2) Whether a goat 25 m off is taken when a Thescelosaurus is within 300 m (no).
- **Staging:** As E33.

### 42. `hunt-reserve-prowl`
- **What:**
  - **Quarry:** a small reserve hunter (stomach < 60 kg, not a fisher: the raptor) with hunger > 0.25 walks toward the nearest takeable natural quarry within `QUARRY_SCENT` 300 m (PATROL, `_prowl_t` 10 s).
  - **Prowl:** any hunter past `PROWL_FROM` 0.65 heads to `Wildlife.prowl_cell`, the nearest herd within `SCENT` 2000 m.
- **Code:** `dinosaur.gd:2050-2066`; `quarry_cell` `predation.gd:251-265`; `prowl_cell` / `_nearest_food` `wildlife.gd:786-817`.
- **Modes:** reserve, mission.
- **Scenario:** A reserve Deinonychus at hunger 0.3 with Thescelosaurus 200 m away and nothing else within 70 m. An Allosaurus at hunger 0.7 with a herd 400 m away.
- **Metrics:** (1) Seconds until within `SENSE` of the herd. (2) Path length / straight-line distance. (3) Share of raptor kills that are Thescelosaurus in a 40-day run (reserve.md seed table: `KILLS kill_dein=` lines).
- **Staging:** The `--reserverun` KILLS line per day (`main.gd:2700-2711`).

### 43. `hunt-reserve-desperation`
- **What:** Desperate = reserve, growth > 0.3, hunger > 0.8 (or herbivore thirst > 0.8). A desperate hunter:
  - senses twice as far (`DESPERATE_SENSE` 2);
  - stops lurking in water;
  - recovers from being driven off 3x faster (`DESPERATE_REST`);
  - swims off an islet (`leave_islet`, hunger > 0.5, `water_habitat.gd:462-480`);
  - ranges far 25-60 cells (B18).
  Prey see hunters at `STARVING_NERVE` 0.6 of the distance when the prey itself is desperate.
- **Code:** `dinosaur.gd:1850-1857`, `:2007`, `:2063-2066`, `:1878`; `animals.zig:2171-2172`.
- **Modes:** reserve, mission.
- **Scenario:** A reserve Deinosuchus at hunger 0.85 on an islet with no prey. An Allosaurus at 0.85 with prey 120 m off.
- **Metrics:** (1) Seconds until the Deinosuchus leaves the islet. (2) Whether the Allosaurus finds prey at 120 m (yes, within 140). (3) `_hunt_rest` decay rate (3 per s).
- **Staging:** `--watch=SPECIES` prints a species' hunger, thirst, health and state twice a game minute (`main.gd:2681-2691`).

### 44. `deinosuchus-ambush`
- **What:**
  - **Lurk:** a hungry ambusher (`ambush`: Deinosuchus) with a pool goes into the water to lie in wait. In a park it does this until hunger 0.75, in a reserve until desperate. It floats 30-70 s, scanning every 0.5 s.
  - **Target:** prey on its own bank within `AMBUSH_REACH` 18 m once hunger ≥ `AMBUSH_FROM` 0.3. That is livestock first; in a park with a feeder, livestock only.
  - **Lunge:** it surges at run x lerp(0.6,1,growth) x `AMBUSH_SPEED` 1.6 for at most `AMBUSH_TIME` 3.5 s, in steps of at most 0.8 m. It stops at fences and bridges.
  - **Landing:** on its own region's ground it lands and strikes once for attack x growth factor x `AMBUSH_BITE` 2.5 if within 3.4 x size + 4 m (+ prey bulk x 1.5). Then it is a normal hunt, with water cooldown 16 s.
  - **Miss:** `AMBUSH_REST` 25 s before it tries again, and it floats 6-12 s.
- **Code:** `water_habitat.gd:30-35`; `lurk` `:164-167`; `_ambush_prey` `:172-176`; `_end_lunge` `:179-184`; `_step_lunge` `:189-241`; `_land` `:245-270`; `Predation.ambush` `predation.gd:272-293`.
- **Modes:** all.
- **Scenario:** dinotest `_check_ambush`: a Deinosuchus in a pond with a goat placed on the bank 10 m from it.
- **Metrics:** (1) Seconds from goat placement to the lunge. (2) Lunge duration. (3) Damage of the first strike (attack 70 x 2.5 = 175 HP: a goat (40 hp) dies). (4) Share of lunges that land.
- **Staging:** `dino_routine_test.gd:234-302`: "hungry for meat it goes to lie in wait", "it surges at the goat and lands", "the first strike comes as it lands", "with no part of it over the fence", "a starving lurker judges prey as a chase does". `--demo --lurk[=goat]` for pictures.

### 45. `carcass-meal`
- **What:** At a carcass a hunter takes kilograms: min(stomach x dt/full_in, hunger x stomach). `full_in` is `CARCASS_FULL_IN` 5 s at a dinosaur carcass and `STOCK_FULL_IN` 10 s at a goat or pig. At a park kill it is `MEAL_TIME` 50 s x (5/8 for a carcass), i.e. 31.25 s or 50 s. A fisher's fish balance goes down by the kg eaten. It eats until hunger ≤ 0.02 or the timer ends (8 s; MEAL_TIME at a park kill), and leaves when the meat is gone (≤ `Carcass.GONE`).
- **Code:** `dinosaur.gd:922-947`; EAT act `:3851-3871`; `Carcass.take` `carcass.gd:39-42`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_carcass_meal`: a raptor (hunger 0.8) at an Edmontosaurus carcass.
- **Metrics:** (1) kg eaten (= (0.8 − final hunger) x stomach, matching the kg removed from the carcass to 0.01). (2) Seconds to full. (3) Carcass kg before and after.
- **Staging:** `behavior_test.gd:275-293`.

### 46. `kill-rank`
- **What:** At a kill, each species' summed `clout` (attack x lerp(0.4,1,growth) x health) is compared within `KILL_REACH` 14 m. A species out-clouted by more than `KILL_EDGE` 1.2x gives way (YIELD). It draws off `KILL_BACK` 11 m, waits `KILL_WAIT` 24 s and shuns the kill for 30 s, then returns once the boss has left. A hunter with hunger > 0.92 never gives way. The boss roars.
- **Code:** `dinosaur.gd:3227-3311`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_kill_rank`: a raptor and a T. rex at an Edmontosaurus carcass. 4 raptors vs. 1 Allosaurus. A starving Allosaurus.
- **Metrics:** (1) Which species is in EAT after 2 s. (2) Seconds the yielding animal waits. (3) Distance it waits at (about 11 m). (4) Raptor-count threshold at which a pack holds off one Allosaurus (4 x 16 = 64 vs. 45 x 1.2 = 54: 4 hold it, 3 (48) do not).
- **Staging:** `behavior_test.gd:222-272`.

### 47. `egg-raid`
- **What:** A small hunter (stomach < `NEST_STOMACH` 60 kg, growth ≥ 0.5, no `_raid_rest`) raids another species' unguarded nest. It eats one egg every `EGG_TIME` 3 s at `EGG_KG` 4 kg (EAT timer 20 s). In a reserve: within `RAID_NEAR` 30 m when hunger > 0.25, or within `SENSE` 70 m when > 0.5, after live prey (`:2040-2041`). A thief struck by a parent keeps off nests for `RAID_SCARED` 480 s. A nest is guarded by a parent within `NEST_GUARD` 16 m; a hunter's nest by either parent within `NEST_WATCH` 45 m (`Wildlife.guarded` `wildlife.gd:1210-1254`).
- **Code:** `dinosaur.gd:3034-3047`, `_go_raid` `:3150-3173`, `_eat_eggs` `:3176-3191`.
- **Modes:** all (park nests exist since 2026-12-13).
- **Scenario:** BehaviorTest `_nests` and `_hunter_nest`: a 3-egg Edmontosaurus nest, a raptor at hunger 0.7.
- **Metrics:** (1) Eggs left after 30 s (< 3). (2) The raptor's hunger drop per egg (4 kg/stomach). (3) Whether a guarded nest is left alone (1/0). (4) `_raid_rest` after being driven off (480).
- **Staging:** `behavior_test.gd:482-566` (`_nest` helper `:482-487`).

### 48. `loose-hunter-guests`
- **What:** A loose carnivore (not a flyer that strayed) with hunger > 0.3 hunts the nearest guest within 40 m whose region it shares. Guests that are hidden, in an emergency, or within `Guard.SHIELD` 12 m of a security guard are not taken. A kill takes 0.35 off hunger.
- **Code:** `dinosaur.gd:1936-1937`, `_hunt_visitor` `:2457-2473`, `_valid_prey` `:2626-2656`, bite `:3984-3987`; `guard.gd:21`.
- **Modes:** park.
- **Scenario:** `--demo --breach` (escape and recapture). Or open a predator fence with guests nearby.
- **Metrics:** (1) Guests killed per loose carnivore before it is darted. (2) Seconds from loose to first kill. (3) Guests shielded by a guard (killed with a guard within 12 m: must be 0).
- **Staging:** `--securitytest` checks "a loose carnivore cannot take the guest beside a guard".

---

# F. Defense, fear and frights

### 49. `herb-threat-detect`
- **What:** On each decision a herbivore looks for a carnivore in HUNT within a radius:
  - **Park:** 16 m, or 25 m when "alert" (watchful temperament, in WATCH, or a guard).
  - **Reserve:** `Wildlife.ALERT` 36 m (+10 when alert), x `NIGHT_SIGHT` 0.6 in the dark, x `STARVING_NERVE` 0.6 when desperate. A hungry grown hunter on PATROL also counts, at `PROWL_SEEN` 0.6 of that.
  - A stalker is seen only at the `_notice` share (E34). The threat must share the region.
- **Code:** `_decide` `dinosaur.gd:1875-1878`; `_nearest_threat` `:2690-2717`; `WILD_*` / `PROWL_SEEN` `:3324-3331`; `ALERT` `wildlife.gd:117`.
- **Modes:** all.
- **Scenario:** An Edmontosaurus (EASYGOING) and a running Allosaurus in HUNT (not stalking) placed at 10, 14, 18, 22 and 30 m. Repeat watchful, in a reserve, and in a reserve at night.
- **Metrics:** (1) Max distance at which it reacts, per condition (park 16/25; reserve 36/46; night 21.6/27.6). (2) Seconds from the hunter entering range to the herbivore's state change (≤ 0.9 s, one think).
- **Staging:** `prey._nearest_threat(r)` directly (`behavior_test._stalking` `:166-174`). Live run for the reaction time.

### 50. `herb-flee`
- **What:** The flight target is straight away from the threat at 12, else 8, else 5 cells (x `WILD_FLEE` 1.5 in a reserve) within its region. Failing that, the best of 16 random cells within ±12 (score: distance from threat − 0.3 x distance from self). It runs (GO_RUN) at run x lerp(0.6,1,growth) x vigor, and FLEE ends when the route is done. A herbivore bitten while not fleeing or defending runs to a guard or flees.
- **Code:** `_flee_from` `dinosaur.gd:2737-2760`; FLEE act `:3933-3935`; `_move` GO_RUN `:4474-4478`; take_damage flight `:4225-4227`.
- **Modes:** all.
- **Scenario:** A herd of 4 Edmontosaurus in an open pen. Force-flee from a point 8 m east.
- **Metrics:** (1) Distance covered per flight (park about 24 m; reserve about 36 m). (2) Mean flight speed / run speed. (3) Seconds in FLEE. (4) Seconds from standing to 90% of run speed. Every dinosaur gait accelerates at gain = clamp(6.5 / (0.5 + girth), `QUICK_LEAST` 1, `QUICK_MOST` 5) m/s² and brakes at max(gain x `BRAKE` 1.6, 2) (gain itself at the top), so a big animal is slow off the mark (`dinosaur.gd:4450-4451, 4487-4489`; kernel `animals.zig:2481-2482`; swimming chase `water_habitat.gd:1111`). This applies to hunters (35) too.
- **Staging:** `d._flee_from(p)`. Run with BehaviorTest `_run`.

### 51. `herd-alarm`
- **What:** An animal that saw a threat directly (not via another alarm) and fled warns its own species within `ALARM_NEAR` 12 m, or `ALARM_WATCH` 28 m if it was alert (and an alert one calls out). Warned animals run to a guard or flee. Guards and animals in water, asleep, fleeing, rampaging or defending ignore it. A shot animal warns within 28 m; the owner seen by a wary herbivore gives a 12 m warning.
- **Code:** `_warn_herd` `dinosaur.gd:2723-2734`; `_decide` `:1888-1895`; shot `:4252-4259`.
- **Modes:** all.
- **Scenario:** 8 Edmontosaurus spaced 5 m apart in a line. A hunter in HUNT appears 14 m from the first, which is (a) idle, (b) on watch.
- **Metrics:** (1) Number of herd-mates in FLEE within 2 s (expect those within 12 m vs. 28 m). (2) Seconds from first sighting to the last flight.
- **Staging:** `BehaviorTest`. `behavior_test._frights` checks "gunfire sets the herd running" (at least 3 of 4).

### 52. `herd-defense`
- **What:** Grown members (growth > 0.7) of armed species (defense ≥ `STAND` 18: Triceratops 28, Stegosaurus 20, Ankylosaurus 34, Brachiosaurus 18) confront a hunter when it is after them or after one of their kind within `DEFEND_REACH` 24 m (or their own calf), if their health ≥ 0.35 and they are not in water.
  - In DEFEND (`DEFEND_TIME` 14 s) the defender stands between the hunter and its quarry (0.35 of the way from quarry to hunter). Beyond `DEFEND_CHARGE` 14 m, it faces the hunter if it is the one hunted.
  - It strikes when within 2.6 x size + 1.2 + foe bulk x 1.2 m, for `power()` x `DEFEND_HIT` 0.6 per second (power = max(defense, 0.6 x attack)). It roars every 3-5 s.
  - When the threat is not targeting the herd it just watches (WATCH 2 s).
- **Code:** `dinosaur.gd:2875-2879`; `guards` `:2894-2895`; `_confront` `:2898-2914`; `_defend` `:2917-2959`; `_decide` `:1880-1886`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_defense`: a Triceratops adult, a calf (0.3) and an Allosaurus at hunger 0.8 hunting the calf.
- **Metrics:** (1) Seconds until the adult enters DEFEND. (2) Damage per second to the hunter (28 x 0.6 = 16.8 HP/s). (3) Calf survival rate over 50 seeds. (4) Seconds until the hunter breaks off.
- **Staging:** `behavior_test.gd:195-219`.

### 53. `young-run-to-guard`
- **What:** The young or unarmed of an armed species run to the nearest grown guard of their kind within `SHELTER` 30 m, to a spot on its far side from the danger (girth + 3, 1.5 or 0 m). Already within 5 + girth m, they stand behind it and watch (WATCH 2 s). Without a guard they flee.
- **Code:** `_run_to_guard` `dinosaur.gd:2994-3022`; `SHELTER` `:2880`.
- **Modes:** all.
- **Scenario:** As F52, measuring the calf.
- **Metrics:** (1) Distance from the calf's goal to the adult (< 8 m, checked by the test). (2) Seconds to reach it. (3) Share of trials where the calf ends behind the adult relative to the hunter (dot product < 0).
- **Staging:** `behavior_test.gd:203-206`.

### 54. `hunter-driven-off`
- **What:** A hunter struck by a defender breaks off:
  - **Outmatched:** at the first blow if it is hunting and its max health < blow power x `FRAGILE` 16. It then rests `OUTMATCHED` 90 s.
  - **Nest thief:** it keeps off nests `RAID_SCARED` 480 s.
  - **Weakened:** once its health < `break_at()`, which goes from `BREAK_FED` 0.6 at hunger 0.5 to `BREAK_STARVING` 0.3 at hunger 0.95. It rests `DRIVEN_OFF` 25 s.
  Breaking off sets `_hunt_rest` and flees from the defender.
- **Code:** `dinosaur.gd:2882-2891`; `_driven_off` `:2968-2978`; `break_off` `:2982-2989`.
- **Modes:** all.
- **Scenario:** A Deinonychus (90 HP < 28 x 16) hunting a Triceratops calf beside an adult. An Allosaurus (260 HP) vs. a Triceratops (448 = 28 x 16; outmatched) vs. a Stegosaurus (320; not outmatched).
- **Metrics:** (1) Health at break-off by hunger (0.5 → 0.6; 0.95 → 0.3). (2) `_hunt_rest` set (25, 90 or 480). (3) Blows taken before break-off.
- **Staging:** `foe.take_damage(x, defender, Dinosaur.Blow.DEFENDER)` directly. `behavior_test._defense` checks "the hunter is driven off and the young lives" and "driven off, it leaves the herd alone for a while".

### 55. `mother-guards-brood`
- **What:** A grown female with `power()` > 0 and health ≥ 0.4, out of water, defends:
  - her young (growth < 0.6, within `DEFEND_REACH` 24 m) from a hunter of another species weighing no more than `MOTHER_TAKES` 2.5 x her weight; an armed herbivore's young are defended by the herd (F52) instead;
  - her nest from an egg thief within the nest watch + 8 m (`NEST_GUARD` 16 m; a hunter's nest `NEST_WATCH` 45 m).
  A carnivore sire also guards his nest. The check runs on every 2nd think.
- **Code:** `dinosaur.gd:3034-3047`; `power` `:3056-3057`; `_guard_brood` `:3065-3101`; `_decide` `:1869-1870`; `Wildlife.nest_watch` and `guarded` (`wildlife.gd:1210-1254`).
- **Modes:** all.
- **Scenario:** BehaviorTest `_mothers`: an Allosaurus mother, her young (0.3) and a raptor at hunger 0.8 hunting it. Then a T. rex instead (7500 kg > 2.5 x 1800: she does not face it).
- **Metrics:** (1) Young survival rate (raptor) over 50 seeds. (2) Whether she defends against the T. rex (0). (3) Seconds until the raptor's `_hunt_rest` > 0.
- **Staging:** `behavior_test.gd:454-479`, `_hunter_nest` `:528-566`.

### 56. `young-hunter-hides`
- **What:** A young carnivore (growth < 0.6, with a mother) that is being hunted runs to its mother if she is within `SHELTER` 30 m in its region, to a point girth + 1.5 m past her on the far side. Otherwise it flees. The check runs on odd thinks.
- **Code:** `_hide_from_hunter` `dinosaur.gd:3105-3123`; `_decide` `:1871-1872`.
- **Modes:** all.
- **Scenario:** A young Allosaurus (0.3), its mother 20 m off, a T. rex hunting the young.
- **Metrics:** (1) Seconds to reach the mother. (2) Final distance to the mother (≈ girth + 1.5).
- **Staging:** As F55.

### 57. `keep-clear-of-hunters`
- **What:** On every 4th think, a non-guard, non-loose animal in IDLE, WANDER, WATCH or INVESTIGATE steps away (7 cells, else 4, turning up to ±0.8 rad, as WANDER) from an awake grown carnivore of another species on dry land within `WARY` 7 m + both girths. In a reserve a herbivore uses 14 m. A carnivore steps aside only for a carnivore of at least 2x its rated health. Sleeping, dozing, basking and swimming carnivores are ignored. Desperate herbivores do not step aside.
- **Code:** `dinosaur.gd:3324-3331`; `_around` `:3340-3350`; `_keep_clear` `:3485-3518`; `step_off` `:3591-3608`; `_decide` `:1938`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_keep_clear`: an Allosaurus IDLE and an Edmontosaurus 2 cells away. Then the Allosaurus in DOZE. A Triceratops beside it.
- **Metrics:** (1) Probability of stepping away within 4 thinks (1 for IDLE, 0 for DOZE or for the armed adult). (2) Distance moved (8-14 m). (3) Reserve vs. park trigger distance.
- **Staging:** `behavior_test.gd:380-399`. Set `_think_n = 0`.

### 58. `thunder-fright`
- **What:** Each lightning flash (storm > 0.55; every 5-11 s x 0.6 if severe or x1.6 otherwise) calls `thunder()` on every dinosaur that is not asleep or dead:
  - A carnivore with bulk ≥ 1 in IDLE, WATCH, PATROL or INVESTIGATE roars with p 0.3.
  - A non-guard herbivore bolts with p `THUNDER_BOLT` 0.25, from a random point 10 m away, and warns its herd within 12 m.
  - `startle` refuses in SLEEP, FLEE, RAMPAGE, FIGHT, HUNT, DEFEND and the water states.
- **Code:** `events.gd:146-151`, `_lightning` `:200-203`; `dinosaur.gd:3613-3638`.
- **Modes:** all (weather runs everywhere; `park_events` gates only illness and breakdowns).
- **Scenario:** BehaviorTest `_frights`: 4 Edmontosaurus, 40 calls of `thunder()` each.
- **Metrics:** (1) Bolts out of 160 (expect about 40, including herd warnings). (2) Roars per flash per grown T. rex (0.3). (3) Flashes per minute in a severe vs. ordinary storm.
- **Staging:** `behavior_test.gd:402-423`. `Game.events.force_storm(60, 0.9)` for live storms.

### 59. `gunfire-fright`
- **What:** A gunshot from the owner's rifle is heard within `Rifle.HEARD` 140 m by dinosaurs (and within 98 m by livestock). A bullet's strike scares within `STRIKE_SCARE` 25 m, and the helicopter gun within `GUN_SCARE` 45 m. A herbivore not fleeing or defending startles (F50) and warns within 12 m. A shot animal flees from the shooter (or the helicopter) and warns within 28 m.
- **Code:** `Animals.gunfire` `animals.gd:469-479`; `heard_shot` `dinosaur.gd:4307-4317`; `shot` `:4235-4259`; `rifle.gd:67-69` (`_heard` `:549-550`, strike `:635`); `helicopter.gd:46, 701`.
- **Modes:** rifle: reserve, mission. Helicopter gun: park.
- **Scenario:** A herd of 6 Edmontosaurus. Fire `Animals.gunfire(p, 98, 140)` at 50, 120 and 160 m.
- **Metrics:** (1) Animals in FLEE within 1 s per distance (all, all, none). (2) Total flight distance.
- **Staging:** Call `Animals.gunfire` directly. `--reserve --speed=4 --rifletest`.

### 60. `hunter-comes-to-shot`
- **What:** A grown (≥ 0.4) carnivore with hunger > 0.3 that hears a shot within `CARNIVORE_HEARS` 70 m, and is not already hunting, fighting or in ambush, starts an owner hunt (with the reserve's menace roar, N134) if the owner is valid prey.
- **Code:** `dinosaur.gd:4307-4314`; `rifle.gd:68`.
- **Modes:** reserve, mission.
- **Scenario:** The owner on foot 50 m and 90 m from an Allosaurus at hunger 0.4. Fire.
- **Metrics:** (1) Whether it hunts (1 at 50 m, 0 at 90 m). (2) Seconds until it reaches biting range.
- **Staging:** `--reserve --stock --rifle` puts an Edmontosaurus DIST cells off. Place a carnivore by hand. `rifle_test.gd`.

### 61. `shot-reaction`
- **What:** A bullet hit:
  - **Stagger:** jolts the model and makes it stumble for `STAGGER` 0.5 to `STAGGER_MAX` 1.2 s (k = clamp(0.35 + 3 x share)), slowed up to `STAGGER_SLOW` 85% (`animals.zig:2508`).
  - **Leg:** a leg hit adds `LAME_HIT` 0.5 lame (max 0.9; heals 0.5 a day).
  - **Voice:** a grown carnivore roars; others cry out and bolt.
  - **Charge:** a wounded grown carnivore within `WOUNDED_CHARGE` 100 m of the shooter charges him.
  - **Blood:** it bleeds a trail (`Tracks.wound`).
  - **Flyer:** a flyer hit in the air falls (K108).
  - **One shot:** `Rifle.one_shot` kills a Deinonychus or anything ≤ 75 kg on a body, chest, neck or head hit.
- **Code:** `dinosaur.gd:4235-4304`; `rifle.gd:52-61` (damage shares by zone and `TOUGH` weight scaling); survival.md "Shot animals react".
- **Modes:** reserve, mission (the helicopter gun in a park has no shooter: no charge or stagger side).
- **Scenario:** `d.shot(amount, "test", shooter_pos, leg)` on a grown Allosaurus at 60 m with amount = 10% of max health, leg true.
- **Metrics:** (1) Stagger duration. (2) Speed for the next 2 s / normal. (3) `lame` after the hit and after 1 day. (4) Whether it charges (yes at 60 m, no at 120 m).
- **Staging:** `rifle_test.gd` `_damage_rules` (`:374-429`) and `_flyer_falls` (`:431-454`).

---

# G. Routine and social life (`DinoRoutine`)

When nothing urgent is due, an idle animal calls `DinoRoutine.choose()` (`dino_routine.gd:96-159`) from `_decide` (`dinosaur.gd:1940-1957`). In a park, an idle animal first rolls `water_chance` for a swim or wade. The order inside `choose`:
1. Reserve night: bed down.
2. Rest when fatigue is over the threshold.
3. Play (young).
4. Social: drink with a companion, spar, greet, watch an adult, follow.
5. Sentinel.
6. Wallow.
7. Bask.
8. Come to the crowd.
9. Idle watch.
10. Roam.

### 62. `temperament`
- **What:** Each animal's temperament (SOCIABLE, WATCHFUL, CURIOUS or EASYGOING), its `clock_offset` (±0.045 day) and its first `social_cooldown` (2-9 s) are drawn from an RNG seeded with `"<species>/<number>".hash()`. They are deterministic per animal.
- **Code:** `dino_routine.gd:5-6, 55-62`.
- **Modes:** all.
- **Scenario:** No simulation: construct routines for species x numbers 1..1000.
- **Metrics:** (1) Exact temperament per (species, number): must match 1:1 if the hash is kept. (2) Distribution (about 25% each).
- **Staging:** `DinoRoutine.new(d)` needs a `Dinosaur` with `species` and `number`. dinotest checks "hatchlings have distinct temperaments" and "old saves receive a repeatable profile".

### 63. `fatigue-doze`
- **What:** Fatigue rises by dt x (1 + speed/walk)/DAY_LENGTH and falls by dt/85 while dozing, sleeping or basking. The rest threshold is 0.24 at midday (0.36-0.62), at dusk (> 0.89, herbivores) and in storms, and 0.84 otherwise. Resting means going to the bed (TO_REST), then DOZE for 14-24 s (40-70 s at a reserve night), x1.5 if EASYGOING. A herbivore that is eating alarms a dozing neighbor (dinotest).
- **Code:** `dino_routine.gd:81-88` (tick), `:107-116` (choose), `:492-528` (`_seek_bed`), `:566-570` (`_bed_down`).
- **Modes:** all.
- **Scenario:** One Edmontosaurus over 2 game days in a quiet pen.
- **Metrics:** (1) DOZE bouts per day and their mean length. (2) Share of DOZE time at midday vs. otherwise. (3) Mean fatigue.
- **Staging:** dinotest "midday nap without tranquilization" and "rest and memories survive loading".

### 64. `herd-beds-together`
- **What:** The bed is chosen among the current cell, 18 random cells within ±9, and cells next to kin beds (social species, or same band in a reserve) within 24 cells. Score = tree fraction within 2 cells + rand x 0.12 + `HERD_BED` 0.35 if within 1-4 cells of a kin bed (+0.6 by water for swimmers).
- **Code:** `dino_routine.gd:492-555`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_together`: two Edmontosaurus, one with a bed set. Call `_seek_bed` 10 times for the other.
- **Metrics:** (1) Times out of 10 the bed lands within 4 cells of the other (test expects at least 7). (2) Mean bed spacing in a herd of 6.
- **Staging:** `behavior_test.gd:597-609`.

### 65. `reserve-night-sleep`
- **What:** In a reserve's dark (`Game.dark()`), day species (not ECO `night`) bed down with `_seek_bed(true)` (DOZE 40-70 s, repeated) and burn hunger at half (A1). They leave the bed only for hunger > `NIGHT_APPETITE` 0.75, thirst > `NIGHT_THIRST` 0.8, or a threat (seen at `NIGHT_SIGHT` 0.6 of the distance).
- **Code:** `dinosaur.gd:1833-1838`, `:1924-1927`; `dino_routine.gd:100-105`; reserve.md "real nights" (`NIGHT_LENGTH` 240 s).
- **Modes:** reserve, mission (rule `nights`).
- **Scenario:** A reserve herd of 6 Edmontosaurus from dusk to dawn.
- **Metrics:** (1) Share of night time in DOZE or TO_REST. (2) Hunger gained over the night. (3) Night wake-ups per animal.
- **Staging:** `--reserve --night[=F]`.

### 66. `nocturnal-day-rest`
- **What:** The night species (Deinonychus and Deinosuchus, ECO `night`) treat 0.3-0.75 of the day as their "midday" rest window and have no dusk rest. They go about at night as by day. A nocturnal hunter sees the owner at night from reach / `Player.NIGHT_SEEN` (N134).
- **Code:** `dino_routine.gd:106-110`; `Wildlife.nocturnal` `wildlife.gd:1352-1364` area; ECO `:43-59`.
- **Modes:** reserve, mission.
- **Scenario:** A reserve Deinonychus pack over 1 day.
- **Metrics:** (1) Share of DOZE between day_time 0.3 and 0.75 vs. at night. (2) Kills by hour of day.
- **Staging:** Live reserve run. Log state and day_time.

### 67. `greet`
- **What:** A social roll (herd species 0.58, carnivore 0.09, others 0.28, +0.24 if SOCIABLE) with a companion at greeting distance (0.8 x spacing to spacing + 3 m; spacing = 2 + both bulks). Both enter GREET for 4 s. The partner calls back after 1.7 s. Cooldown is 18-30 s (SOCIABLE) or 30-48 s. The partner must be idle-like, off cooldown and have needs ≤ 0.5.
- **Code:** `dino_routine.gd:122-140`, `_greet` `:638-647`, `_begin_greeting` `:650-655`, `_near_companion` `:611-614`.
- **Modes:** all.
- **Scenario:** Two Edmontosaurus 4 m apart, cooldowns 0.
- **Metrics:** (1) Greetings per animal per game day in a herd of 4. (2) Reply delay (1.7 s). (3) Cooldown after greeting.
- **Staging:** dinotest "within greeting distance", "pair accepts greeting", "no answer from a sedated partner", "second greeting".

### 68. `follow-companion`
- **What:** The companion is the same species (same band in a reserve), available, within 40 m and in its region. Score = distance, −40 for its mother, −30 if young following an adult, −6 if familiar. It walks to its own side of the companion at the spacing distance (trying 0, ±60° and 180°) in FOLLOW for 20 s. Young (growth < 0.6) always try social. Transport (being carried) cancels following.
- **Code:** `_companion` `dino_routine.gd:573-597`; `_follow` `:617-635`.
- **Modes:** all.
- **Scenario:** A herd of 5 Edmontosaurus, 1 day.
- **Metrics:** (1) Mean nearest-neighbor distance. (2) Share of time in FOLLOW. (3) Mean distance of a calf to its mother.
- **Staging:** dinotest "transport cancels following".

### 69. `sentinel-and-watch`
- **What:** If herd-mates within `WATCH_REACH` 25 m are eating, drinking, dozing or wallowing and none is watching, a herbivore keeps watch (WATCH 8-14 s, `on_watch`). A sentinel sees threats at the alert distance (F49) and stalkers at x1.6, and warns within 28 m. Idle watching: p 0.52 (WATCHFUL) or 0.2 for 4-9 s. Young watch a nearby adult for 3-7 s. A guard confronted with a threat watches for 2 s.
- **Code:** `_unwatched` `dino_routine.gd:162-176`; `choose` `:145-148`, `:156-158`, `:137-140`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_sentinel`: 3 Edmontosaurus, two set to EAT.
- **Metrics:** (1) Whether the third chooses WATCH with `on_watch` (1). (2) Fraction of herd time with at least one sentinel while others eat (herd of 6, 1 day).
- **Staging:** `behavior_test.gd:365-377`.

### 70. `spar`
- **What:** Two grown (≥ 0.9) armed (defense ≥ 18) herbivores with health ≥ 0.7, hunger ≤ 0.6, idle-like and off cooldown spar with p `SPAR_CHANCE` 0.3 on meeting. In a reserve only male pairs spar.
  - The bout lasts 11-16 s, in 4.5 s cycles (1.5 s apart, 3 s pressed together). They are "locked" when the gap < 0.68 x spacing.
  - The winner is decided by the lower number: build x health x randf(0.7,1.3) each. The winner gets wins + 1 and ease 1, watches 3 s and roars. The loser steps away.
  - Nobody is hurt. Cooldown is 60-100 s.
- **Code:** `dino_routine.gd:190-258`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_sparring`: two Triceratops 4 cells apart.
- **Metrics:** (1) Bout length. (2) Time locked. (3) Health change (0). (4) Win share for build 1.08 vs. 0.92 over 100 seeds.
- **Staging:** `behavior_test.gd:296-318`.

### 71. `young-play`
- **What:** Young (0.25 < growth < 0.6) with hunger and thirst < 0.6, not in a storm, play with p `PLAY_CHANCE` 0.3. The playmate is the nearest same-species young within 25 m. They play 10-16 s: the lead dashes to a random cell 3-7 cells off; the chaser catches within 2 + both bulks m and they swap. Play ends at needs > 0.7. Ease +0.5. Cooldown 35-60 s.
- **Code:** `dino_routine.gd:118-120`, `_play` `:265-284`, `_begin_play` `:318-325`, `_play_step` `:328-367`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_play`: two Edmontosaurus at growth 0.4.
- **Metrics:** (1) Lead swaps in 16 s (at least 1). (2) Max speed (> 0.66 x walk). (3) Play bouts per young per day.
- **Staging:** `behavior_test.gd:321-336`.

### 72. `young-practice-hunt`
- **What:** A young carnivore (0.25-0.6) with livestock within `PRACTICE_REACH` 25 m "plays" by running at it for 8-12 s. Within 2.5 + bulk m it scares that livestock within 12 m and stops (ease +0.5). It never bites.
- **Code:** `dino_routine.gd:289-315`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_practice`: a young Allosaurus (0.4) and a goat 8 cells off.
- **Metrics:** (1) Goat alive (1). (2) Goat `_scare_t` > 0 (1). (3) Seconds to reach the goat.
- **Staging:** `behavior_test.gd:584-594`.

### 73. `mud-dust-bath`
- **What:** With p `WALLOW_CHANCE` 0.06 per routine choice (not in a storm, growth ≥ 0.3, not a swimmer):
  - **Mud:** a herbivore with bulk 1-2 walks to the nearest drinking shore within 18 cells for a mud wallow (WALLOW 10-18 s, lying down if bulk < 2).
  - **Dust:** anything else, or with no shore, takes a dust bath where it stands (6-10 s), unless bulk ≥ 2 or it stands on a path, road or track.
  Ease rises by dt/8 while wallowing.
- **Code:** `dino_routine.gd:376-412`; act `:718-792`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_baths`: a Triceratops near a pond, a raptor in the open.
- **Metrics:** (1) Bath type chosen (mud / dust). (2) Duration. (3) Wallows per animal per day.
- **Staging:** `behavior_test.gd:339-362`.

### 74. `come-to-crowd`
- **What:** With p `CROWD_CHANCE` 0.12 (x2 for CURIOUS or SOCIABLE, never WATCHFUL) an animal in its exhibit walks toward the nearest guest within `CROWD_SEEN` 30 m, as far as its own ground goes. There it watches the guest for 7-13 s. A carnivore does this only with hunger ≥ 0.3. Never in a reserve and never when loose.
- **Code:** `dino_routine.gd:153-155`, `_go_crowd` `:446-483`, `_look_at_crowd` `:486-489`.
- **Modes:** park.
- **Scenario:** BehaviorTest `_crowd`: a CURIOUS Edmontosaurus and a frozen guest 3 cells outside the pen fence.
- **Metrics:** (1) Whether it reaches the fence and WATCHes (1). (2) Its final cell is within 2 of the fence (x ≤ x0 + 2). (3) Watch duration. (4) Crowd visits per animal per day with guests present.
- **Staging:** `behavior_test.gd:426-451`.

### 75. `roam`
- **What:** Idle roaming:
  - **Park:** a random cell within ±12 (CURIOUS or carnivore) or ±7 in its region (10 tries).
  - **Carnivores:** return to their patrol post when more than 6 cells away.
  - **Shore species:** head to the nearest shore cell at least 3 away with p 0.72.
  - **Reserve:** go to `Wildlife.roam_goal` (herd or territory, I89/I90).
  - **Failure:** WATCH 4 s.
- **Code:** `_roam` `dino_routine.gd:671-715`.
- **Modes:** all.
- **Scenario:** One Edmontosaurus and one Allosaurus in a 26 x 26 pen, 1 day.
- **Metrics:** (1) Distance walked per day. (2) Mean roam leg length. (3) Area covered (cells visited). (4) Share of time within 6 cells of the patrol post (carnivore).
- **Staging:** Live tick.

### 76. `dusk-chorus`
- **What:** A grown (> 0.6) carnivore in IDLE, WATCH, PATROL, INVESTIGATE or WANDER, between day_time 0.86 and 0.96, calls once a day with p `CHORUS_CHANCE` 0.12 per decision. Others of its species within `CHORUS_REACH` 220 m answer 1.5-5 s later, once a day each.
- **Code:** `dinosaur.gd:3197-3214`; answer `:1347-1350`.
- **Modes:** all.
- **Scenario:** BehaviorTest `_chorus`: two Allosaurus at day_time 0.9.
- **Metrics:** (1) Calls per carnivore per day (expect 1 or less). (2) Answer delay. (3) Answer rate within 220 m (1) and beyond (0).
- **Staging:** `behavior_test.gd:569-581`.

### 77. `gaze`
- **What:** Animals near the camera look at things. Every 2.5-6.5 s a hash (no RNG) picks either nothing (1 in 4) or the likeliest interest: a helicopter in the air within `GAZE_HELI` 110 m, the owner on foot within `GAZE_GUEST` 28 m, a moving vehicle within `GAZE_VEHICLE` 45 m, else the nearest guest within 28 m. The head tips up to `GAZE_UP` 0.55 and down to `GAZE_DOWN` 0.4 rad.
- **Code:** `dinosaur.gd:4383-4447`.
- **Modes:** all (drawing only, only animals near the camera).
- **Scenario:** One Edmontosaurus with a guest at 20 m and a moving jeep at 40 m, the camera near.
- **Metrics:** (1) Share of time the gaze is on the jeep vs. the guest vs. none (about 0.75 / 0 / 0.25 by the hash). (2) Mean gaze hold.
- **Staging:** Needs the pose path (not headless `--nodraw`). Low priority.

---

# H. Breeding, nests and young

Breeding runs once per game-second. In a park it is `Wildlife._park_tick` (`wildlife.gd:375-380`). In a reserve it is `sim_tick` (`:352-371`), together with bands, anchors and nests. Each female's clock is `Breeding.clock` (`breeding.gd:26-31`) and the clutch is `Breeding.brood` (`:36-37`).

### 78. `park-breeding-gate`
- **What:** A park female lays only if `breeding_block` returns "". The blocks, in order:
  1. not spayed;
  2. grown;
  3. in an exhibit;
  4. age ≤ 0.9 x lifespan;
  5. hunger ≤ `GRAZER_BREED` 0.7 (herbivore), `HUNTER_BREED` 0.65 (hunter under 1000 kg) or `BIG_HUNTER_BREED` 0.85, and thirst ≤ 0.7;
  6. health ≥ 0.5;
  7. comfort ≥ `BREED_COMFORT` 0.35;
  8. she is the leading female in packs (I93);
  9. a grown, unbeaten, unsterile male of her group within `MATE_REACH` 45 m (`MATE_REACH_HUNTER` 250 m for hunters);
  10. the island not full;
  11. `pen_room` > 0, where pen_room = floor((region cells + swim area − cells used) / species space).
- **Code:** `breeding_block` `wildlife.gd:948-987`; `BREED_COMFORT` `:994`; `_sire` `:918-927`; `pen_room` `:1057-1061`; `in_pen` / `group_of` / `_count_pens` `:1001-1035`; `_breed` `:1117-1140`.
- **Modes:** park.
- **Scenario:** The demo's Edmontosaurus herd. Vary one gate at a time (spay, comfort 0.3, hunger 0.75, remove the males, shrink the pen).
- **Metrics:** (1) The block string for each variant (exact). (2) Eggs laid in 10 days with no block. (3) Clutches per female per `breed` days (expect 1 per 5 days for Edmontosaurus).
- **Staging:** `breed_test.gd` `_breeding` (`:414-502`, helper `_ready_to_lay` `:403-412`): "Spayed", "Too unhappy to breed", "Lays only in an exhibit", "she laid a nest and the spayed one did not". `--demo --speed=4 --breedtest`.

### 79. `reserve-breeding-gate`
- **What:** The same gates as H78 without the exhibit, comfort and pen-room gates, plus:
  - a hunter species with at least `HUNTERS_FEW` 6 alive and young or eggs on the island lays only while `prey_days()` ≥ `PREY_DAYS` 300. prey_days = kg of takeable herbivores and livestock / hunters' daily food, refreshed every `PREY_EVERY` 20 s;
  - the island's `CEILING` 1500 (dinosaurs + eggs + goats and pigs) caps the clutch via `room()`.
- **Code:** `wildlife.gd:65, 112-116, 979-983, 1071-1114`, `room` / `full` `:414-420`.
- **Modes:** reserve, mission.
- **Scenario:** A stocked reserve (`stock_island`) over 20 days.
- **Metrics:** (1) Daily count of each block reason by species (the `BLOCKS` line from `--reserverun`). (2) `prey_days` per day (the `RESERVE` line prints `prey=`). (3) Eggs per day.
- **Staging:** `--reserve --stock --speed=8 --reserverun=DAYS` prints `BLOCKS day=N sp:reason=count` (`main.gd:2712-2724`).

### 80. `lay-clutch`
- **What:** `breed_t` advances by days x pace. When it reaches ECO `breed` days (4-9) she lays (`hold`: due while asleep or in water, she waits). The clutch is randi(ECO `clutch`) capped by room (park: also by pen room). The nest records her number, the sire, the band and both parents' genes. Incubation is ECO `incubate` days (1.5-2).
- **Code:** `Wildlife._breed` `wildlife.gd:1117-1140`; ECO `:43-59`; `Breeding` `breeding.gd:26-37`.
- **Modes:** all.
- **Scenario:** One grown Edmontosaurus female and male in a big pen, fed, comfort high. 15 days.
- **Metrics:** (1) Days between clutches (5.0). (2) Clutch size distribution (2-4 uniform). (3) Sire recorded = the male with most wins.
- **Staging:** Set `f.breed_t` near due to speed things up (`breed_test._ready_to_lay`).

### 81. `nest-hatch`
- **What:** A nest's `left` days count down. On hatch:
  - each egg becomes a growth-0 hatchling (`spawn_dino` with the park genome via `hatch_genome`), random sex (p 0.5), mother and sire set, traits inherited, the band kept if it is still that species', hunger 0.3;
  - a nest on unwalkable ground moves to the nearest walkable cell within 12; if there is none it is lost to the water;
  - a park nest outside any exhibit goes to the hatchery (`research.hatchlings`).
  Eggs can be eaten (E47), moved or sold.
- **Code:** `_tick_nests` `wildlife.gd:1143-1182`; `inherit` `:193-199`; `hatch_genome` `:185-188`.
- **Modes:** all.
- **Scenario:** A hand-made nest of 3 eggs, left 0.1 day.
- **Metrics:** (1) Hatchlings out (3). (2) Male share over 200 eggs (0.5). (3) Hatchling growth 0 and hunger 0.3. (4) Survival of hatchlings to growth 1 in a park pen with mother (count).
- **Staging:** `behavior_test._nest` (`:482-487`) builds a nest dictionary. `breed_test._nests_and_list`.

### 82. `mother-tends-nest`
- **What:** In a reserve, a grown parent of a hunter's nest with hunger ≤ `TEND_HUNGER` 0.7 (not desperate) returns to the nest (PATROL, `_prowl_t` 20) when it is not within `NEST_GUARD` 16 m and the nest is unguarded by the other parent. A mother's roam centers on her nest (reach 4 cells) while it lies (I89).
- **Code:** `_tend_nest` `dinosaur.gd:3132-3146`; `roam_goal` `wildlife.gd:648-654`.
- **Modes:** reserve, mission.
- **Scenario:** BehaviorTest `_hunter_nest` reserve part: an Allosaurus mother at hunger 0.3, 30 cells from her nest.
- **Metrics:** (1) Whether she goes (1). (2) Share of incubation time with at least one parent within 16 m. (3) Eggs lost to raiders per nest.
- **Staging:** `behavior_test.gd:555-565` (sets `Game.reserve = true` temporarily).

### 83. `young-fed-by-mother`
- **What:** In a reserve, a young carnivore (growth < 0.5) within `FED_REACH` 50 m of its living mother has its hunger capped at max(mother's hunger, 0.45).
- **Code:** `dinosaur.gd:1550-1556`; `wildlife.gd:118`.
- **Modes:** reserve, mission.
- **Scenario:** A young Allosaurus (0.3) at hunger 0.9 placed 30 m and 80 m from its mother (hunger 0.2).
- **Metrics:** (1) Young's hunger after 1 s (0.45 at 30 m; 0.9 at 80 m). (2) Starvation deaths of young in a 40-day run.
- **Staging:** Set `young.mother = mom.number`.

### 84. `traits-inheritance`
- **What:** Founders get build randf 0.92-1.08, pace 0.94-1.06 and life_factor 0.85-1.15. A hatchling gets each trait as the parents' mean + N(0, `MUTATION` 0.03), clamped. Build² scales food and max health. Pace scales run speed. life_factor scales lifespan.
- **Code:** `dinosaur.gd:326-328`; `inherit` `wildlife.gd:193-199`; uses in `_fill_row` `dinosaur.gd:359`, `food_per_day` `:686-687`, `max_health` `:724-725`.
- **Modes:** all.
- **Scenario:** 1000 hatchlings from parents with build 1.06 and 0.94.
- **Metrics:** (1) Mean (1.00) and std (about 0.03) of hatchling build. (2) The same for pace and life_factor.
- **Staging:** Call `Game.wildlife.inherit(d, genes)` directly. Seed `Wildlife.rng`. reserve_test checks "it has its parents' build".

### 85. `spay-neuter`
- **What:** The player asks for a spay (`spay_wanted`). A ranger jeep comes and takes `SPAY_TIME` 10 s. Then `sterile` is true, `breed_t` is 0, and the animal never lays or sires.
- **Code:** `vehicle.gd:24`, job at `:1083`; `spay` `dinosaur.gd:1761-1764`; jobs `staff.gd:1003-1006`.
- **Modes:** park (rule `staff`).
- **Scenario:** Demo park with rangers. Request a spay on a female.
- **Metrics:** (1) Seconds from request to sterile. (2) Clutches after spay (0).
- **Staging:** `breed_test._selling` / `_ask_ranger` (`:522-538`): "a ranger spayed the animal asked for".

---

# I. Reserve herds, territory and rivals

### 86. `reserve-release-stocking`
- **What:** `stock_island` lets out herds from a fixed plan: Edmontosaurus 12 + 10, Triceratops 8 + 6, Stegosaurus 6, Brachiosaurus 6, Ankylosaurus 5, Thescelosaurus 12 + 10, Deinonychus 5, Quetzalcoatlus 4, Allosaurus 3, T. rex 2, Spinosaurus 2, Deinosuchus 3. Each group is near an open spot, with males at k = 0 and every 3rd. Two goat herds of `STOCK_GOATS` 10 and two pig herds of `STOCK_PIGS` 8 follow. A released animal has age in [grow, max(grow + 1, 0.25 x life)], `breed_t` in [0, 0.7 x breed] and hunger in [0, 0.1].
- **Code:** `stock_island` `wildlife.gd:246-284`; `release` `:217-237`; `wildlife.gd:121-122`.
- **Modes:** reserve, mission (`--reserve --stock`).
- **Scenario:** `--reserve --stock` on island seed 7, rng seeds 1-4.
- **Metrics:** (1) Count per species on day 0 (exact plan). (2) Mean founder age as a share of life. (3) Male share per species.
- **Staging:** `--reserve --stock`. `reserve_test` "goats are released grown, male and female in turn".

### 87. `reserve-band-join`
- **What:** Once a second, every animal with no band joins the nearest same-species band with room within `JOIN_REACH` 60 m of its center, in the same region. Room means adults < ECO `herd` and, for a male, males < ECO `males`; the young always fit. Otherwise it founds a band (anchor = its cell, or free ground for an exile). A band with fewer than min(3, herd) adults merges into a neighbor within 60 m if numbers allow. A lone male hunter may join a female-only group even when it is full.
- **Code:** `_band` `wildlife.gd:424-454`; `_room` `:468-474`; `_place` `:478-500`; `_tidy` `:505-554`.
- **Modes:** reserve, mission.
- **Scenario:** 6 Edmontosaurus released together. 2 groups of 2 Triceratops 40 m apart.
- **Metrics:** (1) Bands after 5 s (1 for 6 Edmontosaurus, per reserve_test "six released together are one herd"). (2) Whether the Triceratops groups merge (yes: < 3 adults each, within 60 m). (3) Number of bands per species on day 10.
- **Staging:** `reserve_test.gd`. The `RESERVE` line prints `herds=` (band count).

### 88. `reserve-herd-part`
- **What:** A non-territorial herd with more adults than ECO `herd` splits in two along the line from its center to its furthest member (`Herds.part_way`). The half furthest out (sorted by projection, ties by number) leaves with their young. Their new anchor is fresh ground near center + axis x 40 m (move_t 90-150 s). A territorial group over its limit sends its youngest grown (never its only male) away (`leave`).
- **Code:** `_part` `wildlife.gd:559-595`; `herds.gd:14-32`; `_tidy` `:510-530`.
- **Modes:** reserve, mission.
- **Scenario:** 16 Edmontosaurus (herd max 14) in one band.
- **Metrics:** (1) Bands after 2 s (2). (2) Sizes (8 + 8). (3) Distance between the new anchors after 120 s.
- **Staging:** reserve_test "a herd over its size parts in two".

### 89. `reserve-young-follow`
- **What:** In a reserve, roaming is centered on:
  - the mother, reach 3 cells, for young (< 0.6) with a living mother;
  - the nest, reach 4, for a mother or hunter sire with a nest;
  - otherwise the band anchor, reach 0.6 x ECO range (territorial) or ECO spread.
- **Code:** `roam_goal` `wildlife.gd:634-678`; used by `DinoRoutine._roam` `dino_routine.gd:675-683`.
- **Modes:** reserve, mission.
- **Scenario:** A reserve Edmontosaurus mother with 3 hatchlings, 1 day.
- **Metrics:** (1) Mean hatchling distance to mother (expect a few cells). (2) Mean adult distance to band anchor.
- **Staging:** reserve_test "hatchlings are small and in their mother's herd".

### 90. `reserve-range-anchor`
- **What:**
  - **Herbivore anchor:** moves every 90-150 s, or sooner if its pasture < 0.3, mean hunger > 0.45 and under 60 s are left. It goes to the best of 8 cells within 30 (bare) or 12 cells, by score = pasture x 8 + rand x 2 − 5 if there is no water within 38 cells − 3 per other herbivore anchor within 10.
  - **Territorial anchor:** a hunter band moves its anchor toward the nearest food (`_nearest_food`) when its mean hunger > 0.8, at most every 120 s.
  - **Range:** hunters roam 0.6 x ECO range (Allosaurus 28 → 16 cells).
- **Code:** `_move_anchors` `wildlife.gd:733-781`; `roam_goal` reach `:675`; ECO range `:43-59`.
- **Modes:** reserve, mission.
- **Scenario:** One Edmontosaurus band on a patch grazed to 0.2 with good pasture 25 cells away.
- **Metrics:** (1) Seconds until the anchor moves. (2) Pasture at the new anchor. (3) Anchor moves per band per day.
- **Staging:** Read `Game.wildlife.bands[id]["anchor"]`.

### 91. `reserve-rival-fight`
- **What:** Every 2 s, fit grown males of a carnivore species (health > 0.6, hunger < 0.8, not beaten, fight cooldown done, idle-like) in the same region within `CHALLENGE` 45 m quarrel if:
  - they are packmates, the pack has females, and p 0.02 succeeds; or
  - exactly one of the two has females in its band; or
  - one stands within 0.7 x range of the other's anchor.
  The fight:
  - Lasts up to `FIGHT_TIME` 30 s. Each deals attack x `FIGHT_HIT` 0.12 x edge per second within 3 x size + 1.2 + foe bulk x 1.2 m. Edge = randf(0.75,1.25) x lerp(0.8,1,health) x (1 + 0.05 x min(wins,4)) x life_factor.
  - A fighter gives way at health < 0.3, at health < foe's − 0.22, or when time is up and it is not ahead.
  - The loser is `beaten` `BEATEN_DAYS` 2 and flees. The winner gets wins + 1 and a roar, and takes the loser's females if it had none; otherwise the loser's band moves off. The cooldown is 60 s.
- **Code:** `_fit` `wildlife.gd:841-845`; `_rivals` `:850-869`; `_quarrel` `:872-883`; `settle` `:888-913`; `start_fight` / `end_fight` / `_fight` `dinosaur.gd:4016-4071`; constants `wildlife.gd:99-102`.
- **Modes:** reserve, mission.
- **Scenario:** Two grown male Allosaurus, one with 2 females, placed 30 m apart.
- **Metrics:** (1) Seconds to fight start (≤ 2). (2) Fight duration. (3) Health of both after. (4) Winner share by `wins` difference over 100 seeds.
- **Staging:** reserve_test "rival males fight", "a fight has a winner and a loser", "the winner has the mate", "the loser is driven out".

### 92. `reserve-lone-male-seeks-mate`
- **What:** A grown unbeaten male of a territorial species whose band has no females, with p 0.35 per roam, heads to within ±4 cells of the center of the nearest band of his species with females and room for a male within 240 m.
- **Code:** `roam_goal` `wildlife.gd:655-669`; `MATE_REACH_HUNTER` 250 `:98`.
- **Modes:** reserve, mission.
- **Scenario:** A lone male T. rex 200 m from a female's band.
- **Metrics:** (1) Seconds until within 45 m of her. (2) Days to first clutch. (3) `PAIRS` line distances (`m<d>m=` same band).
- **Staging:** `--reserverun` prints `PAIRS day=N sp#n:b<band>/<size>:m<dist>m<=|x><B>` (`main.gd:2725-2739`).

### 93. `reserve-pack-leader-female`
- **What:** In species whose ECO herd is ≥ `PACK_LEADS` 4 (Deinonychus 6, Quetzalcoatlus 4), only the oldest grown, unsterile female of her group that is under 0.9 x lifespan lays. The block reads "Only the leading female of her pack lays".
- **Code:** `wildlife.gd:934-944`, used in `breeding_block` `:966-968`.
- **Modes:** all (it is in `breeding_block`, so parks too).
- **Scenario:** A pack of 4 grown Deinonychus females and 1 male, all fed.
- **Metrics:** (1) Females that lay in 8 days (1). (2) Pack size after 20 days.
- **Staging:** `BLOCKS` line: `dein:Only=3`.

---

# J. Fences, escapes, staff, vehicles, the owner nearby

### 94. `rampage`
- **What:** A park animal in its exhibit with comfort < 0.3 and growth > 0.6, at an idle-type decision, attacks its fence with p = aggression x 0.25 + 0.04 per decision. It goes to the nearest fence edge with HP within 10 cells, in its region. It hits it for 40 s (RAMPAGE) at (30 for a carnivore, 15 for a herbivore) x bulk HP/s, x4 for a high-fence species on a basic fence. A break posts "broke through a fence!" and gives +0.2 comfort. The animal can then walk out (J96).
- **Code:** `_decide` `dinosaur.gd:1947-1948`; `_start_rampage` `:2765-2794`; RAMPAGE act `:3936-3954`. Species aggression is in `game.gd` (T. rex 0.8, Deinonychus 0.7, Allosaurus 0.6, Edmontosaurus 0.1).
- **Modes:** park (the reserve returns earlier, `:1940-1946`).
- **Scenario:** A Deinonychus pack in a pen kept at comfort 0.2 (alone, small pen).
- **Metrics:** (1) Seconds from comfort falling under 0.3 to the first RAMPAGE (p = 0.215 per qualifying decision for a raptor, so expect a few seconds once fed and watered). (2) Share of time in RAMPAGE at comfort 0.2 vs. 0.4 (0 at 0.4). (3) Seconds from rampage start to the break of a fence edge (edge HP / (30 x 0.5 = 15 HP/s) for a raptor). (4) Comfort just after the break.
- **Staging:** Pin comfort each step (it is recomputed every 3 s). Fence HP comes from `map.edge_hp(e)`.

### 95. `fence-leaning`
- **What:** High-fence species (`security` 1: Brachiosaurus, Spinosaurus, T. rex) with growth > 0.6, in an exhibit with any basic fence on its border, start a "testing" rampage with p 1/340 per decision, content or not (about twice a day). It goes to the nearest basic fence within 24 cells and posts "is leaning on an ordinary fence!".
- **Code:** `dinosaur.gd:1951-1952`, `needs_high_fence` `:667-668`, `in_weak_pen` `:672-675`, `_start_rampage(true)`.
- **Modes:** park.
- **Scenario:** A T. rex in a pen with one basic fence edge, 5 days.
- **Metrics:** (1) Leaning events per day (expect about 2). (2) Seconds to break that edge (30 x 1.5 x 4 = 180 HP/s).
- **Staging:** `_make_pen` then replace one edge with `ParkMap.FENCE_BASIC`.

### 96. `escape-detect`
- **What:** Each decision, `_update_loose` sets `loose` when the animal's region (its bank's region while in water) is public. On becoming loose it posts an alert ("has escaped into the park!", or a stray flyer's own notice). Contained again, it posts that. While contained in an exhibit the home cell follows it. A foraging flyer is never loose.
- **Code:** `dinosaur.gd:1692-1716`; `_strayed_notice` `:1720-1735`.
- **Modes:** park.
- **Scenario:** Remove a fence edge next to a grazing Edmontosaurus, then rebuild it.
- **Metrics:** (1) Seconds from the gap until `loose` (first walk out). (2) Alerts posted (1 escape, 1 contained). (3) Distance traveled while loose before recapture.
- **Staging:** `--demo --breach` (escape and ranger recapture).

### 97. `ranger-recapture`
- **What:** Ranger jeeps take jobs: manual treat, then manual tranq, then loose carnivores, then loose herbivores, then sick animals (treat), then spays, then livestock catching. For a tranq job (phases):
  - **go:** chase to within 14 m.
  - **aim:** after 1.5 s, dart (`Jobs.dart`, sleep `Jobs.SLEEP` 90 s).
  - **decide:** if the home is public (fence still open) or the exhibit has no gate, guard it and top up the dart (`Jobs.TOP_UP` 60 s) when sleep < 20 s. Otherwise pick it up within 5 m and drive it home.
  Rangers drive into exhibits only through gates.
- **Code:** `staff.gd:974-1009` (`_ranger_jobs`), `_assign` `:1025-`; `vehicle.gd:1200-1245` (`_process_tranq`); `jobs.gd:13-14`.
- **Modes:** park.
- **Scenario:** `--demo --breach`: one loose Allosaurus, one ranger station.
- **Metrics:** (1) Seconds from escape to dart. (2) Seconds from dart to set down at home. (3) Guests killed meanwhile.
- **Staging:** `--breach`. `dino_routine_test` "a dinosaur to dart calls a jeep off catching livestock". `--busfencetest` covers gates.

### 98. `dart-sleep`
- **What:** `dart(sleep, dose, onset, from)`:
  - doses add up; at ≥ 1 the animal sleeps (`_put_down`: SLEEP, route and target cleared) after `onset` s;
  - a dart into a sleeper tops up `sleep_left`;
  - a rifle dart holds `DART_KG` 1000 kg of animal (dose = 1000/weight), takes hold `DART_ONSET` 6 s later, sleeps `DART_SLEEP` 240 s, and startles the herd when fired from afar (`from`);
  - crew darts: dose 1, onset 0, sleep 90 s (`Jobs.SLEEP`).
  A flyer in the air falls limp (K108). Waking resets the dose.
- **Code:** `dinosaur.gd:1783-1809`; wake `:1277-1284`; `rifle.gd:112-114`, firing `:597-600`; `jobs.gd:13-14`.
- **Modes:** all (rifle darts: reserve and mission darts slot; crew darts: park).
- **Scenario:** Rifle darts into an Allosaurus (1800 kg: 0.556 per dart) and a Deinonychus (75 kg).
- **Metrics:** (1) Darts needed (Allosaurus 2, Deinonychus 1, T. rex 8). (2) Seconds from the full dose to SLEEP (6). (3) Sleep length (240). (4) Herd flight on darting (count).
- **Staging:** Call `d.dart(...)` directly. `rifle_test`.

### 99. `helicopter-dart-sling`
- **What:** A Helipad's helicopter also darts loose dinosaurs (hovering at `DART_HEIGHT` 14 m) and slings them home `SLING` 8 m below, with `LOAD_TIME` 8 s and `UNLOAD_TIME` 5 s, at `CRUISE_SPEED` 32 m/s and `CRUISE_HEIGHT` 30 m. The player's "Move" of a sleeping dinosaur uses it. The gun deals `GUN_DAMAGE` 220 per second within `GUN_SPREAD` 0.9 m and scares within `GUN_SCARE` 45 m.
- **Code:** `helicopter.gd:24-46`, dart `:497`, sling release `:286`, gunfire `:701`.
- **Modes:** park.
- **Scenario:** Loose Triceratops 200 m from a helipad, no ranger jeeps.
- **Metrics:** (1) Seconds to dart. (2) Seconds to set down at home. (3) Path height profile (stays at about 30 m).
- **Staging:** `--demo --flytest`; `breed_test` "with a Helipad ... the helicopter moves it".

### 100. `lightning-fence-damage`
- **What:** Each lightning flash damages a random fence edge with p 0.25 (0.5 in a severe storm), for randf(120, 260) x (1.3 severe / 0.8) HP. A destroyed section opens the exhibit (J96). Without a Maintenance Workshop the gap stays.
- **Code:** `events.gd:200-222`; flash cadence `:146-151`; severity `:105-115`.
- **Modes:** all (weather everywhere; fences matter in parks).
- **Scenario:** A forced severe storm of 120 s over a park with 200 fence edges.
- **Metrics:** (1) Edges damaged per flash (0.5). (2) Edges destroyed per storm. (3) Escapes that follow per storm.
- **Staging:** `Game.events.force_storm(120, 0.95)`. Seed `Game.events.rng`. `--storm` flag.

### 101. `vehicle-shy-yield`
- **What:** A herbivore steps off the line of a vehicle moving faster than `VEHICLE_MOVING` 2 m/s within `VEHICLE_SHY` 9 m + girth (`Drive.aside`). It clears the lane of a stopped ranger jeep with a route or job and keeps clear for `VEHICLE_HELD` 20 s. An animal the ranger is coming to treat or spay steps once off the fence (within 8 m) and waits.
- **Code:** `_keep_clear` vehicle part `dinosaur.gd:3509-3517`; `_yield_stopped_vehicle` `:3362-3385`; `_stand_for_treatment` `:3392-3418`; constants `:3354`, `:3556-3559`.
- **Modes:** park.
- **Scenario:** A ranger jeep driving at 11 m/s past a grazing Edmontosaurus at 5 m lateral offset.
- **Metrics:** (1) Whether it steps off (1). (2) Lateral distance gained. (3) Seconds a stopped jeep is blocked (`garagetest`-style).
- **Staging:** `--vehiclebodytest`, `--garagetest`. HerdTest `_traffic` for livestock.

### 102. `owner-react-park`
- **What:** The owner on foot within `OWNER_SHY` 10 m (and noticed). A CURIOUS herbivore (growth > 0.3) watches him for 4-7 s, walking up to `OWNER_LOOK` 6 m + girth from him. Any other herbivore steps away (7 or 4 cells). This happens through `_keep_clear` on every 4th think.
- **Code:** `dinosaur.gd:3505-3507`, `react_to_owner` `:3562-3574`, constants `:3556-3557`.
- **Modes:** park (and any mode where `_keep_clear` runs; in a reserve the wary rule J103 comes first).
- **Scenario:** BehaviorTest `_people`: a shy and a curious Edmontosaurus, the owner 3 cells away.
- **Metrics:** (1) Shy: distance after (> before). (2) Curious: final distance to owner (≈ 6 + girth). (3) Curious watch duration.
- **Staging:** `behavior_test.gd:612-623`.

### 103. `owner-wary-reserve`
- **What:** In a reserve, a herbivore (growth ≥ 0.15, not asleep or fleeing) that notices the exposed owner within `OWNER_WARY` 45 m (x0.6 dozing; `Player.noticed_by` with stealth) flees and warns its herd within 12 m. An armed grown one instead stands and watches (WATCH 3 s) unless he is within `OWNER_SHY` + girth.
- **Code:** `_decide` `dinosaur.gd:1899-1900` (rule `wary`); `_wary_of_owner` `:3529-3546`.
- **Modes:** reserve, mission.
- **Scenario:** The owner standing, then crouched, then prone, approaching an Edmontosaurus herd in the open from 80 m.
- **Metrics:** (1) Distance at which the herd flees (standing about 45 m; crouched 0.55x; prone 0.3x; less in cover). (2) Herd members fleeing. (3) For Triceratops: distance at which they switch from watch to flight.
- **Staging:** `--survivalprobe=TRIALS[,STANCE]` (reserve.md). `Player.stance`.

---

# K. Flight (Quetzalcoatlus)

### 104. `flight-long-walk`
- **What:** A grown flyer whose errand route ends ≥ `FLY_FROM` 50 m away (reserve `FLY_FROM_WILD` 36 m) flies it instead. This applies only in the "fly states" and never on a chase or fight. The flight has span = distance/`SPEED` 13 m/s + 2 x `LIFT` 3 s, at height max(ends) + `CRUISE` 22 m x size factor (at least 22 m over the sea), smoothstep along the line.
- **Code:** `flight.gd:18-24`, `worth` `:103-108`, `start` `:111-125`, `start_to` `:217-232`, `step` `:240-264`; trigger `dinosaur.gd:1307-1314`.
- **Modes:** all.
- **Scenario:** A Quetzalcoatlus at one end of an 80 m exhibit sent to the other end (`_route_to`).
- **Metrics:** (1) Flies or walks (fly). (2) Flight time (80/13 + 6 = 12.2 s). (3) Peak height above the ground (22 m).
- **Staging:** dinotest "a route to the far end of its exhibit", "it flies the long way".

### 105. `flight-stray-storm`
- **What:** A park flyer at home that takes off in a storm is blown off course with p `STRAY_STORM` 0.3 (`STRAY_SEVERE` 0.5 in a severe storm). It lands on public ground `STRAY_LEAST` 40 to `STRAY_REACH` 160 m away (80 tries), so it is loose and the rangers bring it home. Never in a reserve.
- **Code:** `flight.gd:39-45`, `start` `:111-124`, `may_stray` `:128-130`, `stray_spot` `:191-214`.
- **Modes:** park.
- **Scenario:** dinotest: 40 flights in a forced severe storm.
- **Metrics:** (1) Strays per 40 flights (about 20). (2) Landing distance distribution (40-160 m). (3) Share landing on public ground (1).
- **Staging:** dinotest "in a severe storm about half its flights are blown off course".

### 106. `flight-stray-fish`
- **What:** A park flyer with its water fished out (`fish_poor` > 0) and hunger > `STRAY_HUNGER` 0.6 flies off to fish with probability dt/`STRAY_HUNGRY_TIME` (120 s) per step. It lands near water with fish within 40-160 m on public ground.
- **Code:** `flight.gd:184-188`; trigger `dinosaur.gd:1296-1306`.
- **Modes:** park.
- **Scenario:** A hungry Quetzalcoatlus with `fish_poor` held > 0, 4000 s.
- **Metrics:** (1) Fly-offs in 4000 s (about 33 at 1/120 s). (2) With fish present (`fish_poor` 0): 0.
- **Staging:** dinotest "with its water fished out it flies off for fish now and then (%d times in 4000 s)", "a hungry one with fish in its water stays".

### 107. `flight-foray`
- **What:** A park flyer at home in its exhibit, with meat due and none in its exhibit (after its own goats and pigs), not in a storm, flies out to the nearest wild goat or pig within `FORAY_REACH` 200 m. It checks again only every `FORAY_LOOK` 8 s. It lands `FORAY_LAND` 12 m short on dry open ground off paths. It hunts within `FORAY_NEAR` 40 m, or takes meat lying there, and flies the carcass home hanging `CARRY_HANG` 1.3 m x size under it. Then it eats at home. With no kill in `FORAY_MOST` 120 s it flies home empty and rests `FORAY_REST` 90 s. While out it is not loose and hunts no guests, and its hunt shows to guests as a "hunt". If its exhibit is gone it is loose.
- **Code:** `flight.gd:61-67`, `may_foray` `:135-140`, `foray_prey` `:145-150`, `landing_near` `:155-172`, `carry_point` `:176-181`; `dinosaur.gd` `_fly_out` `:2075-2093`, `_foraging` `:2100-2129`, `_fly_home` `:2134-2150`, `_landed` `:2172-2182`, `_set_down` `:2186-2200`, `_end_foray` `:2204-2208`.
- **Modes:** park.
- **Scenario:** `--demo --speed=4 --foraytest`: a pen with a Quetzalcoatlus, no meat, one wild goat about 100 m away.
- **Metrics:** (1) Seconds from start to takeoff. (2) Seconds out (docs: about 35-45 s). (3) Carcass lies in the exhibit afterward (1). (4) Empty-trip rest (90 s).
- **Staging:** `foray_test.gd` (`_setup` `:65-109`, `_watch` `:133-173`, `_pig_trip` `:209-231`, `_exhibit_gone` `:259-`). Must print FORAYTEST PASS.

### 108. `flight-shot-falls`
- **What:** A flyer darted, shot, startled or called away while gliding (it enters DEAD, SLEEP, DOZE, HUNT, FLEE, FIGHT or DEFEND) comes down from where it is:
  - **Limp** (dead or asleep): under gravity 9.8 with `LIMP_DRAG` 0.35, tumbling, max fall 40 m/s.
  - **Dive** (alive): sinking toward `DIVE_SINK` 11 m/s with `DIVE_DRAG` 0.9.
  It splashes in water. Nothing else happens to it until it is down.
- **Code:** `flight.gd:95-99`, `come_down` `:267-279`, `_fall` `:282-315`; `dinosaur.gd:1245-1257`.
- **Modes:** all (rifle: reserve and mission).
- **Scenario:** Kill a gliding Quetzalcoatlus 22 m up.
- **Metrics:** (1) Seconds to the ground (survival.md: about 20 m in 2 s). (2) Horizontal drift. (3) Whether it lands in its own exhibit (no guarantee).
- **Staging:** `rifle_test._flyer_falls` (`:431-454`).

---

# L. Livestock (goats and pigs)

Shared facts for this section:
- Files: `stock.gd` = `scripts/entities/stock.gd`, `livestock.gd` = `scripts/livestock.gd`.
- Kinds (`stock.gd:25-57`):
  - **goat:** meat 45, hp 40, walk 1.0, run 5.0, mature 3 days, breed every 3 days, litter 1-3, spread 9 m, split at 16, life 24-36 days, alarm 18 m, hill +1, eat 0.75, butts.
  - **pig:** meat 90, hp 70, walk 0.8, run 4.3, mature 3, breed 3, litter 2-5, spread 5.5 m, split at 10, life 15-20 days, alarm 12 m, hill -1, eat 1.1, wallows, has tusks.
- **Cadence.** Each animal decides when its half-second comes up (`Stock._choose`, `stock.gd:570-847`). It decides from a record the kernel builds when it looks about (`senseOne`, `animals.zig:1153-1395`). Everything walks every tick (`moveOne`, `animals.zig:1542-`).
- **Order** in `Livestock._step` (`livestock.gd:438-556`): census and carcass watch every 1 s; herds (`_band`) every 1 s; the dinosaurs looked at every 0.3 s; thunder; rot; sense, then choose, then contact, then move; feeders every 1 s.
- **Default row.** health 1, growth 1, age 0 (`animals.zig:147-157`). A feeder animal is grown but cannot breed until age 3 days (`adult()`, `stock.gd:401-402`).
- **Staging.** `HerdTest._animal` (`herd_test.gd:84-93`) plus `_run` (`:127-132`). Stepping one animal is `Stock.step(dt)` (`stock.gd:535-553`). Use `Game.livestock.rng.seed = N` for chance parts.

### 109. `stock-feeder-release`
- **What:** A carnivore Livestock Feeder (kind "feeder", diet "carnivore") that is switched on lets out one animal every `RELEASE_DAYS` 0.25 day (120 s). The first comes after `FIRST` 8 s. Each is a goat or a pig with equal chance. The animal goes on a walkable access cell, preferring one in an exhibit that has a living carnivore. In an exhibit the feeder pauses at the high limit and starts again at the low limit (low = max(1, high/3)):
  - high = max(`STOCK_LEAST` 6, ceil(demand x `STOCK_DAYS` 2 / mean_meat 67.5)), capped at floor(region cells / 16 x `GRASS_SHARE` 0.75), and never under `STOCK_FLOOR` 3.
  - demand = the sum of `food_per_day` of the exhibit's non-loose carnivores; a swimmer counts half.
  - Nothing is released or born past `CEILING` 1000 living animals in a park. In a reserve the limit is `Wildlife.room()` against `Wildlife.CEILING` 1500. The player is told once.
- **Code:** `livestock.gd:24-26, 38-41`, `per_day`/`supply`/`mean_meat` `:133-146`, `feeders_in` `:154-159`, `demand` `:171-176`, `room` `:231-234`, `limits_region` `:273-279`, feeder loop `:506-547`, `_release_cell` `:561-576`, `release` `:580-584`.
- **Modes:** park and exercise (feeders). The reserve has no feeders.
- **Scenario:** One exhibit of known size with one grown Velociraptor (known `food_per_day`) and one feeder on. Run 2 days.
- **Metrics:** (1) Seconds to the first animal (8). (2) Release interval (120 s). (3) Living animals in the exhibit oscillating between low and high; record the high (formula above). (4) Goat share of releases (0.5 over 50 or more).
- **Staging:** `--demo`: remove the demo feeders' animals, and use `Livestock.limits_region(r)` for the expected values. dinotest has "at %d the feeders stop and nothing is born".

### 110. `stock-needs-death`
- **What:** Needs and health, all in the kernel:
  - Hunger rises by days/`HUNGER_DAYS` 1.5 and thirst by days/`THIRST_DAYS` 1.5.
  - At hunger 1, health falls by days/`STARVE_DAYS` 2. At thirst 1, health falls by days/`PARCH_DAYS` 1.
  - Health heals by days/`HEAL_DAYS` 1 while hunger and thirst are both under 0.8.
  - At health 0 it dies. The cause is "died of thirst" if thirst is 1, else "starved". A starved carcass carries meat x 0.6.
  - The young are suckled (hunger and thirst 0) while their mother lives.
- **Speed (vigor).** The vigor factor is min(old, hurt, weak), applied to every gait:
  - old: lerp to 0.6 over the last 20% of life;
  - hurt: lerp(0.55, 1, health/0.6);
  - weak: 0.8 when hunger or thirst ≥ 0.95.
- **Damage.** `take_damage(amount)` takes off amount / (hp x lerp(0.4, 1, growth)) of health.
- **Code:** `stock.gd:63-71`; `animals.zig` needs `:1210-1229` (suckled `:1211-1221`, parch and starve `:1223-1224`, heal `:1225`, died `:1226-1229`); `vigorBy` `:1477-1482`, `vigor` `:1484-1486`; `stock.gd` `take_damage` `:478-486`, `_perish` `:489-499`, cause read `:580-587`.
- **Modes:** all.
- **Scenario:** A grown goat penned on paved (no grass) ground with no water. Step 4 days.
- **Metrics:** (1) Day thirst reaches 1 (1.5). (2) Day of death: 1.5 + 1 = 2.5 days, cause "died of thirst". (3) With water but no grass, death at 1.5 + 2 = 3.5 days, "starved", meat 45 x 0.6 = 27 kg. (4) Speed at hunger 0.96 is 0.8 x walk.
- **Staging:** dinotest "died of thirst" and "starved". `HerdTest._animal` with `hunger = 1.0` to shorten.

### 111. `stock-graze-forage`
- **Grazing.** With its head down and hunger > 0.1, it eats (`stock_eat`):
  - bite = min(hunger, days/`MEAL_DAYS` 0.25) x eat x size, taken from the 4 x 4 cell pasture patch;
  - hunger falls by got/share;
  - if the patch gave under 20% of the bite, it "looks up".
- **Head down.** It puts its head down for 6-12 s when hunger > `SEEK_GRASS` 0.4 and grass ≥ 0.08.
- **Fresh ground.** With hunger > 0.4 on grass < 0.08 it walks to fresh ground within 10 cells (`_fresh_ground`); if it leads, the herd's anchor moves there.
- **Idle.** Otherwise, with its head down, there is a 0.45 chance it looks up for 1.5-4 s. Failing that, a 0.5 chance of head down for 4-11 s, else head up for 2-5 s and a step within 3.5 m.
- **Code:** `stock.gd:65, 68`, eat and forage `:813-847`; `animals.zig` `eat` `:1838-1846`; `_fresh_ground` `stock.gd:881-906`.
- **Modes:** all.
- **Scenario:** 6 goats at hunger 0.8 on one full patch, then on bare ground (`Livestock.set_patch(block, 0)`).
- **Metrics:** (1) Hunger after 60 s on a full patch (0.8 to under 0.2 per the eat rate). (2) Patch grass left after the herd grazes it 1 day. (3) Seconds before a goat on bare ground moves (should be ≤ the next 0.5 s think, then walks). (4) Share of time head-down.
- **Staging:** dinotest "a hungry goat grazes (hunger 0.80 to %.2f)", "on ground eaten bare it leaves".

### 112. `stock-water`
- **What:** It drinks where it stands by water (`RF_BY_WATER`: fresh water in a reserve, any bank in a park) when thirst > 0.3, or it keeps drinking while in DRINK, down to 0.02. A drink takes thirst down by dt/`DRINK_TIME` 8.
  - At thirst > `SEEK_WATER` 0.55 it looks for the nearest reachable bank within `WATER_REACH` 240 m (`_find_water` and kernel `bank`). It trots there if thirst > 0.8. If it leads, the anchor moves to the bank.
  - It gives a bank up when it stands there and cannot drink, after `WATER_PATIENCE` 90 s, or when the bank is no longer by water. Then it looks again, avoiding that bank (`_bad_water`).
  - Livestock do not drink at the sea in a reserve (reserve_test checks it).
- **Code:** `stock.gd:66-67, 72, 106`, `:676-717`; `_find_water` `:916-925`; `animal_kernel.zig` `stockDrink` `:757-763`; `animals.zig` `bank` `:1871-1926`.
- **Modes:** all.
- **Scenario:** One goat at thirst 0.6, 60 m from a pond.
- **Metrics:** (1) Seconds to reach the bank. (2) Drinking seconds (thirst 0.6 to 0.02 is about 4.6 s at 8 s for a full drink). (3) Thirst at the moment it leaves. (4) The goat must not freeze at a filled-in bank: seconds to give up (≤ 90).
- **Staging:** dinotest "a thirsty goat walks to water and drinks"; herd_test `_lost_water` (`:644`) "a goat gives up a bank with no water beside it".

### 113. `stock-herd-cohesion`
- **What:** Each animal knows up to `HERD_SEEN` 16 of its herd (same band and region) within `SENSE` 32 m.
  - **Leader.** The oldest is the leader; ties go to the lower number. It picks new ground every 50-130 s, the first time 30-90 s after setup (`_lead_t`). It never picks new ground at a reserve's night. The others copy its anchor.
  - **Rules, in order:**
    1. Alone with a band: back to the nearest of its herd, or within 80 m the nearest of its kind (`stock_rejoin`, runs).
    2. Farther than spread x 1.3 from the herd's middle (unless more than 16 kin are near): walk back, trotting past spread x 2.2.
    3. Farther than spread x 1.6 from the anchor: walk to a point within spread x 0.7 of it.
  - **Spread modifiers.** Spread x 0.6 in a storm; x 2.2 when kin are full (`RF_KIN_FULL`).
  - **Gaits.** Trot = 2.6 x walk. A walk eases to ≥ 0.45 x near its goal. Acceleration 3 m/s².
- **Code:** `stock.gd:75-79`, spread and storm `:596-605`, lead `:653-662`, cohesion `:758-790`; `animals.zig` herd scan `:1288-1317`, anchor copy `:1367-1377`, `rejoin` `:1796-1836`, gaits `:1599-1605`.
- **Modes:** all.
- **Scenario:** 5 goats released 16 m apart. Run 120 s. Then move the lead's anchor 60 m.
- **Metrics:** (1) Seconds until every goat is within 9 x 1.3 m of the herd middle. (2) Mean distance to the middle over the next 5 minutes. (3) Seconds for the herd to follow the lead 60 m (all within spread x 1.6 of the anchor). (4) Interval between the lead's new-ground picks (50-130 s).
- **Staging:** dinotest "five goats let out 16 m apart gather into one herd", "the oldest leads them to new ground".

### 114. `stock-herd-join-split`
- **What:** `Livestock._band` once a second:
  - **Joining.** An animal with no band joins the nearest herd of its kind within `SENSE` 32 m that has room (size < split), else starts a new band.
  - **Merging.** A herd under `SMALL` 4 joins a neighbor of another band within `JOIN_REACH` 80 m whose size plus its own is ≤ split.
  - **Splitting.** A herd at split (goats 16, pigs 10) parts down its longest line (`Herds.part_way`). The half farther out goes, with the young following their mothers. Its own oldest leads it to fresh ground at center + dir x spread x 5, 3.5 or 2 (whichever is found first). That lead waits 90-160 s before choosing again. `splits` += 1.
  - **New ground.** `ground_taken` keeps two herds' anchors at least spread x 3 apart.
- **Code:** `stock.gd:74-77`; `livestock.gd` `_band` `:813-899`, `_part` `:909-950`, `ground_taken` `:954-964`.
- **Modes:** all.
- **Scenario:** A herd of 16 goats on open land, 1 game day. Separately, two herds of 2 goats 50 m apart.
- **Metrics:** (1) Seconds to the split (≤ 1 s after reaching 16), and the sizes of the two halves (8 and 8, adjusted for kids). (2) Distance between the two anchors after 5 minutes (≥ 27 m). (3) Two small herds merge into one band within 1-2 s.
- **Staging:** herd_test `_bands` (`:135`); `Game.livestock.splits`; `--stockrun` prints the herd count each day.

### 115. `stock-alarm-flee`
- **What:** A hunting dinosaur after livestock (HUNTING + AFTER_STOCK) is seen within sight = alarm x look x company:
  - alarm: goats 18 m, pigs 12 m;
  - look: 1.6 on watch, 0.85 head down, 1.3 head up;
  - company: 1.25 with a grown herbivore near.
  - Seen: it is alarmed for 2 s (hops 0), unless a tusked adult pig defends (117).
- **Relay.** A herd mate within `RELAY_REACH` 14 m that is fleeing with scare_t > 0.5 passes the alarm on, at hops + 1, up to `RELAY_HOPS` 3.
- **Fleeing.** It runs from the threat at run x lerp(0.7, 1, growth) x vigor, with acceleration 9 m/s², leaning 0.7 toward the herd's middle.
  - After the fright ends it waits 2 s, then grazes.
  - A kill scares everything within 30 m for 6 s (`Livestock.died`), except deaths from hunger, thirst or old age.
- **Code:** `stock.gd:81-82`; `animals.zig` hunter sighting `:1267-1272`, look `:1338-1339`, alarm and relay `:1349-1365`, flee move `:1549-1575`, acceleration `:1605`; `stock.gd:616-639`; `livestock.gd` `died` `:638-665`, `scare` `:743-744`.
- **Modes:** all.
- **Scenario:** A herd of 8 goats grazing in a line. A Velociraptor at HUNT with `_target` set to the nearest goat, 15 m from it.
- **Metrics:** (1) Seconds from the hunt starting to the first goat fleeing. (2) Number of herd mates fleeing within 2 s, and the relay depth (≤ 3). (3) Flee speed (5 m/s for a grown goat at full vigor). (4) Distance gained in 5 s.
- **Staging:** herd_test `_relay` (`:144`): "the alarm passes to goats that cannot see the hunter", "the alarm passes on only so far"; dinotest "a fright sets the whole herd running (%d of 5)".

### 116. `stock-stalker-late`
- **What:** A hunter still stalking is seen only within sight x `Dinosaur.STALK_SEEN`, and any hunter only within sight x `NIGHT_SIGHT` in the dark (both kernel tune values from `dinosaur.gd`). So a stalker gets closer before the herd bolts.
- **Code:** `animals.zig:1267-1272` (seen factor), the sight test `:1341-1348`; constants in `dinosaur.gd` (see entry 34 `hunt-stalk`).
- **Modes:** all (darkness only matters in a reserve).
- **Scenario:** A goat with its head up and a raptor hunting it at fixed distances (16, 12, 8 m), stalking versus not.
- **Metrics:** (1) The largest distance at which the goat flees when the hunter is stalking versus open (ratio = STALK_SEEN). (2) The same at reserve night (x NIGHT_SIGHT).
- **Staging:** herd_test `_stalker` (`:175`) "a stalking hunter is seen only from closer".

### 117. `stock-pig-defense`
- **Who stands up.** A tusked adult pig with health ≥ 0.45 stands up instead of fleeing (`_stand_up`) when all of these hold:
  - the hunter weighs ≤ `GUARD_MASS` 250 kg;
  - the hunter's target is a Stock;
  - the target is the pig itself, or one of its herd for a boar, or her own piglet for a sow.
- **Defending.** State DEFEND for `DEFEND_TIME` 9 s:
  - It charges at run speed while the hunter is HUNTing within 30 m and its own health ≥ 0.3.
  - Each tick in contact (reach < 1 + hunter girth + 0.5 x size) it gores for `GORE` 6 x dt, as a DEFENDER blow. `power()` = 6 x 0.6 for the hunter's give-up.
  - When it gives up, it flees with a 2 s alarm.
- **Code:** `stock.gd:84-86`, `power` `:1005-1006`, `_stand_up` `:1011-1029`, `_defending` `:1033-1045`, `can_gore`/`gore` `:1053-1058`, `_contact` `:1064-1069`; `animals.zig:1349-1356` (RF_HUNTER only for tusked, grown, health ≥ 0.45).
- **Modes:** all.
- **Scenario:** A sow with a piglet; a grown Velociraptor (under 250 kg) hunting the piglet.
- **Metrics:** (1) The sow stands (1 or 0). (2) Damage to the raptor over the defense (health lost). (3) Whether the raptor leaves the hunt (`state != HUNT`). (4) The same with a goat (it must flee).
- **Staging:** herd_test `_defense` (`:194`): "a sow stands up to a raptor after her piglet", "her tusks hurt it", "her gore drives a worn-down raptor off", "a goat runs from a raptor".

### 118. `stock-keep-clear-make-way`
- **What:** Within 26 m of a dinosaur in its region (`RF_DINO_NEAR`; not asleep or in water), `stock_keep_clear` checks in order:
  1. **Bolt.** A dinosaur running faster than 1.5 x walk within `BOLT_REACH` 9 + girth x 2.5, if it is a carnivore or has girth > 0.9: alarm 2.5 s and flee.
  2. **Wary.** A carnivore with growth > 0.3 that is not dozing and is within room = `WARY` 6 + girth x 2: it walks to room + 3 m away, trotting if within half the room (state WARY).
  3. **Make way.** A big animal walking (speed > 0.3) toward it (the heading's dot with the away vector > 0.3), within girth x 2 + 3: it steps to the side it is on (ASIDE).
- **Make room.** Animals within 1.6 m of one of their kind: one within 0.75 x size and with the higher number (or the other has a goal) steps 1.3 m away (`stock_make_room`).
- **Code:** `stock.gd:87-88`, `_keep_clear` `:1106-1139`; `animals.zig` `keepClear` `:1697-1759`, `makeRoom` `:1761-1794`, DINO_NEAR `:1274`, crowded `:1294`.
- **Modes:** all.
- **Scenario:** (a) A Triceratops walking through a goat herd. (b) A grown Velociraptor standing idle 5 m from a goat. (c) A Brachiosaurus running past at 10 m.
- **Metrics:** (1) The closest approach of any goat to the walking dinosaur (> girth x 0.6). (2) The goat's final distance from the idle raptor (> WARY). (3) Seconds to bolt in (c), and the share of the herd that bolts.
- **Staging:** herd_test `_make_way` (`:240`), `_wary` (`:265`).

### 119. `stock-butting`
- **When it starts.** A grown billy (goats only, `butt`) looks for a bout as a pastime when all of these hold:
  - its cooldown is done;
  - hunger and thirst are < 0.5 and health > 0.6;
  - a grown male herd mate is grazing within `BUTT_REACH` 12 m, with its own cooldown < 60 and health > 0.6.
  - A failed look sets its cooldown to 30 s.
- **The bout.** It runs 2-4 rounds of `BUTT_CYCLE` 3 s:
  - Backing off: for 1.6 s it moves to 1.9 m from the middle if closer than 3.2 m.
  - The rush: at run speed, head down. Heads meet at a gap < 0.55 x (sizes) + 0.35; both stop and `clashes` += 1.
- **Settling.** The lower-numbered animal settles it. Score = health x (1 + 0.1 x min(wins, 5)) x rand(0.8, 1.2) x (1 + min(age, 10) x 0.02). The winner's `wins` += 1 (saved). The loser walks off 8 m.
- **Cooldowns.** 180-360 s after a bout; the initial cooldown is 60-240 s.
- **Ending early.** A fright ends a bout.
- **Code:** `stock.gd:89-90`, setup cooldown `:376`, `_pastime` butting `:1162-1175`, `_start_bout` `:1188-1197`, `_butting` `:1202-1234`, `_settle_bout` `:1237-1249`, `_end_bout` `:1252-1257`, `_contact` `:1070-1094`; flee ends it `:630-632`.
- **Modes:** all.
- **Scenario:** Two grown billies 6 m apart, fed, with the cooldown set to 0, plus a forced bout of 3 rounds.
- **Metrics:** (1) Clashes per bout (equal for both, ≥ 2 for 3 rounds). (2) Bout length (rounds x 3 s). (3) wins total = 1. (4) Bouts per billy per game day in a free herd (cooldown 180-360 s limits it to at most about 2-3 per day).
- **Staging:** herd_test `_butting` (`:325`) "two billies clash heads round after round", "and one of them wins", "billies in a herd take each other on by themselves"; `_saving` (`:608`).

### 120. `stock-pig-wallow`
- **Wallow pastime (`_pastime`).** A pig wallows at midday (day_time 0.36-0.62) when its wallow cooldown is done, hunger < 0.55, thirst < 0.6 and it stands at a fresh bank.
  - State WALLOW for 25-45 s, with mud 1.0.
  - It ends early at hunger ≥ 0.6 or thirst ≥ 0.55.
  - Afterward the cooldown is 200-400 s. Mud dries at 2 per day.
- **The lead's trip.** The lead pig takes the herd to a bank within `WALLOW_REACH` 70 m at midday, when hunger < 0.5 and thirst < 0.55, every 240-420 s (`_pool_t`, first 0-120 s). It holds `_lead_t` ≥ 90 s.
- **Code:** `stock.gd:91`, `_pastime` `:1155-1159`, rest timer `:800-810`, `_midday` `:1184-1185`, `_lead` wallow `:1317-1323`, `_bank_near` `:1359-1361`; `animals.zig:1331` (mud drying).
- **Modes:** all.
- **Scenario:** 4 pigs, fed, 40 m from a pond, clock at day_time 0.4. Run 120 s.
- **Metrics:** (1) Seconds until the herd is at the bank. (2) Share of pigs wallowing at once. (3) Wallow length (25-45 s). (4) Mud level 0.1 day later (falls 0.2).
- **Staging:** herd_test `_wallow` (`:286`) "pigs wallow at a bank at midday", "and the mud dries".

### 121. `stock-goat-shade-rest`
- **What:** At midday a goat with hunger < 0.35 and thirst < 0.5 has a 0.3 chance per idle choice to go to shade within `SHADE_REACH` 6 cells (`stock_shade_near`). It rests there (SHADE) for 30-60 s.
  - A goat with hunger < 0.15 has a 0.15 chance to lie down and chew the cud (REST) for 20-40 s.
  - Both end early at hunger ≥ 0.6 or thirst ≥ 0.55.
  - Not for a kid with its mother (`mother != null` returns at once).
- **Code:** `stock.gd:99`, `_pastime` `:1148-1154, 1176-1179`; `animals.zig` `shadeNear` `:1953-`.
- **Modes:** all.
- **Scenario:** 6 fed goats beside a stand of trees, at day_time 0.45. Run 5 minutes.
- **Metrics:** (1) Share of goat-seconds in SHADE. (2) Mean shade bout length. (3) The same at day_time 0.2 (none in shade).
- **Staging:** herd_test `_weather` (`:449`, the shade part `:478-488`) "goats lie in the shade at midday".

### 122. `stock-lookout`
- **What:** In a herd of ≥ `WATCH_HERD` 4, a grown animal with hunger < 0.6 has a 0.5 chance per idle choice to go on WATCH for 4-9 s if no herd mate is watching (`RF_WATCHED`). On watch its sight factor is 1.6, against 0.85 head-down.
- **Code:** `stock.gd:83`, `_pastime` `:1160-1164`; `animals.zig:1310` (RF_WATCHED), `:1338` (look factor).
- **Modes:** all.
- **Scenario:** A herd of 8 fed goats for 5 minutes.
- **Metrics:** (1) Share of time with at least one goat on watch (test floor 0.15). (2) Detection distance for a hunter approaching while a watcher is up versus not.
- **Staging:** herd_test `_lookout` (`:378`) "a herd keeps one on watch".

### 123. `stock-night-bed`
- **Bed ground.** At day_time 0.86-0.93 the lead picks bed ground once (`_bedded`), from 8 random cells within `WANDER` 12 cells:
  - score = rand + pasture x 2 - dread x 10, plus height x 0.6 for goats (hill > 0), or tree fraction x 12 for pigs;
  - it is reset at day_time 0.1-0.8.
- **Night rest.** At night (`Livestock.night()`) every animal rests (REST, head up).
  - In a reserve's dark, real hunger (≥ `NIGHT_HUNGER` 0.7) or thirst (≥ 0.55) gets it up.
  - In a park (night but not dark) all rest.
- **Code:** `stock.gd:102`, `_lead` bed `:1266-1274`, `_bed_ground` `:1329-1351`, night rest `:792-795`; `livestock.gd` `night` `:402-405`.
- **Modes:** all; the dark wake-up only in a reserve (`nights`).
- **Scenario:** One herd of goats on a slope, clock from day_time 0.85 to the next morning.
- **Metrics:** (1) Height gained by the anchor at dusk for goats (versus pigs moving into trees). (2) Share of animals in REST through the night. (3) In a reserve, a goat with hunger 0.75 at night is up and grazing (1 or 0).
- **Staging:** dinotest stock part; set `Game.day_time`; reserve: `--reserve --night`.

### 124. `stock-storm-thunder`
- **Storm.** In a storm the spread is x 0.6. With hunger < 0.5 and thirst < 0.55 an animal shelters (SHELTER). The lead moves the anchor to the thickest trees within 10 cells (`_cover_near`, score = trees x 10 - dist x 0.15) and holds 60 s.
- **Thunder.** On a lightning flash (the flash jumps > 0.5), each animal has a 0.35 chance to be scared from a point 8 m off in a random direction for 1.5-3 s. Its herd follows by the relay.
- **Code:** storm `stock.gd:598-600, 796-798`, `_lead` storm `:1294-1302`, `_cover_near` `:1368-1385`; `livestock.gd` thunder trigger `:461-465`, `thunder` `:999-1003`.
- **Modes:** all (storms).
- **Scenario:** A herd of 10 goats beside a wood; `Game.events.force_storm(120, 1.0)`; then `Game.events._lightning()`.
- **Metrics:** (1) Share of goats under trees (tree fraction > 0) 60 s into the storm. (2) Mean distance to the herd middle in the storm versus before (about x 0.6). (3) Goats that bolt on one strike (about 35%, plus relays; test floor 4 of a herd).
- **Staging:** herd_test `_weather` (`:449`) "goats shelter from a storm", "under the trees"; `_thunder` (`:589`) "thunder starts a herd".

### 125. `stock-kill-dread`
- **What:** A kill (`_perish` "killed by ...") records [position, clock, region], keeping the last `DREAD_KEPT` 40.
  - Dread at p = max over kills of (1 - age/(`DREAD_DAYS` 0.5 x 480)) x (1 - dist/`DREAD_REACH` 28).
  - Every 3 s the lead checks: if dread at the anchor is > 0.2, it takes the least dreaded of 4 fresh grounds within 24 cells (stopping at dread ≤ 0.05) and holds 60 s.
  - Bed ground also avoids dread (x 10).
- **Code:** `livestock.gd:33-35`, `mark_kill` `:1007-1011`, `dread_at` `:1015-1030`; `stock.gd` `_perish` `:494-495`, `_lead` `:1275-1293`.
- **Modes:** all.
- **Scenario:** A herd's anchor sits on a kill site (call `mark_kill` at the anchor).
- **Metrics:** (1) Seconds until the anchor moves (≤ 3 s plus a think). (2) Distance moved (> 8 m). (3) Dread at the new anchor (< 0.2). (4) The dread value at 0.25 day (half of the starting value).
- **Staging:** herd_test `_dread` (`:357`) "a herd leaves the ground where one of them was killed", "for ground that is not dreaded".

### 126. `stock-company-guard`
- **Company.** A grown (≥ 0.5) herbivore dinosaur within `COMPANY_REACH` 20 m, awake and not in water, multiplies the herd's sight by `COMPANY_SIGHT` 1.25. If it flees (faster than walk) within `BOLT_WITH` 14 + girth, the goats are alarmed from 8 m behind it (hops 1).
- **Guard.** Every 40-70 s the lead, if hunger < `GUARD_FED` 0.4 and a grown carnivore (growth > 0.3) lives in its region, looks for an armed herbivore (`Dinosaur.guards()`) within `GUARD_SEEK` 90 m. If that guard is > 14 m from the anchor, the lead sets the anchor at a random point girth x 2 + 8 m from it, on walkable ground of the region with pasture ≥ `GUARD_GRASS` 0.5, and holds 50 s.
- **Code:** `stock.gd:93-98`, `_lead` guard `:1303-1316`; `livestock.gd` `_look_at_dinosaurs` `:772-785`, `carnivore_in` `:978-979`, `guard_near` `:983-994`; `animals.zig` company and bolter `:1275-1284`, flee relay `:1364`.
- **Modes:** all.
- **Scenario:** (a) A goat herd beside a grazing Edmontosaurus; make it flee. (b) A goat herd, a Triceratops 60 m off and a raptor in the region.
- **Metrics:** (1) `company` value (1.25). (2) Goats fleeing within 1 s of the dinosaur bolting (≥ 3). (3) Distance from the herd middle to the armed dinosaur after 2 minutes (< girth x 2 + 10).
- **Staging:** herd_test `_company` (`:399`), `_guarded` (`:427`).

### 127. `stock-people-traffic`
- **Owner, reserve** (`wary`). A goat or pig that notices the owner (`Player.noticed_by(head, WILD_WARY 30)`: stance, night, scent and cover apply) is alarmed for 4 s and flees, and the herd follows by relay. The kernel flags `RF_PEOPLE` within 30 + 4 m and the same region.
- **Owner, park.** The kernel flags within `CURIOUS_LOOK` 14 + 4 m.
  - **Curious goats.** Goats with number % 3 == 0 come to 2.5 m when he stands still 3.5-14 m away. They stay 6-10 s looking at him, then cool down 80-140 s. Walking cancels it.
  - **Shy.** Otherwise it keeps a shy distance of `PEOPLE_SHY` 7 (+2 for a pig, +3 while he moves). It walks to shy - gap + 4 m away, trotting if within 4 m and he is moving.
- **Vehicles.** A staff vehicle moving > 2 m/s within `TRAFFIC` 14 m: the animal steps to `Drive.aside` (the side it is on, away from the line), trotting within 9 m. The fallback is 6 m straight away.
- **Code:** `stock.gd:100-104`, `_people` `:1398-1447`, curious hold `:1119-1129`; `animals.zig:1382-1393`.
- **Modes:** the owner part is park (curious/shy) and reserve/mission (wary); vehicles in all.
- **Scenario:** (a) Park: the owner stands 10 m from a herd, then walks at it. (b) Reserve: the owner stands, crouches or lies prone at 25 m. (c) A jeep drives through a herd at 8 m/s.
- **Metrics:** (1) Closest approach of a curious goat (< 4 m) and time to arrive. (2) Distance kept from a walking owner (> 5 m in the test; design 10 m). (3) Reserve: flee yes or no by stance at 25 m with the wind fixed across (`Wind.fixed`). Standing still the reach is 30 x 0.85 = 25.5 m, so yes if the ground between lets it see (`map.sight`); crouched it is 30 x 0.55 x 0.85 = 14 m, so no; prone 7.7 m, no. Straight downwind in a full wind any stance is smelled within 30 x 0.85 = 25.5 m. (4) Vehicle: least sideways distance and ahead < sideways.
- **Staging:** herd_test `_people` (`:497`) "a curious goat comes over", "goats move off from the owner walking at them"; `_traffic` (`:547`) "goats step off a vehicle's way".

### 128. `stock-breeding-young`
- **Breeding clock.** For a female that is adult (growth 1 and age ≥ 3 days), has a grown male in her herd (`RF_MATES`), and hunger and thirst ≤ `BREED_NEED` 0.7, `breed_t` grows by days x pace. Pace is 1 in a park. In a reserve it is clamp(1 - count/`wild_most`, 0, 1), where wild_most = region cells/16 x `WILD_SHARE` 0.15. At breed 3 days she gives birth.
- **Litter.** Goats 1-3, pigs 2-5, capped by `room()`.
- **Young.** Growth 0, size 0.45, meat 0.2 x. They grow over `mature` 3 days. They are suckled (no hunger or thirst) while the mother lives. A young one follows her (FOLLOW) when more than 2.2 m away, to its own place 1.1 m off, trotting past 5 m. It has no pastimes.
- **Counts.** `born` += n. In a reserve, also `Wildlife.born_today`.
- **Code:** `stock.gd:62, 73`, `:607-609`, follow `:663-675`; `Breeding.clock` `breeding.gd:26-32`, `brood` `:36-37`; `livestock.gd` `birth` `:616-634`, `breed_pace` `:208-213`, `wild_most` `:219-225`; `animals.zig` growth `:1201-1204`.
- **Modes:** all (pace differs in a reserve).
- **Scenario:** A billy and a nanny, both age 3, fed and watered, on good grass. Run 7 days with no carnivores.
- **Metrics:** (1) Day of the first birth (3 days after the gate opens). (2) Mean litter size (2 goats, 3.5 pigs over many seeds). (3) A kid's mean distance from its mother (≤ 2.2 m most of the time). (4) Reserve: births per day as the count nears wild_most (pace falls to 0).
- **Staging:** dinotest "she has her kids", "a kid is suckled: no hunger or thirst of its own", "a kid keeps by its mother", "a pair is enough to breed"; `--stockrun`.

### 129. `stock-old-age`
- **What:** Life = rand(life[0], life[1]) days, drawn at setup: goats 24-36, pigs 15-20. A hand-released reserve animal adds its starting age of 3. At age ≥ life the kernel sets `RF_OLD` and it dies "died of old age" (`aged` += 1). That causes no scare. Over the last 20% of life its vigor falls to 0.6.
- **Code:** `stock.gd:370`, `:580-582`; `livestock.gd` `release_grown` `:590-600`, `died` `:643-645`; `animals.zig:1196-1199`, vigor `:1477-1486`.
- **Modes:** all.
- **Scenario:** A goat with `age` = life - 0.01.
- **Metrics:** (1) Dies within 0.01 day (about 5 s), cause "died of old age". (2) Speed at 90% of life (lerp to 0.8 x). (3) The herd does not bolt.
- **Staging:** dinotest "died of old age"; `--stockrun` prints old age deaths per day.

### 130. `stock-pig-scavenge`
- **What:** A pig without a mother, with `_hold` ≤ 0 and hunger > `SCAVENGE_FROM` 0.3 (or already SCAVENGE), looks every 2 s for the nearest carcass in its region within `SENSE` 32 m.
  - It takes a goat's carcass, or a dinosaur's carcass with no living dinosaur within `CARRION_CLEAR` 10 m. It never takes a pig's carcass (NO_PIGS).
  - It walks there, to its own side, trotting if hunger > 0.8.
  - At the carcass (within 2 m + girth) it eats: kg = min(hunger, days/0.25) x `SCAVENGE_KG` 8; hunger falls by kg/8. It stops at hunger ≤ 0.05.
- **Code:** `stock.gd:60-61, 92`, `:719-751`, `scavenge` `:1048-1050`; `carcass.gd` `nearest` `:74-110`.
- **Modes:** all.
- **Scenario:** A pig at hunger 0.6 with a dead Edmontosaurus 20 m away, (a) alone, (b) with a living raptor standing at it.
- **Metrics:** (1) Seconds to start eating (a). (2) Meat taken until full (0.6 x 8 = 4.8 kg). (3) In (b): never approaches within 10 m while the raptor stays.
- **Staging:** herd_test `_scavenge` (`:620`) "pigs scavenge a dinosaur's carcass".

### 131. `wild-livestock-catch`
- **Wild animals.** An animal is wild when it lives outside any exhibit (`is_wild`): escapees, feeder animals let out in the open, or reserve stock. `wild_near` counts them through the kernel.
- **Catch jobs.** In a park the rangers take catch jobs (`Staff._catch_jobs`):
  - one for each animal the player points out (`request_catch`);
  - one for each carnivore exhibit at or under its low limit (`needy`), taking the wild animal nearest the exhibit, grown ones first.
- **The catch.** The jeep drives to within `CATCH_REACH` 7 m, works 3 s (it starts over if the animal moved over 14 m), removes the animal, drives to the exhibit (`exhibit_cell`) and lets it out there.
  - Darting or treating a dinosaur comes first: catching jeeps are called off.
- **Reserve stocking.** `Wildlife.stock_island` releases two goat herds of `STOCK_GOATS` 10 and two pig herds of `STOCK_PIGS` 8 (`--livestock=G,P`; `--stockx=N` repeats it). `release_grown` alternates sexes and sets age 3 (able to breed).
- **Code:** `livestock.gd` `is_wild` `:283-284`, `wild_near` `:288-291`, `wild_nearest` `:296-309`, `needy` `:325-330`, `best_exhibit` `:334-343`, `release_grown` `:590-600`; `staff.gd` `request_catch` `:841-847`, `_catch_jobs` `:911-940`, `_recall_catchers` `:942-`; `vehicle.gd:23`, `_process_catch` `:1100-1137`; `wildlife.gd:121-122`, `stock_island` `:246-`; `main.gd:2663-2668`.
- **Modes:** park (catch); reserve (stocking).
- **Scenario:** A carnivore exhibit below its low limit, one ranger station, and a wild goat 80 m outside.
- **Metrics:** (1) Seconds from need to catch job. (2) Seconds to deliver. (3) The goat's region afterward equals the exhibit, and wild_count falls by 1.
- **Staging:** dinotest "rangers can be sent for a wild goat" (`dino_routine_test.gd:1124-1185`).

---

# M. Carcasses

One rule for every carcass, `Carcass.rot(c, dt, keep_days, crowd, vulture_kg)` (`carcass.gd:58-66`):
- **Spoiling.** `_dead_time += dt x crowd`.
- **Vultures.** While `lonely`, `vulture_t` grows. Past `vulture_wait` = `VULTURE_WAIT` 30 + (number x 37) % `VULTURE_STAGGER` 31 (30-60 s), vultures take `vulture_kg x dt`. When it is not lonely, `vulture_t` resets to 0.
- **Gone.** It is gone at meat ≤ `GONE` 0.05 kg, or once `_dead_time` > DAY_LENGTH x keep_days.
- **Lonely** means no living animal (dinosaur or stock) within `VULTURE_CLEAR` 6 m. It is checked once a second (`Livestock._watch_carcasses`, `livestock.gd:788-800`, `_left_alone` `:803-804`).
- **Drawn birds.** 1-2 are drawn (`vulture_count`, `carcass.gd:50-51`; `Livestock.VULTURES` 2).

### 132. `dino-carcass-rot`
- **Meat.** A dead dinosaur carries meat = weight x `MEAT_SHARE` 0.5 (`full_meat`).
- **Keep time.** It keeps `spoil_days`: 0.75 day (360 s) in a park; in a reserve min(3, 0.75 + weight x 0.5/1000) days.
- **Crowd factor.** In a reserve it spoils at `CROWDED_ROT` 0.25 pace while animals are near (not lonely).
- **Vultures.** Only in a reserve: the dinosaurs' `lonely` flag is set only when `Game.reserve`, so a park dinosaur carcass never loses meat to vultures. There they take `VULTURE_KG` 4 kg/s once it has lain alone 30-60 s.
- **Removal.** No staff remove carcasses. Hunters and pigs eat them in kg (`Carcass.take`).
- **Code:** `carcass.gd:18-23, 39-42, 46-51, 58-66`; `dinosaur.gd` `VULTURE_KG`/`CROWDED_ROT` `:195-196`, `spoil_days` `:200-203`, `full_meat` `:206-208`, `die` `:4320-4342`, rot call `:1259-1267`; `livestock.gd` `_watch_carcasses` `:795-800` (dinosaurs, reserve only), `_census` bodies `:756-769`.
- **Modes:** all; vultures and crowd slowing are reserve only.
- **Scenario:** Kill a grown Edmontosaurus (about 3,000-4,000 kg; read `weight_kg()`) on open ground. (a) Park, left alone. (b) Reserve, left alone. (c) Reserve with a living animal standing 3 m away.
- **Metrics:** (1) Starting meat (weight x 0.5). (2) (a) seconds until removed: 360 s, with full meat to the end. (3) (b) seconds until vultures start (30-60 s, from `number`), and kg lost per second (4). For a 3,500 kg animal (1,750 kg of meat) about 440 s plus the wait, unless the keep time (0.75 + 1.75 = 2.5 days) is shorter. (4) (c) no vulture loss, and spoil time x 4.
- **Staging:** `--reserve --stock=vultures` (`main.gd:2644-2662`) lays bodies with the vulture timer preset. dinotest's carcass checks.

### 133. `stock-carcass-rot`
- **Meat and keep time.** A goat's or pig's carcass carries full_meat = meat x lerp(0.2, 1, growth): goat 45, pig 90; a starved one has x 0.6. It keeps `SPOIL_DAYS` 0.5 day (240 s), crowd 1.
- **Vultures.** They take `VULTURE_RATE` 1.5 kg/s, only when lonely. A stock carcass is lonely only outside any exhibit (`region >= 0` and not an exhibit, `livestock.gd:793`), in every mode.
- **Kills and counts.** A carnivore that killed it eats it (the hunter's `TO_FOOD`, `_food_kind` "goat"). Pigs may eat goat carcasses (130). Kills mark dread (125) and scare within 30 m (115).
- **Code:** `stock.gd:58-59`, `rot` `:528-530`, `full_meat` `:410-411`, `_perish` `:489-499`; `livestock.gd` rot loop `:463-471`, `died` `:638-665`.
- **Modes:** all; vultures only on wild (non-exhibit) ground.
- **Scenario:** A goat shot in the open, left alone, versus inside an exhibit.
- **Metrics:** (1) Open: seconds to the first vulture meat taken (30-60). (2) Seconds until gone (45 kg / 1.5 = 30 s after the wait, so 60-90 s in all). (3) In an exhibit: lies the full 240 s with full meat.
- **Staging:** dinotest "vultures strip a carcass left alone in the wild (%.0f kg in 12 s)", "and it is gone within a minute".

---

# N. The owner as prey

Files: `player.gd` = `scripts/entities/player.gd`, `campfire.gd` = `scripts/entities/campfire.gd`, `guard.gd` = `scripts/entities/guard.gd`, `water_habitat.gd` = `scripts/entities/water_habitat.gd`.

### 134. `owner-hunted-land`
- **When it starts.** In its `_decide`, any carnivore with growth ≥ 0.4 that is not already hunting checks the owner (`_hunt_owner`) before anything but drinking at thirst > 0.85.
  - **Notice range.** `OWNER_NOTICE` 22 m; `OWNER_HUNGRY` 45 m if hunger > 0.3 or it is a night pack. The range is halved while dozing and divided by `Player.NIGHT_SEEN` 0.65 for a nocturnal species in the dark.
  - **Exposed.** The owner must be `exposed()`: walking on foot, not in a hut, not `_spared`.
  - **Notice test.** `noticed_by(eye, reach)`: in a park simply dist ≤ reach; in a reserve see 136.
  - **Valid prey.** He must be within `Player.outran()` (60 m in a park, 110 m in a reserve), in its own region (or the water rule, 135), not within `Guard.SHIELD` 12 m of a security guard, and in a reserve not within a lit campfire's guard (138).
- **The hunt.** State HUNT, and `hunted_by` warns him.
  - In a reserve, beyond `OWNER_MENACE_FROM` 14 m it first stands roaring for `OWNER_MENACE` 1.5 s.
  - It repaths every 0.7 s.
  - The bite: `can_bite` reach = 3.4 x size + 1.2 m on clear ground. Damage = attack x lerp(0.4, 1, growth) x dt / `OWNER_HP` 60 off his health.
  - In modes with `hunts_give_up` (reserve, mission), a chase not won in `Wildlife.CHASE` 32 s is dropped, with `HUNT_REST` 45 s.
  - He heals after 6 s unhurt (`HEAL_AFTER`), from 0 to full in `HEAL_TIME` 90 s.
- **Downed.** The hunter's hunger falls 0.25. In a park the paramedics take him to the nearest clinic (`_mauled`): health 0.5, $2,500 `MAUL_BILL` charged as "Medical", and `SPARED` 45 s in which nothing hunts him. In survival modes he dies.
- **Code:** `dinosaur.gd:2476-2481` (constants), call `:1907`, `_hunt_owner` `:2565-2594`, `_start_owner_hunt` `:2597-2613`, menace `:2616-2617`, `_valid_prey` `:2626-2656`, HUNT act `:3899-3931`, `can_bite` `:3963-3967`, `bite` `:3971-3976`, `chase_spent` `:2499-2507`; `player.gd:36-51` (OWNER_HP, HEAL, SPARED, MAUL_BILL, OUTRAN), `exposed` `:1934-1935`, `take_damage` `:2083-2107`, `_downed` `:2115-2121`, `hunted_by` `:2125-2130`, `_mauled` `:2134-2155`; `wildlife.gd:90-91`.
- **Modes:** all (park: walk mode).
- **Scenario:** A grown Velociraptor (hunger 0.5) 30 m from the owner standing in its own region (park: inside the exhibit in walk mode).
- **Metrics:** (1) Seconds to HUNT (≤ 1 think in a park; in a reserve 1.5 s roar first). (2) Seconds from hunt to first bite. (3) Seconds from first bite to downed (OWNER_HP 60 / (attack x dt): about 4 s for a grown raptor per the comment). (4) Park: bill 2500 charged, and no re-hunt within 45 s. Reserve: the chase dropped at 32 s if he stays ahead.
- **Staging:** `--demo --preytest` (`guest_tests.gd:891-960`) prints PREYTEST with hunted, warned, bitten, safe at the wheel, safe across a fence, knocked down, at the clinic, bill paid, let go, spared. In a reserve: `--reserve --stock --speed=8 --survivalprobe=TRIALS[,STANCE]` (`survival_probe.gd`) prints SURVPROBE lines (`hunted_at`, `died`, `by`, `night`) and a summary (deaths, median first hunter).

### 135. `owner-hunted-water`
- **Who follows him.** A hunter whose region touches the water he swims in (`owner_touches`) keeps after him. A swimmer (Deinosuchus, Spinosaurus) swims after him. A wader goes in as deep as it wades (`to_owner_water`, `step_chase`).
- **Speed.** `_chase_speed`: run x lerp(0.6, 1, growth) x (0.6 if sick) x vigor. In deep water a swimmer goes x `CHASE_SWIM` 0.75. A wader goes x lerp(0.85, 0.35, depth / wade depth).
- **Planning.** It plans every `CHASE_PLAN` 0.5 s, over at most `CHASE_CELLS` 1200 cells and a flood of `OWNER_FLOOD` 1500 cells around him. From the water it looks for him every `OWNER_LOOK` 0.5 s.
- **Waiting.** A hunter that cannot get within a bite waits `BANK_WAIT` 30 x (1 + hunger) s at the nearest point, then gives up. It then leaves him alone in the water for `BANK_SNUB` 60 s (`snub`).
- **Lurking ambusher.** A lurking Deinosuchus surges at him on its bank (see 45, `deinosuchus-ambush`).
- **Played animal.** A swimming played Stock counts as prey too (`player_prey`).
- **Code:** `water_habitat.gd:770-784`, `owner_touches` `:804-`, `to_owner_water` `:862-`, `begin_chase` `:888`, `chasing` `:908`, `end_chase` `:922`, `_give_up` `:945-952`, `_chase_speed` `:1049-1058`, `step_chase` `:1062-` (wait `:1098-1102`), `_look_for_owner` `:1141-`; `dinosaur.gd:2578-2579` (snub), `:2622-2623` (`player_prey`), `:2640-2643` (water rule), `:3925-3929`.
- **Modes:** all.
- **Scenario:** (a) The owner swimming 15 m out in the predators' pool with a Deinosuchus on the bank. (b) The same with a grown Velociraptor (cannot swim). (c) Reserve lake and sea.
- **Metrics:** (1) (a) seconds to the bite in water. (2) (b) the raptor's deepest point (≤ wade depth), nearest approach, and seconds waited before giving up (≈ 30 x (1 + hunger)). (3) (b) no re-hunt for 60 s while he stays in the water. (4) Plan cost in ms (the test notes it).
- **Staging:** `swim_prey_test.gd`: `--demo --swimpreytest`, `--reserve --swimpreytest` print SWIMPREYTEST PASS with notes ("croc in the pool bit after %.1f s", "raptor waited %.0f s at %.1f m", "tyrannosaur bit after %.1f s"). Helpers: `_put_owner` `:194`, `_until_bite` `:203`, `_run` `:226`, `_run_reserve` `:428`.

### 136. `owner-stealth`
- **When it applies.** Only with the `stealth` rule (reserve, mission). In a park `noticed_by` is dist ≤ reach.
- **The noticed_by test**, in order:
  1. Smelled (whatever his stance) within reach x `Wind.SCENT` 0.85 x `Wind.scent(source, nose)`: full straight downwind in a full wind, nothing outside a cone of cos 0.5.
  2. Otherwise r = reach x `stealth()`. He is not seen beyond r and always seen within 0.3 x r. Between those he is seen if dist < r x `map.sight(from, eye)`: trees and rises cut the line.
- **stealth().** `STANCE_SEEN` [1, 0.55, 0.3] for stand, crouch and prone. Then x 1.4 running, x 1.1 walking, x 0.85 still. In the dark, x `TORCH_SEEN` 1.3 with the torch on, else x `NIGHT_SEEN` 0.65.
- **Range limits.** Ranges beyond reach x `STEALTH_MOST` 1.4 are never checked.
- **Speeds.** Crouched 1.1 m/s, prone 0.45 m/s.
- **Who uses it.** Hunters (134) and the wary herbivores and livestock (103, 127).
- **Code:** `player.gd:53-65`, `stealth` `:491-503`, `noticed_by` `:509-522`; `world/wind.gd:14-15`, `scent` `:48-`; `dinosaur.gd:2586-2591`.
- **Modes:** reserve, mission.
- **Scenario:** A grown Allosaurus (hunger 0.5, reach 45 m) at 10, 20, 30, 40 m; the owner standing, crouched or prone, by day and at night, torch on or off, wind across.
- **Metrics:** (1) The largest distance at which it hunts, by stance (45 x 0.85 = 38 m standing still, 21 m crouched, 11.5 m prone; 0.3 x r always seen). (2) The same at night (x 0.65) and with the torch (x 1.3). (3) A downwind animal at 20 m smells him prone (1 or 0).
- **Staging:** `wild_test.gd` `_scent` (`:101-121`): "lying still he shows from under 20 m", "an animal 20 m downwind smells him lying still", "one upwind does not". `--survivalprobe=TRIALS,crouch|prone` compares deaths.

### 137. `night-raptor-pack`
- **Who counts as a night pack.** `night_pack()`: reserve, dark, a nocturnal species (ECO "night": Deinonychus), carnivore, ECO herd ≥ `PACK_LEADS` 4, growth ≥ 0.4.
- **Notice.** A night-pack animal notices the owner at `OWNER_HUNGRY` 45 m whatever its hunger, divided by 0.65 in the dark (69 m), then x stealth.
- **Rally.** The one that finds him rallies (`_rally`) every band mate within `Wildlife.PACK_REACH` 60 m that is a night pack, not busy (hunting, fighting, sleeping, fleeing or eating) and for whom he is valid prey. Each is set to HUNT him. He hears "a Deinonychus pack is hunting you!"
- **Circling.** A lit fire within `Campfire.GUARD` 9 m does not stop them. They circle it at `CIRCLE` 13 m, at `CIRCLE_TURN` 0.18 rad/s (clockwise by number parity), repathing every 1.2 s, trying `CIRCLE_TRIES` 6 places for a reachable cell. The chase clock does not run. Every 60 s he hears "They circle the fire. Keep it burning."
- **Ending.** Once the fire is out, or a hunter's hunger reaches `STARVING` 0.9, they come in. At daybreak the fire keeps them off again (not a night pack).
- **Code:** `dinosaur.gd:2483-2493`, `night_pack` `:2509-2510`, `_rally` `:2513-2529`, `_circle` `:2533-2559`, `_hunt_owner` reach `:2580-2583`, act `:3909-3910`; `campfire.gd:20-21`, `guards` `:140-`; `wildlife.gd:72, 934`.
- **Modes:** reserve, mission.
- **Scenario:** Night (`--reserve --night`). A band of 4 grown Deinonychus within 30 m of each other, 40 m from the owner who stands by a lit fire. Then let the fire burn out.
- **Metrics:** (1) Pack members hunting within 1 s of the first noticing (4 of 4). (2) The mean distance from the fire while it burns (13 ± 3.5 m), and owner health unchanged. (3) Seconds from fire out to first bite. (4) By day the same pack ignores him at the fire.
- **Staging:** `wild_test.gd` `_pack` (`:439-482`): "by night the raptors are a pack on the hunt", "the one that finds him brings the pack (%d of 4)", "on a ring round it (%.1f m)", "and do not come in while it burns", "the fire out, they come", "at daybreak the fire keeps them off again".

### 138. `campfire-guard-shield`
- **Campfire** (reserve). A lit fire with fuel (`FUEL_PER_WOOD` 120 s a piece, `FUEL_MOST` 600) guards him within `GUARD` 9 m from every hunter with hunger < `STARVING` 0.9, except a night pack (137). `_valid_prey` fails while he is there.
- **Security guard** (park and wherever staff exist). No dinosaur takes the owner or a guest within `Guard.SHIELD` 12 m of a security guard (`Staff.guard_near`).
- **Code:** `campfire.gd:18-21`, `near` `:126-`, `guards` `:140-`; `guard.gd:9, 21`; `dinosaur.gd:2635-2638` (owner), `:2649-2650` (guests).
- **Modes:** campfire: reserve and mission. Guard: park (security staff).
- **Scenario:** (a) Reserve by day: the owner at a fire, a hungry (0.5) Allosaurus 30 m away, then hunger 0.95. (b) Park: a loose raptor and the owner standing 8 m from a guard.
- **Metrics:** (1) (a) hunts while the fire burns: 0 at hunger 0.5, hunts at 0.95. (2) (a) seconds from the fuel running out to the hunt. (3) (b) no hunt within 12 m of the guard; hunts at 15 m.
- **Staging:** `wild_test._pack` "by day the fire keeps a raptor off him"; `security` tests for guards (`docs/concepts/staff.md`, Park security).

---

# O. Moby (the giant)

File: `titan.gd` = `scripts/entities/titan.gd`. Its RNG is `Titan._rng` (seeded from `Sim.seed_of("titan")`).

### 139. `moby-visit`
- **Odds and timing.** Each morning (`_on_day`), if it can come (rule `giant`, park only; not once the story has begun; the map has an entrance), there is a `CHANCE` 0.001 that it is due at rand(0.08, 0.5) x 480 s into the day.
- **Arrival.** It arrives from an empty cell (`_empty_cell`) more than 60 m from the nearest building. It roars and posts an alert.
- **Caps.**
  - Dinosaurs killed: `_dino_cap` = clamp(others / 3, 1, `MAX_DINOS` 4).
  - Fences flattened: `_fence_cap` = max(`MIN_FENCES` 24, fence edges x `FENCE_SHARE` 0.2).
  - Buildings broken: `MAX_BUILDINGS` 5. Guests struck: `MAX_GUESTS` 8.
- **Stay.** It leaves (LEAVING, back to `origin`) once `STAY` 100 s have passed since it reached the park, or `LIMIT` 260 s in all.
- **Movement.** Walking: `RUN` 11 m/s x clamp(1.2 - |turn offset|, 0.25, 1); x 0.75 when leaving; x 0.8 once below half health. It turns at `TURN` 1.1 rad/s and accelerates at 9 m/s². It roars every 14-24 s.
- **Health.** `MAX_HEALTH` 12,000; only the helicopter's gun hurts it. Its body lies `LIE` 14 s. Killing it does not stop it coming back.
- **Code:** `titan.gd:19-39`, `can_come` `:101-104`, `_on_day` `:107-111`, `summon` `:115-157`, `sim_tick` `:239-291`, `_walk` `:323-339`, `_roar` `:342-346`, `take_damage` `:530-`.
- **Modes:** park only (`giant`).
- **Scenario:** `--demo --speed=4 --titantest`, or `--titan[=X,Z[,H]]` to summon at once. A seeded park with a known number of dinosaurs and fence edges.
- **Metrics:** (1) Seconds from summon to LEAVING (≤ 260; stay 100 after arrival). (2) Top speed (< 11 x 1.2). (3) Visits per 1,000 simulated days (about 1; impractical: use summon). (4) Seconds of gunfire to kill it (test: 30-120 s on target).
- **Staging:** `titan_test.gd` (`:29-148`) prints TITANTEST PASS: "gone within the time limit", "turned for home in time", "never faster than its run", "a significant amount of shooting to kill".

### 140. `moby-rampage`
- **Target choice** (`_pick`):
  - First, the nearest fence edge of an exhibit holding a non-loose tyrannosaur that it has not opened yet ("pen").
  - Otherwise a random pick from ["fence"] + 2 x "dino" (if under the cap and any non-tyrannosaur exists) + 2 x "building" (under the cap and one can break) + "guests" (under the cap and guests exist).
  - It keeps after "dino" prey every 1 s (`_follow`).
- **On reaching a pen** (`_open_pen`): it tears every fence of that exhibit within `FOOT` x 2.4 = 7.2 m, so the tyrannosaur is freed (`tally.freed`).
- **Trampling** every 0.2 s (`_trample`), over cells within `FOOT` 3 m:
  - Fences and trees within `TREAD` 1.8 m go down (fences up to the cap).
  - Breakable buildings are broken (closed until repaired; they still stand).
  - Non-tyrannosaur dinosaurs within FOOT + girth x 0.5 are killed outright (`take_damage(1e6)`), up to the cap.
  - Other dinosaurs within 45 m, not fleeing or asleep, flee from it with p 0.2 each 0.2 s step.
  - Guests within FOOT x 0.8 are struck, up to 8. Guests within `SCARE` 50 m run for the gate (`scares`).
- **Tyrannosaurs** are never trampled or targeted as prey.
- **Code:** `_pick` `:351-395`, `_nearest_prey` `:398-408`, `_a_building` `:411-416`, `_follow` `:420-425`, `_reached` `:428-437`, `_open_pen` `:440-453`, `_trample` `:456-506`, `scares` `:96-97`.
- **Modes:** park.
- **Scenario:** The showcase park with a tyrannosaur exhibit; summon at a fixed cell with a fixed `_rng` seed and run until it is gone.
- **Metrics:** (1) Tally: fences, trees, buildings, dinosaurs killed, guests struck, freed (test bounds: fences ≤ cap + 12; dinosaurs killed 1 to 4 and none a tyrannosaur; buildings 1 to 5; guests ≤ 8). (2) Seconds to open the tyrannosaur pen. (3) Share of dinosaurs within 45 m that flee within 2 s (1 - 0.8^10 ≈ 0.89).
- **Staging:** titan_test checks "the tyrannosaur's exhibit torn open", "the tyrannosaur spared", "some of the other dinosaurs killed (%d)", "some buildings broken down (%d)", "guests struck within the limit (%d)", "guests run from it".

---

# P. Missions

File: `missions.gd` = `scripts/missions.gd`. Missions run with `Game.reserve` true, so the reserve's rules apply (hunts give up, wary game, stealth, nights).

### 141. `mission-played-animal`
- **Starting.** `AnimalControl.start(kind, cell)`:
  - A dinosaur is spawned grown as a `PlayedDinosaur` with `DF_CONTROLLED`. The kernel skips its hunger and thirst clock (`animals.zig:2161-2165`) and treats it as always due (`reserveBusy` `:2223`).
  - A goat or pig comes from `release_grown`, with `SF_CONTROLLED`; the kernel skips its senses after age and growth (`animals.zig:1208`).
- **Needs.** The played body's needs step in `Survival.tick_animal`:
  - Stock: hunger and thirst over 1.5 days each; starve 2 days; parch 1 day; heal 1 day.
  - Dinosaur: its own `meal` and thirst rate; starve `D_STARVE`; parch 90 s; heals in 240 s while hunger and thirst are under 0.7.
- **Actions.** The bite or gore lands at jaw closure (`IMPACT` 0.34 of the bite). Drinking takes `DRINK_S` 1.2 s and a mouthful `MOUTHFUL_S` 2 s; the bite period comes from the model's hunt style (default 0.8).
- **Prey and outcome.**
  - "pig": hunters see the pig as ordinary livestock on land. In the water it is prey through `_hunt_owner` (player body is a Stock in water). The mission is won at one full day (480 s) alive.
  - "rex": the owner (`MissionOwner`) hides crouched 50-10 m off in tree cover. He runs (stand, `RUN_SPEED`) when the rex is within 18 m, or within 34 m while resting after a shot. Otherwise he shoots (`use_held`) when it is within 40 m and in sight, every 2.5 s. The mission is won when he is dead.
- **Code:** `animal_control.gd:26-28`, `start` `:231-266`, `steer_stock` `:338-`; `survival.gd:60-82`; `mission_owner.gd` `create` `:11-31`, `_hiding_place` `:34-`, `evade` `:57-82`, `_away` `:85-101`; `missions.gd:78-89`, `sim_tick` `:321-344`, `_enter` `:455-503`; `dinosaur.gd:2565-2576`.
- **Modes:** mission.
- **Scenario:** `--mission=pig --speed=4 --missiontest` and `--mission=rex --speed=4 --missiontest`, with the player's input scripted (or idle).
- **Metrics:** (1) Pig left idle at the start: seconds survived and the killer's species. (2) Played pig hunger after 240 s (240/720 = 0.33). (3) Rex: shots fired by the owner per minute while the rex is within 40 m; distance he keeps.
- **Staging:** `run_all.sh` rows `pigmission`, `rexmission` (MISSIONTEST PASS); `animal_control_test.gd`.

### 142. `mission-herds`
- **Placement.** `MissionHerd.populate` places fixed head counts on the start's own land (region):
  - Shore-loving species (`SPECIES.shore`) go on the region's drinking shore first.
  - Each animal is at least `CLEAR_CELLS` 24 cells (48 m) from the start and `GAP_CELLS` 4 cells (8 m) from the others, from a seeded start index (`Sim.seed_of("mission", [id])`).
  - Each is released with `Wildlife.release`, so it joins reserve bands and behaves as in a reserve.
  - In "pig" each hunter starts at hunger ≥ `Wildlife.OPPORTUNE` 0.25.
- **Missions:**
  - "cull" (128 cells, seed 8): deinosuchus 2, spinosaurus 1, quetzalcoatlus 2, deinonychus 4, allosaurus 2, tyrannosaurus 1. It is won when `remaining()` (living carnivores, `Dinosaur.hunters()`) is 0. 55 spare rounds.
  - "rex": thescelosaurus 3.
  - "pig": deinosuchus 5, spinosaurus 4, deinonychus 13, allosaurus 7, tyrannosaurus 3 (32 carnivores).
  - "stray" and "summit": `stock_island` (two goat herds of 10, two pig herds of 8, avoiding the start and the goal). "stray" also releases the collared Quetzalcoatlus Jessica 170-260 m away with hunger and thirst 0.05. The rangers come 120 s after she is darted asleep. Carnivores go for an animal that is asleep.
- **Code:** `mission_herd.gd:6-7, 10-29, 34-50, 53-58`; `missions.gd:59-89` (definitions), `setup` `:156-182`, `_setup_stray` `:209-219`, `_stray_step` `:347-371`; `wildlife.gd:80`.
- **Modes:** mission.
- **Scenario:** Each mission started headless with the player idle (no input) for a fixed number of ticks. Record the animals' states.
- **Metrics:** (1) Per species, the count alive after 1 game day with the owner idle and safe (`--missiontest` with god mode, or the owner moved off the island). (2) "pig": seconds until the first hunter targets the played pig. (3) "stray": seconds after darting until the first carnivore hunts Jessica, and whether she survives the 120 s. (4) "cull": hunter kills of each other or of stock per day.
- **Staging:** `run_all.sh` rows `missiontest`, `straytest`, `cullmission`, `rexmission`, `pigmission` (`--mission=ID --speed=4 --missiontest`, MISSIONTEST PASS).

---

# Multi-day outcome metrics for seeded runs

The single-behavior scenarios above catch local regressions. These whole-world runs catch the combined effect: populations drifting, a species dying out, kills or births stopping. Run each one with the same seeds and island in 0.3.1 and 0.4.0, and compare the per-day series, not single days.

## Seeds and settings

- Reserve: `--rng=SEED` (all generators that follow `Sim.seed_of`; `_run_seed`, `main.gd:3078-3080`) and `--seed=ISLAND` (the island). Use island 7, seeds 1-8, 40 days.
- `--nodraw` (`main.gd:2309`, headless only) gives the same lines about a quarter faster.
- Every flagged headless run uses run seed 12345 unless `--rng` is given (`main.gd:3071-3077`).
- Use `--fixed-fps 60` and the same `--speed` in both builds. 0.3.1 steps the tick by game time, so speed should not change results, but keep it equal to avoid a confound.

## 1. Nature reserve: the main ecology run

Command, one seed (`main.gd:2692-2759`):

    godot --headless --path . --fixed-fps 60 -- --reserve --stock --speed=8 --reserverun=40 --rng=SEED --seed=7 --nodraw

Batch (`tools/test/reserve_runs.py`) runs the seeds side by side and writes `summary.md` and `days.csv`: per day the mean, min and max of herbivores, carnivores, livestock and every species; extinctions by run and day; kills by hunter and losses by prey.

    python3 tools/test/reserve_runs.py --days 40 --seeds 1-8 -j 4 --island 7 --out /tmp/runs

- `--stock` stocks the island with two goat herds of 10 and two pig herds of 8 (`Wildlife.stock_island`, `main.gd:2663-2668`). `--livestock=G,P` changes the herd sizes; `--stockx=N` stocks N times.
- `--reserverun` sets `Wildlife.log_deaths` and connects a per-day printer to `Game.day_started`. The day's row is `Wildlife.history[-1]`, closed by `_close_day` (`wildlife.gd:1700-1729`, reserve only; `HISTORY_DAYS` 120 kept, `:120`).

Lines printed each day (N = the day just ended):

| Line | What it holds | Source |
|---|---|---|
| `KILLS day=N kill_<hunter>=n ... lost_<prey>=n ...` | Kills by hunter species and losses by prey species (goat and pig included). Keys are cut to 9 characters, so `kill_tyra`, `lost_goat`; Deinosuchus prints as `croc`. | `main.gd:2700-2711`; `Wildlife.note_kill` `wildlife.gd:1310-1316` (reserve only), called from `Stock.take_damage` `stock.gd:482-484` and the dinosaur kill paths |
| `BLOCKS day=N <sp4>:<reason>=n` | For each grown female dinosaur, the first word of why she is not breeding (`ok` if nothing blocks it) | `main.gd:2713-2724`; `Wildlife.breeding_block` `wildlife.gd:948-` |
| `PAIRS day=N sp#num:bBAND/SIZE:mDISTm[=|x][B]` | For grown females of tyrannosaur, spinosaur, allosaur and deinosuchus: band, band size, distance to the nearest grown male, whether he is a band mate, whether he is beaten | `main.gd:2725-2739` |
| `RESERVE day=N herb= carn= stock= born= died= (cause=n ...) eggs= herds= prey=Nd trees=today/total (forest) \| sp4=n ... \| Ns` | The census, births, deaths by cause, eggs lying, bands, prey-days, trees browsed to death today and in all, per-species counts, wall seconds | `main.gd:2744-2747`; `census` `wildlife.gd:1686-1697`, `eggs` `:404`, `prey_days` `:1095-` (refreshed every `PREY_EVERY` 20 s), `forest_text` `:1473-` |
| `DEATH <species> <cause> age=D grown=G m/f by=<reason>` | Every dinosaur death as it happens | `wildlife.gd:1318-1333` |

Death causes:
- Dinosaurs (`note_death`, `wildlife.gd:1318-1330`): `killed` (reason begins "killed by" or "a fight"), `starved` ("starvation"), `thirst` ("dehydration"), `old age`, `shot`, else `other`.
- Goats and pigs (`note_stock_death`, `:1337-1348`): `killed`, `starved`, `thirst`, `old age`, `shot`.
- Both add to `died_today`, which is printed as `died_<cause>` in the row and in the RESERVE line's parentheses. The dinosaur and stock deaths are summed together: use the DEATH lines for dinosaurs only.

Gaps to fill in a harness (read the objects directly, once per game day or once per second):
- **Goats and pigs per kind.** The RESERVE line's per-species part loops only `Game.SPECIES`, so goats and pigs show only as `stock=`. The row has `goat` and `pig` (`census`); read `Game.wildlife.history[-1]["goat"/"pig"]` or `Game.livestock.count("goat")`.
- **Births by species.** `born` is a total (dinosaur hatchings plus `Livestock.birth`, `livestock.gd:632-633`). For livestock alone use `Game.livestock.born` (cumulative); for dinosaurs, the difference.
- **Carcasses lying.** `Game.livestock.carcasses.size()` (goats and pigs) and `Game.livestock.bodies.size()` (dinosaurs with meat), both refreshed once a second (`_census`, `livestock.gd:756-769`), plus their meat sums.
- **Starvation and thirst.** From `died_starved`/`died_thirst` (both kinds together), the DEATH lines (dinosaurs), and `Game.livestock.starved` (cumulative goats and pigs starved; thirst only via `lost`, which resets each day, `livestock.gd:646-651`).
- **Pasture.** `Game.livestock.bare_patches(0.25)` (patches under a quarter of their grass) and `Game.wildlife.trees_died`.
- **Herds.** `Game.wildlife.bands.size()` (dinosaur bands, printed as `herds=`), livestock herds = distinct `Livestock._band_key` over the living (as `--stockrun` counts them), and `Game.livestock.splits`.
- **Escapes.** Not applicable in a reserve.

Per-dinosaur trace: `--watch=SPECIES` prints a WATCH line for every living animal of one species twice a game minute (`main.gd:2681-2691`): day, time of day, number, sex, hunger, thirst, health, state. Use it to find why a species dies out.

Danger to the owner: `--reserve --stock --speed=8 --survivalprobe=TRIALS[,stand|crouch|prone]` (`survival_probe.gd`) prints a `SURVPROBE trial=` line (first hunter time, death, killer, night) per trial and a summary (deaths, hunted, median first-hunter seconds).

Recommended per-day comparison table (each seed, each day; then mean and min/max across seeds):
- herbivores, carnivores, goats, pigs, and each species;
- born (total), dinosaur hatchings, livestock births;
- dinosaur deaths by cause, and livestock deaths by cause (from the counters above);
- kills by hunter species, losses by prey species;
- eggs lying, dinosaur bands, livestock herds;
- prey-days;
- trees died (today, total), bare patches;
- carcasses lying at day's end;
- the first day each species hits 0 (extinction day).

Flag a regression when a 0.4.0 series leaves the 0.3.1 min-max band across seeds for 3 or more consecutive days, or an extinction appears or disappears in more than one seed.

## 2. Parks

`--demo` is a free showcase park (feeders, carnivore and herbivore exhibits, staff). `--scratch` is a bought starter park.

    godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --simtest=72000 --dinos --forest --exhibits

- `DAY` line (`main.gd:5067-5072`, every day): `dinos=` alive, `species=` on show, `comfort=` mean, `sick=` count, then the state-name histogram `{state: n}`, weather, `broken=`/`damaged=` fence edges, `returned=` (escapees brought home by rangers, `Staff.returned`, incremented at `jobs.gd:115`), jeeps, and `deaths=` (guest deaths, `Game.visitor_deaths`: loose carnivores and Moby show here).
- `--dinos` (`main.gd:5082-5087`): one line per dinosaur (state, loose, carried, sleep left, home, cell, hunger, health) and per jeep.
- `--forest` FOREST line (`:5073-5075`): trees browsed to death, the forest, patches grazed under 0.25.
- `--exhibits` EXHIBIT lines (`:5041-5049`): per exhibit mark, welfare, visibility, show, animals.

Gaps for a park harness: `Wildlife._close_day` returns early outside a reserve (`wildlife.gd:1707-1708`) and `note_kill` is reserve only. So a park has no per-cause death or kill counts. Poll once a second:
- Dinosaur deaths: record each `Dinosaur` whose `dead` turns true, with `cause_of_death` and `species`.
- Escapes: count `loose` changing false to true (`Dinosaur._update_loose`, `dinosaur.gd:1690-1716`; "has escaped into the park!" is posted then).
- Livestock (cumulative since load): `Game.livestock.released`, `born`, `starved`, `aged`, `shot`, `splits`, `wild_count`, `count("goat")`, `count("pig")`; and kills = livestock deaths whose `cause` begins "killed by".
- Births and eggs: `Game.wildlife` nests and hatchings (breeding runs in parks since 2026-12-13); count new dinosaurs with growth < 0.05.
- Fence breaks by animals: "broke through a fence!" posts (`dinosaur.gd:3956`) and `map.broken.size()`.

Livestock alone, without dinosaurs or weather: `--demo --stockrun=DAYS[,GOATS,PIGS]` (`dino_routine_test.gd:1425-1477`). It removes the demo's livestock, turns the feeders off, releases the herd (default 6 goats and 6 pigs, alternate sexes) on open land, and hand-steps `Livestock._step(0.05)` for each day. It prints a `STOCKRUN day N:` line: goats, pigs, herds, born, old age, starved, hungry (> 0.7), bare patches (< 0.3). Use 30 days: it shows the herd growth curve, splits and grazing-driven starvation without predators.

## 3. Missions and Moby

- Missions: `--mission=ID --speed=4 --missiontest` for `summit`, `stray`, `cull`, `rex`, `pig` (`run_all.sh:362-366`). These are pass/fail. For outcomes, run each mission with the player idle for one game day and record living animals by species, kills, and the time and killer of the played animal or the owner.
- Moby: `--demo --speed=4 --titantest` (one full visit with tallies). Visits are too rare (0.001 a day) to measure by chance: compare the tallies of forced visits (`--titan=X,Z`) over 20 seeds.

## 4. Existing pass/fail tests that cover these behaviors

Run all of them in both builds first. A failing one points straight at a regressed behavior:
- `--demo --behaviortest`, `--demo --herdtest`, `--demo --dinotest`, `--demo --speed=4 --breedtest`, `--demo --speed=4 --foraytest`, `--demo --fishtest`;
- `--reserve --speed=4 --reservetest`, `--reserve --speed=4 --wildtest`, `--reserve --speed=4 --rifletest`;
- `--demo --preytest`, `--demo --swimpreytest`, `--reserve --swimpreytest`;
- `--demo --speed=4 --titantest`, `--demo --seasontest`, `--showcase --speed=4 --nodraw --dinostucktest=7500` (DSTUCKTEST PASS: no dinosaur held more than 60 s), `--demo --containtest`, `--demo --fencestucktest`;
- the five `--missiontest` rows.

The `tools/test/run_all.sh` TESTS table has the exact flags and pass strings.
