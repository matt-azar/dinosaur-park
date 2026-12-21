# Crowd and staff behaviors in Dinosaur Park 0.3.1: a catalog for scripted 0.3.1 vs 0.4.0 comparison

Source: the code of the 0.3.1 worktree `/home/user/g031` (commit 0ac406c5). The parity ledgers were not used. Every number below was read from the file and line cited. Lines marked "drawing only" change only where a person is drawn: they never reach the simulation checksum (`--ticks` / `--rowsum`). Measure them from `draw_pos` after `Visitor._present`, or from the kernel row's PLACEX/PLACEZ.

## File abbreviations

| Abbr | Path (in `/home/user/g031`) |
|---|---|
| V | `scripts/entities/visitor.gd` |
| PS | `scripts/park_sim.gd` |
| G | `scripts/game.gd` |
| GZ | `native/src/guests.zig` |
| GK | `native/src/guest_kernel.zig` |
| UK | `native/src/upkeep.zig` |
| PA | `scripts/entities/party.gd` |
| CR | `scripts/entities/crowd.gd` |
| ND | `scripts/entities/needs.gd` |
| TA | `scripts/entities/taste.gd` |
| SI | `scripts/shop_items.gd` |
| MK | `scripts/marketing.gd` |
| EV | `scripts/events.gd` |
| ST | `scripts/staff.gd` |
| SW | `scripts/entities/staff_walker.gd` |
| CL | `scripts/entities/cleaner.gd` |
| GA | `scripts/entities/gardener.gd` |
| GR | `scripts/world/grounds.gd` |
| GU | `scripts/entities/guard.gd` |
| SE | `scripts/security.gd` |
| SC | `scripts/entities/security_cart.gd` |
| ME | `scripts/medical.gd` |
| MD | `scripts/entities/medic.gd` |
| HE | `scripts/entities/helicopter.gd` |
| JO | `scripts/entities/jobs.gd` |
| SH | `scripts/shifts.gd` |
| CM | `scripts/entities/commuter.gd` |
| SU | `scripts/entities/surveyor.gd` |
| PM | `scripts/entities/park_manager.gd` |
| BA | `scripts/entities/balloon.gd` |
| SEAT | `scripts/entities/seating.gd` |
| VE | `scripts/entities/vehicle.gd` |
| DR | `scripts/entities/drive.gd` |
| BL | `scripts/bus_lines.gd` |
| DI | `scripts/entities/dinosaur.gd` |
| TI | `scripts/entities/titan.gd` |
| PMAP | `scripts/world/park_map.gd` |
| M | `scripts/main.gd` |
| GT | `scripts/guest_tests.gd` |
| CT | `scripts/crowd_test.gd` |
| TT | `scripts/taste_test.gd` |

## Modes

`Game.RULES` (G:1098-1120): `guests`, `staff`, `park_events`, `marketing`, `advisers` = PARK | EXERCISE. `giant` (the tyrannosaur's visits) = PARK only. The reserve and missions have no guests and no crews. Weather (`Events.sim_tick` before the `park_events` check, EV:134-152) runs in all four modes, but only park and exercise have guests to react to it. So "park, exercise" below means: any `--demo`, `--scratch`, `--showcase`, `--load` park, and the exercises. "Park only" means not in exercises.

## Determinism notes that apply to every scenario

- Guest dice: `Visitor.rng`, seeded `Sim.seed_of("guests")` in `ParkSim._ready` (PS:116). Party kinds (`Party.roll`, PA:95), tourist/local (PS:478), the gate (PS:487), setup values (V:514-557), tastes (`Taste.roll`, TA:87) and every guest decision draw from it in order. Pin it with `Visitor.rng.seed = N` right before the scenario (as TT:32 does with 4242).
- Run seed: `--rng=N` (M:3079) changes every `Sim.seed_of` stream. Staff dice are separate streams: `staff` (ST:121), `shifts` (SH:65), `security` (SE:61), `events` (EV:54), `marketing` (MK:142), each cleaner (CL:31), each guard (GU:51), each balloon (BA:83). `Animals.seed_all(n)` pins the animals.
- `main.seed_guests(want)` (M:2141, `--crowd=N` at frame 5, M:3195) places parties with the global `randi()` (M:2151): not seeded by `--rng`. Prefer spawning by hand (`CT._make`, `GT._spawn_guest_at`).
- Thoughts: a guest thinks every `every = clampf(0.25 * Game.speed, 0.5, 1.0)` game-seconds (PS:154). At most `max(8, ceil(guests*dt/every)+2)` thoughts a tick, a quarter of that on a tick that renews the gate report (PS:157-162); the rest wait (GK:527-535). Thoughts are settled between ticks (PS:216). `--ticks=N` and `--deterministic` finish them in the tick's frame. Without those, results at many guests depend on frame pacing.
- A thought's `tdt` is capped at 4 x `every` (GZ:400-404). Rates in `_think` scale by `tdt`.
- `--simtest=N` and `--disperse=FRAMES` count frames. `--disperse` samples every 20 game-seconds from frame time (GT:160).

## Summary table

| id | area | one line | modes |
|---|---|---|---|
| arrival-rate | Arrivals | guests a second from attraction, rating, ticket, storm, marketing, gates | park, exercise |
| arrival-cap | Arrivals | day guests allowed at once, soft top end past 200 a gate | park, exercise |
| arrival-party-mix | Arrivals | party kinds and sizes by weight | park, exercise |
| arrival-gate-and-origin | Arrivals | random open gate, tourist share 0.45 a party | park, exercise |
| arrival-taste-mix | Arrivals | thrill/nature/family/learner by age and children | park, exercise |
| arrival-guest-setup | Arrivals | starting needs, cash, visit length, speed by age | park, exercise |
| arrival-ticket-income | Arrivals | ticket per head with child and senior shares | park, exercise |
| gate-start-stagger | Arrivals | at most max(3, guests/100) new arrivals start walking a tick | park, exercise |
| party-purse | Parties | the leader holds the party's cash and visit length | park, exercise |
| party-follow | Parties | followers walk to slots, catch up faster, snap past 10 m | park, exercise |
| party-leader-succession | Parties | a removed leader is replaced Adult > Senior > Child with the cash | park, exercise |
| party-pressing-need | Parties | the party's worst member decides what is urgent | park, exercise |
| party-service-share | Parties | members join a service only if they want it (> 0.3) | park, exercise |
| think-cadence | Thinking | thought interval and per-tick budget | park, exercise |
| need-growth | Needs | hunger, thirst, bladder rates; slower on rides; none when leaving | park, exercise |
| energy-drain | Needs | tiring by age, x2.5 fleeing, slower walk below 0.2 | park, exercise |
| urgent-need-seek | Needs | URGENT thresholds send the party to a service | park, exercise |
| pressing-interrupt | Needs | a pressing need breaks off a walk or a bus wait, then resumes | park, exercise |
| need-gripes | Needs | no_food / far_food etc. at 0.78 / 0.9 / 0.99, map marks | park, exercise |
| need-happiness | Needs | needs over 0.7 and energy under 0.25 cost happiness | park, exercise |
| service-effects | Services | what each service does to needs and amenity | park, exercise |
| service-durations | Services | seconds spent at each kind of building | park, exercise |
| service-refused-unaffordable | Services | can't pay: pause 0.5 s and choose again | park, exercise |
| service-choice-spread | Services | nearest service, or for attractions spread by crowd and queue | park, exercise |
| broken-building-avoid | Services | broken buildings skipped, "broken" thought | park, exercise |
| destination-choice | Destinations | the order and odds of souvenir, play, museum, tour, view, exhibit, stroll | park, exercise |
| exhibit-spot-choice | Destinations | which animal to go see: unseen species, wow, distance, crowd, show | park, exercise |
| view-spot-choice | Destinations | 70% a viewing platform, else a path cell with a clear view | park, exercise |
| stroll-choice | Destinations | best of 4 random path cells | park, exercise |
| distance-cost | Destinations | 0.004 a meter, doubled with under 0.2 day left, bus shortens | park, exercise |
| taste-leans | Destinations | the party's tastes tilt every choice | park, exercise |
| area-pull | Destinations | animals and gardens within 40 m pull a choice | park, exercise |
| pass-need-stop | On the way | a need over the pass threshold takes him into a place he passes | park, exercise |
| pass-tired-sit | On the way | tired guests stop at a meal or a seat they pass | park, exercise |
| impulse-stop | On the way | whim stops at food, drink, meal, souvenir | park, exercise |
| resume-after-stop | On the way | goes back to where he was going after a stop | park, exercise |
| price-limit | Prices | most he will pay: fair x wealth x mood x urgency x mascot | park, exercise |
| price-refusal-gripe | Prices | refuses above the limit, gripes above 1.3 x fair, Value -0.01 a kind | park, exercise |
| souvenir-shopping | Prices | trip odds and the basket of items | park, exercise |
| ticket-value | Prices | Value part from the ticket against the felt worth | park, exercise |
| excitement-gain | Viewing | excitement from animals in sight, cap by species seen | park, exercise |
| species-seen | Viewing | 5 s in view to count a species, learner bonus | park, exercise |
| hidden-animal-thought | Viewing | "hidden_dino" after 8 s peering through cover | park, exercise |
| viewing-platform-bonus | Viewing | x2 beside a platform; platform stand time | park, exercise |
| tower-dome-view | Viewing | tower and dome: eye, range, bonus, time | park, exercise |
| show-seek | Shows | walks to a hunt, swim, giant-tree browse or newborn within 60 m | park, exercise |
| show-watch | Shows | watches 10 to 16 s, extended while it lasts, up to 30 | park, exercise |
| show-thrill | Shows | one-off thrill per kind of show, taste-weighted | park, exercise |
| kill-witness | Shows | a kill in sight thrills or upsets by taste | park, exercise |
| dead-sick-unhappy-animal | Shows | seeing a dead, sick or miserable animal | park, exercise |
| newborn-draw | Shows | a hatchling draws up to 1.5x for 2 days | park, exercise |
| museum-visit | Attractions | 15 s, +0.25 excitement (learner +0.4) | park, exercise |
| staying-excitement-decay | Attractions | resort guests' excitement x0.7 each morning | park, exercise |
| tour-queue | Rides | tour queue, 80 s patience, "queue" thought | park, exercise |
| tour-boarding | Rides | 6 seats, whole parties, leaves at 6 or after 10 s | park, exercise |
| tour-ride | Rides | 4.5 m/s, x2 viewing, needs x0.35 aboard, +0.05 amenity | park, exercise |
| balloon-lure | Rides | passers-by within 45 m drawn every 5 s | park, exercise |
| balloon-ride | Rides | 90 s queue patience, 8 s boarding wait, 3 parties, 240 s aloft | park, exercise |
| bus-plan | Buses | ride only when the walk is over 60 cells and it pays | park, exercise |
| bus-ride-out | Buses | 35% of new parties ride out to a far exhibit | park, exercise |
| bus-stop-wait | Buses | 120 s patience at a stop, "bus_slow" thought | park, exercise |
| bus-boarding | Buses | room 22, guests before staff, whole parties | park, exercise |
| bus-stranded | Buses | gets off after 300 s aboard or a lost stop | park, exercise |
| bus-change-lines | Buses | trips with a change at a shared stop | park, exercise |
| walk-lanes | Crowd drawing | keep right in a lane by the path's width | park, exercise |
| children-run-ahead | Crowd drawing | 60% of children run up to 3.2 m ahead | park, exercise |
| rail-watchers | Crowd drawing | watchers step to the path's edge, in two rows | park, exercise |
| queue-lines | Crowd drawing | queues as lines along the path, 0.7 m apart, 3 rows | park, exercise |
| push-apart | Crowd drawing | drawn bodies kept 0.6 m apart, at most 0.36 m off | park, exercise |
| poses | Crowd drawing | arms poses by age while watching, in rain | park, exercise |
| seats-sit | Crowd drawing | sitting on benches within 9 m | park, exercise |
| play-area | Attractions | 14 s at play, children +0.04, adults +0.02 and energy | park, exercise |
| deck-standing | Crowd drawing | tower, dome and platform deck places and stairs | park, exercise |
| crowding-penalty | Crowding | guests per path tile over 2.5 costs up to 0.08 | park, exercise |
| crowd-avoid | Crowding | crowded blocks count against destinations and shows | park, exercise |
| storm-shelter-seek | Weather | storms send guests to a room, shelter or hotel lobby | park, exercise |
| storm-soak | Weather | soaked after 15 s unsheltered, up to -0.08 | park, exercise |
| storm-hurry | Weather | x1.25 walk, no stops on the way, no shows | park, exercise |
| storm-arrivals | Weather | storm x0.55, severe x0.3 on the arrival rate | park, exercise |
| flee-loose-carnivore | Panic | a loose carnivore within 28 m: run for the gate | park, exercise |
| panic-spread | Panic | runners alarm others within 12 m, two hops, 5 s | park, exercise |
| guard-calm | Panic | beside a guard (18 m) fear halved, panic not caught | park, exercise |
| titan-scare | Panic | the giant within 50 m: run | park only |
| fright-collapse | Panic | 5% of those who saw it collapse 3 to 10 s later | park, exercise |
| carnivore-hunts-guest | Panic | a loose hungry carnivore hunts guests within 40 m | park, exercise |
| maul-or-kill | Panic | 70% of guests struck survive, mauled | park, exercise |
| guest-death | Panic | four zero ratings and $5,000 a death | park, exercise |
| litter-drop | Litter | wrapper dropped 8 to 40 s after food or drink, by pressure | park, exercise |
| litter-pressure | Litter | bins overflow past 30 + 80 a cleaner | park, exercise |
| litter-perception | Litter | dirt underfoot, "dirty" thought, up to -0.12 | park, exercise |
| cleaner-sweep | Staff: cleaners | nearest heavy litter, 0.6 a second, round when clean | park, exercise |
| litter-warning | Litter | a warning when over 12% of path tiles are dirty | park, exercise |
| scenery-gain | Scenery | gardens and decorations within 12 m add up to 0.06 | park, exercise |
| grass-overgrown | Scenery | long grass by the path, up to -0.06 | park, exercise |
| neglected-garden | Scenery | a garden cared for under 0.35 costs 0.03 | park, exercise |
| wild-livestock | Scenery | a few wild goats please, a herd of 7 annoys | park, exercise |
| gardener-work | Staff: landscapers | mow blocks, tend gardens within 40 cells | park, exercise |
| ordinary-emergency | Emergencies | 1 in 1,000 guest-days, by age, heat, energy, thirst | park, exercise |
| emergency-dispatch | Emergencies | walked in within 36 m, paramedic or helicopter | park, exercise |
| emergency-clock | Emergencies | 150 s minor, 90 s critical; evacuated or dies | park, exercise |
| medic-treat | Staff: medics | paramedic buggy 10 m/s, 8 s treatment | park, exercise |
| clinic-walk-in | Emergencies | helped to a clinic at half pace, 15 s inside | park, exercise |
| emergency-witness | Emergencies | witnesses within 20 m; no help costs | park, exercise |
| stand-up-after | Emergencies | treated guests get up with energy at least 0.5 | park, exercise |
| leave-conditions | Leaving | time up, worn out, unhappy | park, exercise |
| route-out | Leaving | to the gate nearest in a straight line | park, exercise |
| exit-feedback | Leaving | few_dinos, verdict, feedback into the rating | park, exercise |
| resort-booking | Leaving | booking chance and nights | park, exercise |
| park-closed | Leaving | closing sends day guests home, "sent_home" | park, exercise |
| happiness-sum | Rating | the nine parts of happiness | park, exercise |
| rating | Rating | mean of the last 50 leavers x 5 | park, exercise |
| taste-verdict | Rating | did the park have what he came for | park, exercise |
| guest-yield-traffic | Vehicles and people | guests wait at the curb for a vehicle within 18 m | park, exercise |
| vehicle-waits-for-people | Vehicles and people | a vehicle stops for people, staff step aside, creep after 4 s | park, exercise |
| vehicle-parts-guests | Vehicles and people | guests drawn out of a vehicle's body | park, exercise |
| staff-step-aside | Vehicles and people | staff step 0.6 m clear for 5 s | park, exercise |
| ranger-job-order | Staff: rangers | job priority and nearest idle jeep | park, exercise |
| ranger-tranq | Staff: rangers | chase within 14 m, aim 1.5 s, carry home | park, exercise |
| ranger-treat-spay | Staff: rangers | treat 4 s, spay 10 s, within 9 m | park, exercise |
| maintenance-work | Staff: mechanics | fences 4 s (8 s by boat), buildings 6 s | park, exercise |
| building-breakdowns | Staff: mechanics | 0.24 a day plus use | park, exercise |
| guard-patrol | Staff: security | rounds to guests within 70 cells, 3 to 8 s pauses | park, exercise |
| guard-threat | Staff: security | sees guests away from a loose dinosaur | park, exercise |
| guard-first-aid | Staff: security | first aid halves the emergency clock | park, exercise |
| guard-shield-and-seen | Staff: security | carnivores can't take guests within 12 m; +0.03 seen | park, exercise |
| security-scene | Staff: security | a guest makes a scene: 45 s to arrive, 8 s to calm | park, exercise |
| security-theft | Staff: security | thefts where no post covers | park, exercise |
| heli-loose-dino | Staff: helicopter | idle helicopters dart loose dinosaurs, carnivores first | park, exercise |
| shift-change | Staff: shifts | two shifts, relief meets within 3 m, late 120 s | park, exercise |
| staff-outings | Staff: shifts | 30% after work, 0.15 a shift off duty, buy things | park, exercise |
| commuter-bus | Staff: shifts | staff ride the bus, board after guests | park, exercise |
| staff-housing | Staff: shifts | lodges, hotel rooms, commute cost | park, exercise |
| staff-keep-to-paths | Staff: on foot | staff walk paths unless the detour is long | park, exercise |
| surveyor-ask | Staff: guest services | asks a guest within 4 m for 6 s | park, exercise |
| manager-walks | Staff: Dave and Paula | desk 25 s, out to the advice, look 8 s | park, exercise |
| marketing-mix | Marketing | campaigns change party kinds, tastes, wealth | park, exercise |
| mascot-souvenirs | Marketing | mascot pull raises souvenir trips and price | park, exercise |
| launch-flop | Marketing | came for something not there: -0.06 | park, exercise |

That is 138 entries.

---

## A. Arrivals

### arrival-rate
- **Does:** while the park is open and a gate is open, an accumulator gains `rate x dt` guests; a party comes in once the accumulator covers its size (PS:260-301).
- **Numbers:** `rate = (BASE_RATE + attraction x RATE_PER_WOW) x market x ease_share x gates x rating_f x price_f x storm_f` (PS:466). BASE_RATE 0.004 (PS:18), RATE_PER_WOW 0.005 (PS:19). `attraction = base x (1 + VARIETY_BONUS 0.15 x (species-1))` (PS:20, 437-438), base = sum of `d.wow() x exhibit draw`, animals past the species' preferred group drawing `EXTRA_DRAW 0.7^k` (PS:29, 391-403). `rating_f = lerp(0.4, 1.4, rating/5)`, 0.8 with no rating yet (PS:442). `price_f = clamp(1.6 - mean_ticket/(FEE_ANCHOR 300 x 1.3), 0.1, 1.3)` (PS:447, G:37). Storm factor in storm-arrivals. Report renewed every 1 s (PS:262-265).
- **Modes:** park, exercise.
- **Scenario:** `--demo`, no guests (clear `Game.visitors` is not needed: just count arrivals), fix rating by filling `Game.feedback` with 50 entries of h=0.6; run 960 game-s (2 days) at speed 4 with the gate open, weather forced clear.
- **Metrics:** (1) `ParkSim.report()["rate"]` against the formula from its own parts (exact). (2) guests arrived over 960 s / (rate x 960) (expect 0.9-1.1 unless the cap binds). (3) arrivals with `--fee=600` vs `--fee=300` (price_f 0.32 vs 0.96 by PS:443-446 comment; ratio about 0.33).
- **Staging (0.3.1):** `--scratch` prints `attraction %.1f cap %d arrivals/day %d` each day (M:5094). `ParkSim.forecast()` (PS:370) gives the figures without side effects. Gotcha: the cap (arrival-cap) truncates arrivals in a full park.

### arrival-cap
- **Does:** day guests in the park may not exceed the cap; a party that would pass it waits; a party larger than the whole cap is rerolled up to 4 times (PS:274-292).
- **Numbers:** plain draw a gate = `(BASE_CAP 1.5 + attraction x CAP_PER_WOW 1.4) x market` (PS:16-17, 457); eased past EASE_FROM 200 as `200 + 250 x ln(1 + (plain-200)/250)` (PS:38-39, 354-357); cap = `int(plain x share x gates)` (PS:463).
- **Modes:** park, exercise.
- **Scenario:** `--demo`, arrivals running 3 game-days with rating pinned high; record day guests each tick.
- **Metrics:** (1) max day guests / cap (must be <= 1.0). (2) seconds at the cap per day. (3) rerolled parties (log `_next_party` changes).
- **Staging:** the count is `GuestDraw.kernel.count_flags(DAY_GUEST_MASK, DAY_GUEST)` (PS:288); resort guests do not count. `--entrance2` doubles gates.

### arrival-party-mix
- **Does:** each arriving party is drawn from 14 kinds by weight (couple 226, family of 4 149, family of 3 166, alone adult 128, single parent 46 and 38, seniors 67, family of 5 27, grandparents 29, friends 34/22/12/12, alone senior 43) (PA:15-30).
- **Numbers:** weights above; campaigns reweight (`Marketing.party_weight`, MK:358-376) only when `mixing()` (PA:99).
- **Modes:** park, exercise.
- **Scenario:** call `Party.roll()` 10,000 times with `Visitor.rng.seed = 1` (no campaign).
- **Metrics:** (1) share of each kind (expect weight/999 within 1.5 points). (2) mean party size (expected 2.48 from the weights: 2,475 people per 999 parties). (3) child share of people.
- **Staging:** `TT._parties()` (TT:114) and `--scratch` line `parties %d, mean size %.2f, children %d%%` (M:5128).

### arrival-gate-and-origin
- **Does:** a party picks one open gate at random; all members share "Tourist" with p 0.45 or "Local" (PS:478, 486-487).
- **Numbers:** 0.45 (PS:478); gate uniform (PS:487).
- **Modes:** park, exercise.
- **Scenario:** `--demo --entrance2`, 400 parties via `ParkSim.spawn_party(Party.roll())`.
- **Metrics:** (1) tourist share of parties (0.45 +- 0.05). (2) share at each gate (0.5 +- 0.05).
- **Staging:** `--entrancetest` covers two gates. Ticket income is earned per head (arrival-ticket-income).

### arrival-taste-mix
- **Does:** each guest gets a taste by age and whether the party has children (TA:87-105).
- **Numbers:** WEIGHTS [thrill, nature, family, learner]: Child [0.35, 0.15, 0.40, 0.10], Adult [0.40, 0.30, 0.05, 0.25], Adult+kids [0.15, 0.20, 0.50, 0.15], Senior [0.10, 0.45, 0.05, 0.40], Senior+kids [0.05, 0.30, 0.40, 0.25] (TA:39-45); campaign push (MK:385-400).
- **Modes:** park, exercise.
- **Scenario:** `Taste.roll(age, kids, rng)` 4,000 times each.
- **Metrics:** share of each taste per key (within 2 points of the weights).
- **Staging:** `TT._shares()` / `TT._mix()` (TT:70-105) already do this.

### arrival-guest-setup
- **Does:** a new guest's needs, cash, visit length and walking speed.
- **Numbers:** hunger rand x 0.35, thirst x 0.3, bladder x 0.3, energy 0.85-1.0 (V:535-538); cash child 30-120, tourist 500-2800, local 120-500, senior x 1.2 (V:540-546); `max_time = rand(0.5, 1.1) x 480 x visit` (V:549); AGE_TRAITS speed/tire/thrill/visit: Child 1.5 / 1/420 / 1.25 / 0.9, Adult 1.4 / 1/320 / 1.0 / 1.0, Senior 1.0 / 1/230 / 0.9 / 0.85 (V:63-67); offset +-0.6 m (V:552); first PAUSE 0.2-1.0 s (V:555). Followers' cash moves to the leader and `max_time` copies the leader's (PS:496-503).
- **Modes:** park, exercise.
- **Scenario:** 2,000 `Visitor.new().setup(...)` per age and origin with a fixed seed.
- **Metrics:** (1) mean and range of each field per group. (2) mean `max_time` per age (adult 0.8 x 480 = 384 s).
- **Staging:** `CT._make` builds parties without `spawn_party` (no purse transfer); use `ParkSim.spawn_party` to include it.

### arrival-ticket-income
- **Does:** every member pays `round(entrance_fee x concession)` at the gate, booked "Tickets" (PS:508).
- **Numbers:** CHILD_TICKET 0.5, SENIOR_TICKET 0.75 (G:42-43), START_FEE 300 (G:32), `ticket_for` (G:1013).
- **Modes:** park, exercise.
- **Scenario:** spawn 200 parties at fee 300.
- **Metrics:** Tickets income / heads against the age mix (exact).
- **Staging:** `--fin` prints `Tickets=` daily (M:5080); `--tickettest` if present in the suite (ticket_test.gd).

### gate-start-stagger
- **Does:** new arrivals (their first PAUSE, `opening`) start walking at most `max(3, ceil(guests/100))` a tick; the rest wait (PS:170, GK:538-541).
- **Numbers:** 3 and 1/100 (PS:170).
- **Modes:** park, exercise.
- **Scenario:** spawn 30 parties at one gate in one tick (200 guests in park).
- **Metrics:** ticks until all have left PAUSE (expect about 30/3 = 10 ticks); first-move tick histogram.
- **Staging:** the opening flag follows `_first_pick` (V:499-502): set until the first choice, cleared while a service party exists (V:2081-2083, 2101-2102). Counts ticks, so use `--ticks`.

## B. Parties

### party-purse
- **Does:** the leader holds the party's cash and budget; followers' visit length is the leader's (PS:496-503); the party leaves together (V:3385-3388).
- **Numbers:** n/a (structure).
- **Modes:** park, exercise.
- **Scenario:** spawn one family of 4; sum cash.
- **Metrics:** (1) leader cash = sum of setup cash; followers 0. (2) all members exit on the same tick.
- **Staging:** `--partytest` (GT:80, 1726).

### party-follow
- **Does:** followers walk to their slot beside and behind the leader; speed `min(top, dist x 3.2)`, top = `max(own, leader) x 1.45` or 3.8 fleeing; rejoin at once if more than 10 m off (GZ:527-575).
- **Numbers:** SLOTS (0.55,-0.55), (-0.55,-0.55), (0,-1.1), (0.55,-1.6), (-0.55,-1.6) (PA:34-37); BESIDE (0.62, 0, -0.08) for two (PA:41); 10 m snap (GZ:539); 3.2 (GZ:546); 1.45 (GZ:567).
- **Modes:** park, exercise.
- **Scenario:** a family of 4 walks a 24-cell straight path (`CT._ground`).
- **Metrics:** (1) mean follower-to-slot distance while walking (m). (2) share of followers within 3 m of the leader (also printed by `--scratch`/`--crowd`, M:5128). (3) snaps per 100 m.
- **Staging:** `CT._make` + `_settle`. The `--scratch` daily line gives the park-wide share.

### party-leader-succession
- **Does:** when the leader dies or is removed, the first Adult, else Senior, else Child takes the lead and the cash (PA:411-434).
- **Numbers:** order Adult, Senior, Child (PA:419).
- **Modes:** park, exercise.
- **Scenario:** grandparents party (Senior, Senior, Child); kill the leader (`_killed`).
- **Metrics:** new leader's age; cash moved (exact).
- **Staging:** `v._killed()` (V:3430) adds a death to the rating: account for it.

### party-pressing-need
- **Does:** with a party, the pressing need is the worst over members: bladder > 0.62, then thirst > 0.62, hunger > 0.65, energy < 0.25 (PA:262-288).
- **Numbers:** URGENT (V:1631); 0.25 (PA:286).
- **Modes:** park, exercise.
- **Scenario:** a couple where only the follower has thirst 0.7.
- **Metrics:** seconds until the leader heads for a drinks stand (expect one thought, <= 1 s at speed 1 plus `_need_t`).
- **Staging:** set needs through the kernel (`GuestDraw.kernel.set_f(_gid, GuestDraw.THIRST, x)`) or the property.

### party-service-share
- **Does:** at a building, each follower joins only if `_wants`: hunger/thirst/bladder > 0.3, meal if hunger or thirst > 0.3, souvenir if not bought and excitement > 0.3; and only while the purse covers everyone (V:2104-2107, 2218-2233).
- **Numbers:** 0.3 (V:2221-2231).
- **Modes:** park, exercise.
- **Scenario:** family of 4 at a food stand with two members hunger 0.5 and two 0.1.
- **Metrics:** customers counted (expect 1 leader + 1 follower... the leader always counts), money paid ($24 x served).
- **Staging:** price via `Game.set_type_price`.

## C. Thinking and needs

### think-cadence
- **Does:** see the determinism notes. A guest thinks every 0.5 s at speed 1 and 2, 1.0 at speed 4 (PS:154).
- **Numbers:** PS:154, 157-162; GZ:399-405.
- **Modes:** park, exercise.
- **Scenario:** 2,000 guests (`--crowd=2000`), count thoughts a tick.
- **Metrics:** (1) thoughts per guest per game-second (1/every). (2) max lag of a thought (s).
- **Staging:** `--guestticks` park of guests only (docs/testing-flags.md).

### need-growth
- **Does:** hunger +dt/220, thirst and bladder +dt/200; x0.35 on a ride; no growth when leaving or flagged NO_NEEDS (GZ:385-390).
- **Numbers:** NEED_RATE (V:1632), ABOARD_NEEDS 0.35 (V:1637).
- **Modes:** park, exercise.
- **Scenario:** one guest PAUSE with `_wait` 1000 (as `TT._guest`), 200 game-s.
- **Metrics:** hunger, thirst, bladder after 200 s (0.909, 1.0, 1.0 from 0); same aboard a tour.
- **Staging:** `TT._guest(c, taste, age)` freezes a guest in PAUSE.

### energy-drain
- **Does:** energy falls by the age's tire rate except in USE, RIDE, LEAVE; x2.5 fleeing (GZ:392-394). Under 0.2 energy walks x0.75 (GZ:444).
- **Numbers:** tire 1/420, 1/320, 1/230 (V:63-67).
- **Modes:** park, exercise.
- **Scenario:** an adult walking 300 s; a senior the same.
- **Metrics:** energy lost a minute per age (adult 0.1875); walk speed below 0.2 / above.
- **Staging:** `--disperse` reports "worn out" leavers indirectly; count `worn_out` leaves (V:1460).

### urgent-need-seek
- **Does:** `_seek_needs` in order: energy < 0.3 (own room, else rest or meal), hunger > 0.65, thirst > 0.62, bladder > 0.62; a need with nothing reachable sets `_no_food` etc. (V:2409-2431).
- **Numbers:** URGENT (V:1631); 0.3 (V:2411).
- **Modes:** park, exercise.
- **Scenario:** one hungry (0.7) guest, a food stand 40 m along the path.
- **Metrics:** (1) seconds until arrival at the stand. (2) hunger at service. (3) with no stand: `no_food` thought within one thought.
- **Staging:** `GT._spawn_guest_at`; the Unmet needs overlay marks (`ParkSim.need_marks`, PS:318-326).

### pressing-interrupt
- **Does:** walking or waiting for a bus, a pressing need not already being seen to interrupts every 8 s; on a RESUME plan he remembers where he was going (V:1425-1447).
- **Numbers:** `_need_t` 8 (V:1429); RESUME_PLANS (V:1641).
- **Modes:** park, exercise.
- **Scenario:** a guest walking to an exhibit 150 m away gets bladder 0.7 halfway, a restroom 20 m off route.
- **Metrics:** (1) delay from crossing 0.62 to turning (<= 8 s plus a thought). (2) reaches the original exhibit afterwards (yes/no).
- **Staging:** the tour queue (QUEUE) has no interrupt (only WALK and WAIT_BUS, V:1425).

### need-gripes
- **Does:** need thoughts once a need is high: 0.78 with nothing available, 0.9 otherwise, 0.99 if the party is already on its way; energy 0.2 / 0.08 (V:1405-1413); first gripe marks the map (V:1584-1588).
- **Numbers:** as above.
- **Modes:** park, exercise.
- **Scenario:** park with no restroom; 50 guests for 300 s.
- **Metrics:** share with `no_restroom`; mean bladder when it appears (>= 0.78).
- **Staging:** `--feedback` prints thought shares (M:5161-5162).

### need-happiness
- **Does:** each of hunger, thirst, bladder above 0.7 and energy below 0.25 adds to `needs`, costing `needs x 0.6` in Amenities (V:1482, 1485).
- **Numbers:** NEEDS_PENALTY 0.6 (G:854); 0.7 and 0.25 (V:1482).
- **Modes:** park, exercise.
- **Scenario:** frozen guest with hunger 0.9.
- **Metrics:** Amenities part = amenity term - 0.12 (exact).
- **Staging:** `v.parts["Amenities"]` after `_update_happiness()`.

## D. Services

### service-effects
- **Does:** what a service does (V:2236-2283, ND:59-82).
- **Numbers:** hunger -> 0, amenity +0.05; thirst -> 0, +0.03; meal: hunger and thirst 0, energy +0.35 (ND:17), +0.07; bladder 0, +0.04; souvenir +0.04; rest energy +0.5 (ND:19); shelter energy +0.15 (ND:20); room energy 1; view +0.03; amenity capped 0.2; museum excitement +0.25 (learner +0.4, TA:82), cap 1.2; food and drink start a litter timer 8-40 s (V:2245, 2258).
- **Modes:** park, exercise.
- **Scenario:** one guest at each building type.
- **Metrics:** need and amenity deltas (exact).
- **Staging:** `_apply_service` directly, or via `_go_to(b)`.

### service-durations
- **Does:** time at a building (V:3067-3147).
- **Numbers:** generic USE 4 s; meal 10; hotel lobby shelter 10; rest 10; museum 15; play PLAY_TIME 14 (G:896); view `time + 2 x deck walk` (tower 15, dome 20, G:371, 382); room 25; first aid 15; tour QUEUE patience 80 (V:3094); storm shelter PAUSE 10 (V:3098-3101); a stop with no building PAUSE 3-9 s, at a show 10-16 s (V:3143-3148).
- **Modes:** park, exercise.
- **Scenario:** as above; record USE start to WALK.
- **Metrics:** seconds per kind (exact to a tick).
- **Staging:** deck walk `min(length/1.25, 30) + 0.6 x (party-1)` (V:3153-3157).

### service-refused-unaffordable
- **Does:** if the building broke or the price is over his cash, he pauses 0.5 s and chooses again (V:2095-2099).
- **Numbers:** 0.5 (V:2097).
- **Modes:** park, exercise.
- **Scenario:** a guest with $10 at a $24 food stand.
- **Metrics:** state sequence and time to the next plan.
- **Staging:** set `cash` on the leader.

### service-choice-spread
- **Does:** needs go to the nearest service; attractions (`spread`) score distance plus `(crowd_cost + queue x 0.08 + rand x 0.3 - area_pull) / distance_cost`; the best 4 tried in order (V:2666-2727).
- **Numbers:** 0.08, 0.3 (V:2706); 4 (V:2715).
- **Modes:** park, exercise.
- **Scenario:** two museums at 50 m and 120 m; 200 guests choosing.
- **Metrics:** share to the nearer (expected high but not 1); with 20 queued at the nearer, share shift.
- **Staging:** `_go_to_service(["museum"], true)`.

### broken-building-avoid
- **Does:** broken buildings are skipped; if one was the only kind, "broken" thought (V:2690-2711).
- **Numbers:** n/a.
- **Modes:** park, exercise.
- **Scenario:** the only food stand broken; hungry guest.
- **Metrics:** "broken" thought set; goes elsewhere.
- **Staging:** `b.set_broken(true)`.

## E. Destinations

### destination-choice
- **Does:** `_choose_destination` (V:2312-2374): (1) needs; (2) storm and not sheltered: own room, shelter, resort; (3) resume; (4) first pick may ride out; (5) souvenir if not bought, excitement > 0.45, p `souvenir_odds x (1 + 0.4 family)`; (6) play if fewer than 2 kinds played and children, p `0.5 + 0.2 family`; (7) museum if not visited, p `(0.45 if excitement < 0.6 else 0.2) x (1 + 0.8 learner - 0.3 thrill)`; (8) tour if not ridden, p `0.35 + 0.1 thrill + 0.1 learner`; (9) view if not viewed and excitement < 0.8 cap, p `0.35 + 0.15 thrill + 0.05 nature`; (10) exhibit p `0.8 - 0.15 nature + 0.05 thrill`; (11) stroll.
- **Numbers:** V:2333-2347.
- **Modes:** park, exercise.
- **Scenario:** `--demo`, 500 fresh single adults with no taste (`taste = ""`) at the gate, each calls `_choose_destination` once with fixed seed.
- **Metrics:** share of plans: souvenir, museum, tour, view, exhibit, stroll.
- **Staging:** plans read from `v.plan`. With no museum/tour/view built those steps fall through.

### exhibit-spot-choice
- **Does:** 5 random animals plus up to 2 showing; score `0.3 wow + rand x 0.4 - reach x per_m - crowd_cost`, +1.5 (+0.5 learner) for a species seen under 5 s, taste pulls, `+0.6 x (showing - 1)` and +0.6 if a spectacle (V:2535-2582).
- **Numbers:** EXHIBIT_PULL (V:1885), SHOW_PULL 0.6 (V:2467).
- **Modes:** park, exercise.
- **Scenario:** two exhibits at equal distance, one species already seen.
- **Metrics:** share choosing the unseen species (expect > 0.9).
- **Staging:** `_exhibit_for` (V:2586) records the choice for tests.

### view-spot-choice
- **Does:** 70% a viewing platform's cell within 40 m of the animal; else one of 3 path cells near it within 32 m, preferring sight >= 0.5; cached 8 s per animal (V:2625-2662).
- **Numbers:** 0.7 (V:2660), VIEW_RANGE 40 (V:58), 0.8 (V:2643), 0.5 (V:2651), 8 s (V:2633).
- **Modes:** park, exercise.
- **Scenario:** one exhibit with a platform; 200 choices.
- **Metrics:** platform share (0.7 +- 0.05); share of chosen path cells with sight >= 0.5.
- **Staging:** static cache `_spots` persists across guests: clear between runs.

### stroll-choice
- **Does:** 4 random path cells; `rand x 0.5 - reach x per_m - crowd_cost + 0.5 per animal within 30 m + area_pull`; best wins; no route: PAUSE 2 s (V:2351-2374).
- **Numbers:** V:2359-2374.
- **Modes:** park, exercise.
- **Scenario:** paths with one exhibit; 500 strolls.
- **Metrics:** share of stroll goals within 30 m of an animal; mean stroll length.
- **Staging:** `plan == "stroll"`.

### distance-cost
- **Does:** 0.004 a meter, x2 when under 0.2 day is left; reach uses bus time where shorter, past 60 cells (V:2434-2455).
- **Numbers:** V:2435-2437; BUS_WALK 60 (V:29).
- **Modes:** park, exercise.
- **Scenario:** spread report from `--disperse`.
- **Metrics:** REACH percentiles (GT:281) and DISPERSE AVERAGE share within 40 m (GT:203).
- **Staging:** `--disperse` with `--demo` or `--scratch`.

### taste-leans
- **Does:** the share of each taste in the leader's party tilts choices (V:1864-1882) and souvenir/impulse odds; amenity, scenery, untidiness weights by taste.
- **Numbers:** AMENITY {thrill 1, nature 1, family 1.4, learner 1}, SCENERY {0.6, 2.0, 1.0, 1.0}, UNTIDY {0.7, 1.5, 1.0, 1.0} (TA:63-65); FAMILY_AMENITY_ROOM 0.05 (TA:67); DIET multipliers (TA:48-53).
- **Modes:** park, exercise.
- **Scenario:** `TT._exhibits()` (TT:188): thrill vs nature choose carnivore vs herbivore exhibit.
- **Metrics:** share to the matching diet per taste.
- **Staging:** `--tastetest` prints TASTE lines.

### area-pull
- **Does:** a destination's surroundings within 40 m pull by animals (0.1) and gardens (0.1), at most 0.35 (V:1893-1925).
- **Numbers:** V:1893-1896.
- **Modes:** park, exercise.
- **Scenario:** two equal stroll goals, one beside a garden.
- **Metrics:** share choosing the garden side.
- **Staging:** `_area_pull(at, lean)` directly.

## F. Stops on the way

### pass-need-stop
- **Does:** walking (not hurrying, not on a deck), places within 12 m that serve a need over PASS_NEED take him in if the door is within 12 cells; each place passed up lowers the bar by 0.04 (at most 4); below the bar he still steps in if he would not reach the next place before the need turns urgent; checked again after 20 s (V:1653-1745).
- **Numbers:** PASS_REACH 12 (V:1598), PASS_NEED hunger 0.45, thirst 0.4, bladder 0.3 (V:1601), NEED_FLOOR 0.3/0.25/0.2 (V:1633), PASS_UP_EASE 0.04, PASS_UP_MOST 4 (V:1635-1636), PASS_NEED_AGAIN 20 (V:1612), PASS_CELLS 12 (V:1615), NEED_LINGER 45 (V:1634); on a need trip PASS_NEED_ON_TRIP 0.55/0.5/0.5 (V:1618).
- **Modes:** park, exercise.
- **Scenario:** `TT._stops()` (TT:261): a hungry (0.5) guest passing a food stand.
- **Metrics:** (1) step-in rate at hunger 0.5 (expect 1.0); at 0.35 with a stand 30 s ahead (0). (2) `need_stops` per party per visit (`--feedback`, M:5148-5154).
- **Staging:** `g._passing(0.5)` forces the check.

### pass-tired-sit
- **Does:** a meal place passed takes in a tired guest (energy < 0.4, 0.3 on a trip) with hunger over 0.3; a rest place takes energy < 0.4 (V:1712-1720).
- **Numbers:** PASS_TIRED 0.4, PASS_TIRED_ON_TRIP 0.3 (V:1602, 1638).
- **Modes:** park, exercise.
- **Scenario:** energy 0.35 guest passes a picnic area.
- **Metrics:** step-in yes/no; energy after (+0.5).
- **Staging:** as above.

### impulse-stop
- **Does:** passing food, drink, a restaurant or the souvenir shop, a whim with p `(base + slope x x) x (1 + 0.5 family)` above a minimum; not when the price is over the limit or would leave under $50 a head; halved with under 0.1 day left; 60 s between whims; same place again after 90 s (V:1786-1808, 1681-1694).
- **Numbers:** IMPULSE hunger/thirst [0.05, 0.3, min 0.15], meal [0.03, 0.2, 0.25], souvenir [0.06, 0.15, 0.3] (V:1606); IMPULSE_FAMILY 1.5, IMPULSE_GAP 60, IMPULSE_KEEP $50, PASS_AGAIN 90 (V:1607-1611).
- **Modes:** park, exercise.
- **Scenario:** `TT._stops()`: 400 impulse rolls (the test expects 7-25%).
- **Metrics:** (1) stop rate at hunger 0.3 (expected 0.05 + 0.09 = 0.14). (2) impulse stops per party (`--feedback`).
- **Staging:** `Visitor.rng.seed = 4242` (TT:32).

### resume-after-stop
- **Does:** after a stop, `_carry_on` resumes the plan and building (V:1840-1861).
- **Numbers:** RESUME_PLANS (V:1641).
- **Modes:** park, exercise.
- **Scenario:** guest walking to a museum passes and enters a food stand.
- **Metrics:** reaches the museum (yes); extra seconds over a non-stop walk.
- **Staging:** `_resume` dict.

## G. Prices

### price-limit
- **Does:** most he will pay = `fair x wealth x (1 + 0.4 (happiness - 0.3)) x urgency x mascot` (V:2021-2034).
- **Numbers:** wealth 1.3 for a non-child tourist (V:2022); urgency 1.4 when hunger/thirst > 0.85 (V:2026-2028); mascot `1 + 0.2 x pull` (MK:96).
- **Modes:** park, exercise.
- **Scenario:** fixed guests, compute for each building type.
- **Metrics:** limit values (exact).
- **Staging:** `--shoptest` (shop_test.gd).

### price-refusal-gripe
- **Does:** above the limit: refused, `refusals` +1, a gripe; paid above 1.3 x fair: a gripe too (V:2045-2065). Value loses 0.01 a kind of gripe, at most 0.03 (G:852-853, 1050-1051).
- **Numbers:** as above.
- **Modes:** park, exercise.
- **Scenario:** food stand price x2; 200 hungry guests pass.
- **Metrics:** refusal share; mean Value part change (<= -0.01).
- **Staging:** `Game.set_type_price("food_stand", 48)`.

### souvenir-shopping
- **Does:** a trip with p 0.5 x (1 + 0.6 mascot pull) x (1 + 0.4 family) if excitement > 0.45 (V:2333, 2037-2039); in the shop the mood `lerp(0.45, 0.9, (excitement-0.3)/0.8)` +0.1 tourist adult, +0.1 child, max 0.95; odds `min(0.97, mood x cover)`; another item 0.35 x mood, at most 3 (SI:39-48, 118-216).
- **Numbers:** as above; items postcards $8, key chain $18, T-shirt $55, plush $50, guide $40, fossil cast $100 (G:270-275).
- **Modes:** park, exercise.
- **Scenario:** 300 guests at excitement 0.8 in a souvenir shop.
- **Metrics:** buy share; items a buyer; mean spend.
- **Staging:** `ShopItems.basket(v, b, purse)`; uses `Visitor.rng`.

### ticket-value
- **Does:** after 45 s in the park, Value adds `ticket_value`: bargain up to 0.1 when the felt worth `300 x (0.4 + 1.4 e + 0.24 tour)` beats 300, minus up to 0.0625 when the ticket is over 1.5 x worth; thoughts "expensive" / "value" (V:1489-1507, G:1028-1048).
- **Numbers:** WORTH_DULL 0.4, WORTH_SPAN 1.4, WORTH_TOUR 0.24 (G:837-839); VALUE constants (G:833-853).
- **Modes:** park, exercise.
- **Scenario:** frozen guests at excitement 0, 0.5, 1 with tickets 300 and 900.
- **Metrics:** Value part (exact).
- **Staging:** `--tickettest`.

## H. Viewing

### excitement-gain
- **Does:** each thought, `excitement += gain x 0.012 x bonus x thrill x tdt x (1 - e/cap)`, capped (V:1346-1355); cap `1.2 x clamp(0.55 + 0.15 (species-1), 0.55, 1) x (0.8 if upset)` (V:1552-1553).
- **Numbers:** as above; age thrill (V:63-67).
- **Modes:** park, exercise.
- **Scenario:** frozen adult 10 m from one dinosaur in clear sight, 120 s.
- **Metrics:** excitement at 30, 60, 120 s; cap with 1 and 4 species seen (0.66 and 1.2).
- **Staging:** `--sighttest` and `TT._watch()` (TT:149).

### species-seen
- **Does:** an animal in sight 5 s counts its species ("saw:" thought); a learner gets +0.05 x thrill (V:1248-1254).
- **Numbers:** 5.0 (V:1250), NEW_SPECIES 0.05 (TA:80).
- **Modes:** park, exercise.
- **Scenario:** walk past 4 exhibits.
- **Metrics:** species seen per guest at exit (REACH "species seen %.2f of %d", GT:284).
- **Staging:** `species_seen()`.

### hidden-animal-thought
- **Does:** if peering through cover more than 8 s and more than clear time, "hidden_dino" (V:1343-1347); view through cover counts below HIDDEN_SIGHT 0.35 (V:443).
- **Numbers:** 8.0 (V:1344).
- **Modes:** park, exercise.
- **Scenario:** `--showtest` hidden-animal part.
- **Metrics:** share with the thought after 60 s.
- **Staging:** `--sighttest`, `--showtest`.

### viewing-platform-bonus
- **Does:** on a path cell beside a "viewing" building, bonus 2 and the "platform" thought (PMAP:3297-3302, V:1349-1353); stopping there adds 4 s plus 2 x the stair walk (`_platform_here`, V:3161, 3171).
- **Numbers:** 2.0 (PMAP:3301).
- **Modes:** park, exercise.
- **Scenario:** a guest watching from a platform cell vs the next cell.
- **Metrics:** excitement after 30 s (ratio about 2 at low e).
- **Staging:** `_platform_here()`.

### tower-dome-view
- **Does:** using a tower, dome entrance or balloon, the eye moves there and range and bonus come from the data, not while on the stairs or in the tunnel (V:1328-1341).
- **Numbers:** tower range 70, bonus 2.5, height 10.15, time 15 (G:371); dome entrance 40, 3.0, 1.8, 20 (G:382); balloon 95, 2.5, 28, 60 (G:398).
- **Modes:** park, exercise.
- **Scenario:** `--viewtest`.
- **Metrics:** excitement gained in a visit; share of visitors who reach the deck.
- **Staging:** `--viewtest` prints PASS.

## I. Shows

### show-seek
- **Does:** every 2 s a free (strolling, watching, or on the way to a deferrable plan), not hurrying, no pressing need, leader looks for the nearest show within 60 m not seen in 90 s; goes if its view spot's crowd cost <= 0.6 (V:2486-2530, the check at V:2520).
- **Numbers:** SHOW_REACH 60, SHOW_LOOK 2, SHOW_BUSY 0.6, MOMENT_GAP 90 (V:2461-2470); shows listed every 1 s (PS:181-184).
- **Modes:** park, exercise.
- **Scenario:** `--showtest`: a hunt 40 m from 20 strolling parties.
- **Metrics:** share that come within 30 s; mean arrival time.
- **Staging:** `--showtest`.

### show-watch
- **Does:** at the spot, PAUSE 10-16 s; while the show lasts and under 2 s left, +3 s, up to 30 s total (V:2487-2492, 3141-3143).
- **Numbers:** SHOW_WATCH 10-16, SHOW_LONGEST 30 (V:2463-2464).
- **Modes:** park, exercise.
- **Scenario:** a hunt that lasts 60 s.
- **Metrics:** watch time per guest (<= 30).
- **Staging:** as above.

### show-thrill
- **Does:** first sight of each animal's show (90 s gap) adds THRILL x taste x thrill; a kind seen before x0.35 (V:2474-2483).
- **Numbers:** THRILL hunt 0.14, swim 0.09, giant 0.08, newborn 0.08 (V:2468); THRILL_AGAIN 0.35 (V:2469); Taste.SHOW (TA:55-61).
- **Modes:** park, exercise.
- **Scenario:** frozen guests of each taste see one hunt.
- **Metrics:** excitement jump (exact).
- **Staging:** `_moment(d, "hunt")`.

### kill-witness
- **Does:** a kill seen within view range with sight >= 0.5: thrill-seekers +0.2 x thrill ("saw_kill"); nature and family -0.25, upset (cap x0.8) ("kill_upset"); others a hunt moment (V:1928-1977).
- **Numbers:** KILL_THRILL 0.2, KILL_UPSET 0.25, KILL_CAP 0.8, KILL_SIGHT 0.5 (TA:74-78).
- **Modes:** park, exercise.
- **Scenario:** `TT._kill()` (TT:378).
- **Metrics:** excitement delta per taste; share upset.
- **Staging:** `Visitor.witness_kill(prey, hunter)`.

### dead-sick-unhappy-animal
- **Does:** seeing a dead animal: -0.04 Safety, "dead_dino"; sick: -0.015, "sick_dino"; comfort under 0.35: "unhappy_dino" (V:1240-1262, 1512-1513; DI:767).
- **Numbers:** DEAD_DINO 0.04, SICK_DINO 0.015 (G:855-856); UNHAPPY 0.35 (DI:767).
- **Modes:** park, exercise.
- **Scenario:** `--sick` start, a sick animal by a path.
- **Metrics:** share with "sick_dino"; mean Safety.
- **Staging:** `--sick` (M:4246).

### newborn-draw
- **Does:** a hatchling under 2 days draws up to NEWBORN_WOW, easing to 1 (DI:741-753); also a "newborn" show.
- **Numbers:** NEWBORN_WOW 1.5, NEWBORN_DAYS 2 (G:867-868).
- **Modes:** park, exercise.
- **Scenario:** `--parktest` newborn part.
- **Metrics:** `wow()` at age 0, 1, 2 days; arrival rate change.
- **Staging:** `--parktest`.

## J. Attractions

### museum-visit
- **Does:** museum chosen per destination-choice; 15 s; excitement +0.25 (learner +0.4) up to 1.2 (V:2276-2279).
- **Numbers:** as above.
- **Modes:** park, exercise.
- **Scenario:** 50 guests with excitement 0.3 at the museum.
- **Metrics:** excitement after (0.55); REACH "museum %" (GT:284).
- **Staging:** price $30 (G:351).

### staying-excitement-decay
- **Does:** resort guests' excitement x0.7 at the first thought of each day (V:1275-1278).
- **Numbers:** 0.7.
- **Modes:** park, exercise.
- **Scenario:** one staying guest across midnight.
- **Metrics:** excitement ratio (0.7).
- **Staging:** set `staying = true`.

### play-area
- **Does:** a party with children picks a play area (fewer than 2 kinds played); 14 s; a child +0.04 x (1.4 family), adults +0.02 x (1.4 family) and energy +0.2 (V:2298-2310).
- **Numbers:** PLAY_CHILD 0.04, PLAY_FAMILY 0.02, PLAY_TIME 14 (G:894-896); FAMILY_PLAY 1.4 (TA:69).
- **Modes:** park, exercise.
- **Scenario:** `--kids` (two play areas with families).
- **Metrics:** play value per member; share of family parties who play.
- **Staging:** `--kids`.

## K. Rides

### tour-queue
- **Does:** at a tour station: QUEUE, 80 s patience; then "queue" thought and choose again (V:3092-3095, 806-812).
- **Numbers:** 80 (V:3094).
- **Modes:** park, exercise.
- **Scenario:** a station with no jeep (or track under 6 cells) and 10 parties.
- **Metrics:** time to leave the queue (80 s); "queue" thought share.
- **Staging:** no pressing-need interrupt in the queue.

### tour-boarding
- **Does:** the jeep leaves with 6 waiting, after 10 s with anyone waiting, or 4 s with the owner; whole parties only (VE:1311-1333); open only with track >= 6 and a path door (VE:1294).
- **Numbers:** TOUR_SEATS 6 (VE:28); 10 s (VE:1315).
- **Modes:** park, exercise.
- **Scenario:** parties of 4 and 3 arrive together.
- **Metrics:** seats used per tour; wait from QUEUE to RIDE.
- **Staging:** price $50 per head (G:392).

### tour-ride
- **Does:** riders move with the jeep at 4.5 m/s, see with bonus 2, needs x0.35; at the end +0.05 amenity, "tour" (V:3320-3334).
- **Numbers:** TOUR_SPEED 4.5 (VE:27); 2.0 (V:1349).
- **Modes:** park, exercise.
- **Scenario:** a full tour round a 2-exhibit track.
- **Metrics:** excitement gained a tour; ride seconds.
- **Staging:** REACH "tour %" (GT:284).

### balloon-lure
- **Does:** every 5 s, a balloon with room picks among walking leaders within 45 m who haven't viewed, have >= 60 s left, needs <= 0.3, energy >= 0.4; each with p 0.5 if they can pay and accept the price (BA:281-299).
- **Numbers:** LURE_RANGE 45, LURE_EVERY 5 (BA:28-29); 0.5 (BA:298).
- **Modes:** park, exercise.
- **Scenario:** `--balloons`, 40 parties strolling past.
- **Metrics:** lured per minute; share of eligible lured.
- **Staging:** balloon RNG seeded per field (BA:83).

### balloon-ride
- **Does:** queue patience 90 s; board wait 8 s once one party is aboard; up to 3 parties; aloft wait 240 s; +0.04 amenity at the end (V:3663-3703; BA:21-27).
- **Numbers:** BOARD_WAIT 8, CLIMB 2.2, SINK 1.6, CRUISE 4.5, REACH 110, CIRCLE_TIME 16, CIRCLE_R 16 (BA:21-27); parties 3, altitude 28 (G:399).
- **Modes:** park, exercise.
- **Scenario:** 5 parties queue at once.
- **Metrics:** parties per flight; "balloon_queue" share; flight seconds.
- **Staging:** price $60 a head (G:396).

## L. Buses

### bus-plan
- **Does:** a route over 60 cells may go by bus if `BusLines.plan` beats walking, with slack `1.05 + 0.3 (1 - energy)`; not if the trip would not end 45 s before he leaves, or a need would turn urgent on the way to or at the stop (wait x1.5) (V:2766-2846).
- **Numbers:** BUS_WALK 60, STOP_WALK 40, BUS_TIME_SPARE 45 (V:29-44); WAIT_SPARE 1.5 (V:2830); BL ROAD 1.35, DWELL 9, CHANGE 8, NEAR_STOPS 3, RIDE_WEIGHT 0.5 (BL:30-40).
- **Modes:** park, exercise.
- **Scenario:** `--buslinetest`.
- **Metrics:** share of > 60-cell trips by bus; planned vs taken seconds (`--disperse` "bus trips planned %.0f s, took %.0f s", GT:192).
- **Staging:** `--buslinetest` prints PASS.

### bus-ride-out
- **Does:** a new party's first pick, with buses running, rides out with p 0.35 to the best of 6 random exhibits over 150 m away (V:2590-2620).
- **Numbers:** RIDE_OUT 0.35, RIDE_OUT_M 150 (V:41-42).
- **Modes:** park, exercise.
- **Scenario:** `--demo --disperse` with a bus line.
- **Metrics:** share of parties whose first plan is a ride; REACH share past 150 m.
- **Staging:** `--busfit` with `--load`.

### bus-stop-wait
- **Does:** WAIT_BUS with 120 s patience; then "bus_slow" and walk (V:3072-3074, 800-803).
- **Numbers:** BUS_PATIENCE 120 (V:33).
- **Modes:** park, exercise.
- **Scenario:** a stop whose bus is held away.
- **Metrics:** give-up time; share giving up.
- **Staging:** `--bustest`, `--stopgonetest`.

### bus-boarding
- **Does:** at a stop: riders for here or stranded get off; waiting guests board while seats + party <= 22; staff after guests; dwell 4 s; a bus too close behind another waits up to 20 s (VE:1445-1520, 1370-1385).
- **Numbers:** BUS_ROOM 22, BUS_DWELL 4, BUS_SEATS 16 (VE:31-35); HOLD_MOST 20, SPACING 0.6 (BL:44-45); DOOR_GAP 0.25, DOOR_PACE 2.2, DOOR_SWING 0.6, DOOR_LIMIT 45 (VE:1631-1641).
- **Modes:** park, exercise.
- **Scenario:** 30 guests in 10 parties at a stop.
- **Metrics:** boarded on first call (<= 22); parties split (0).
- **Staging:** `--seattest`.

### bus-stranded
- **Does:** aboard over 300 s or the stop gone: off at the next doors (V:2888-2896).
- **Numbers:** BUS_RIDE_PATIENCE 300 (V:35).
- **Modes:** park, exercise.
- **Scenario:** remove the destination stop mid-ride.
- **Metrics:** off at next stop (yes).
- **Staging:** `--stopgonetest`.

### bus-change-lines
- **Does:** a trip of legs: off at a shared stop, wait again for the next line (V:2899-2921).
- **Numbers:** CHANGE 8 (BL:34).
- **Modes:** park, exercise.
- **Scenario:** `--buslinetest` "a ride with a change of line".
- **Metrics:** trips with changes completed; wait at the change.
- **Staging:** as above.

## M. Crowd drawing (drawing only unless noted)

### walk-lanes
- **Does:** a walking leader keeps to the right of the path in a lane by width (count of path cells either side, up to 3), at `mid + w (0.15 + 0.6 frac)`, room 0.8 m with a party, 0.4 alone (GZ:1017-1033).
- **Numbers:** LANE_HALF 1.0, LANE_ROOM_PARTY 0.8, LANE_ROOM_ALONE 0.4 (GZ:213-215).
- **Modes:** park, exercise.
- **Scenario:** `--crowdtest` lanes check on `CT._ground()`.
- **Metrics:** mean lateral offset by direction (opposite signs); share drawn on path.
- **Staging:** `CT._settle(all, secs)` calls `_present(0.1)`.

### children-run-ahead
- **Does:** 60% of children (by hash) run ahead `1.6 x (1 + sin(...))` m while walking (GZ:1005-1014).
- **Numbers:** LANE_AHEAD 1.6 (GZ:216); 0.6 (GZ:1008).
- **Modes:** park, exercise.
- **Scenario:** 50 family parties walking.
- **Metrics:** share of children ahead of the leader; max distance (<= 3.2 m).
- **Staging:** drawing only.

### rail-watchers
- **Does:** a watching party (PAUSE with a target 3-70 m away) steps toward the animal to the path's edge (up to 5 m in 0.5 steps), front row 0.2 back, a third of adults 0.6 further back, spread sideways (GZ:900-929).
- **Numbers:** RAIL_REACH 5, RAIL_BACK 0.2, ROW 0.6 (CR:18-20); WATCH_REACH 70 (V:960).
- **Modes:** park, exercise.
- **Scenario:** `--crowdtest` rail check.
- **Metrics:** distance to the path edge; second-row share (~1/3 of non-children).
- **Staging:** `CT._rail_gd` (CT:328) is the GDScript reference.

### queue-lines
- **Does:** queues and bus waits form a line along the longest straight run of path (up to 6 cells), 0.7 m apart, 0.65 m between rows, at most 3 rows (GZ:931-962); order from `Crowd.flush_lines` (CR:83-96).
- **Numbers:** LINE_GAP 0.7 (CR:21).
- **Modes:** park, exercise.
- **Scenario:** `--crowdtest` line check.
- **Metrics:** spacing (0.7); rows used.
- **Staging:** `CT._line_gd` (CT:367).

### push-apart
- **Does:** drawn bodies closer than 0.6 m are eased apart, at most 0.36 m from their place (GZ:580-598; PS:174).
- **Numbers:** PERSONAL_SPACE 0.6, PUSH_MAX 0.36 (PS:58-59).
- **Modes:** park, exercise.
- **Scenario:** 40 guests on 4 cells.
- **Metrics:** min drawn pair distance; max offset.
- **Staging:** drawing only.

### poses
- **Does:** while watching, poses by style (child point/cheer, senior hands behind, camera...), in the rain folded/shade (GZ:877-898).
- **Numbers:** lists in GZ:884-897.
- **Modes:** park, exercise.
- **Scenario:** `--posetest`.
- **Metrics:** pose share per style.
- **Staging:** drawing only.

### seats-sit
- **Does:** a resting party takes seats within 9 m and walks to them at 1.9 m/s (V:976-1005).
- **Numbers:** SEAT_REACH 9 (V:257).
- **Modes:** park, exercise.
- **Scenario:** `--crowdtest` seats.
- **Metrics:** share seated within 5 s.
- **Staging:** drawing only.

### deck-standing
- **Does:** on a tower, dome or platform deck people take free spots (`Deck.free_spots`, `claim`), stairs at 1.25 m/s, 0.6 s between members, hurry through tunnels over 30 s (V:324-326; deck.gd:214-220).
- **Numbers:** WAY_SPEED 1.25, WAY_LONGEST 30, WAY_LAG 0.6 (V:324-326); BODY 0.27 (`scripts/world/deck.gd`:15).
- **Modes:** park, exercise.
- **Scenario:** `--viewtest`.
- **Metrics:** stair time; spots used.
- **Staging:** the stair walk is also simulated time (service-durations).

## N. Crowding

### crowding-penalty
- **Does:** `Game.crowding` = guests / path points (min 8), every 2 s (PS:186-189); Crowding part `-clamp((crowding - 2.5) x 0.06, 0, 0.08)`, "crowded" below -0.03 (V:1515-1517).
- **Numbers:** CROWD_START 2.5, CROWD_PENALTY 0.08 (G:869-870).
- **Modes:** park, exercise.
- **Scenario:** small park, 300 guests on 80 path cells.
- **Metrics:** Crowding part; "crowded" share.
- **Staging:** `--crowd=N`.

### crowd-avoid
- **Does:** guests per 16-cell block counted every 2 s; cost `clamp((n - 8) x 0.03, 0, 1.2)` against destinations; shows skipped over 0.6 (PS:42-47, 329-345; V:2520).
- **Numbers:** CROWD_BLOCK 16, CROWD_FREE 8, CROWD_COST 0.03, CROWD_COST_MAX 1.2.
- **Modes:** park, exercise.
- **Scenario:** two equal exhibits, 100 guests parked at one.
- **Metrics:** share of new choices to the empty one.
- **Staging:** `ParkSim.crowd_cost(p)`.

## O. Weather

### storm-shelter-seek
- **Does:** in a storm and not within 22 m of a shelter, a guest choosing goes to his room, a storm shelter, or a hotel lobby (V:2317-2322, 1556-1564); a resort as shelter waits 10 s in the lobby (V:3086-3089, 3113-3115).
- **Numbers:** 22 m (V:1563); `is_stormy` = storm > 0.5 (EV:92); storm ramps by dt/8 (EV:145).
- **Modes:** park, exercise.
- **Scenario:** `--storm` (120 s at 0.75, M:2643) with a shelter.
- **Metrics:** share sheltered after 30 s; mean distance walked.
- **Staging:** `Game.events.force_storm(duration, strength)` (EV:96).

### storm-soak
- **Does:** unsheltered, not on a deck or ride: `_soaked += tdt x storm/0.7`; over 15 s "storm"; Weather part `-0.08 x min(1, soaked/15)` (V:1394-1398, 1514).
- **Numbers:** STORM_PENALTY 0.08 (G:862).
- **Modes:** park, exercise.
- **Scenario:** frozen guest in the open, storm 0.75, 30 s.
- **Metrics:** seconds to the thought (~14); Weather part.
- **Staging:** as above.

### storm-hurry
- **Does:** walking guests hurry x1.25 (not fleeing, no emergency); no passing stops, no shows; rain poses (V:1273, 1450; GZ:445; V:2502; GZ:883).
- **Numbers:** RAIN_HURRY 1.25 (V:57).
- **Modes:** park, exercise.
- **Scenario:** `--crowdtest` rain hurry (`_move(1.0)`).
- **Metrics:** speed ratio (1.25).
- **Staging:** `_hurry` flag.

### storm-arrivals
- **Does:** storm factor on the arrival rate: 0.55, 0.3 when severity >= 0.85 (PS:449-451).
- **Numbers:** SEVERE_MIN 0.85 (EV:27).
- **Modes:** park, exercise.
- **Scenario:** `report()` in a forced storm of 0.75 and 0.9.
- **Metrics:** `storm_f`.
- **Staging:** as above.

## P. Panic

### flee-loose-carnivore
- **Does:** a leader not riding or hidden, with a loose awake uncarried carnivore within 28 m, takes fright: fear 1, "escape", FLEE to the nearest gate at 3.8 m/s; energy drains x2.5 (V:1301-1328; GZ:392-393, 444).
- **Numbers:** 28.0 (V:1302), RUN_SPEED 3.8 (V:55).
- **Modes:** park, exercise.
- **Scenario:** `--breach` (M:4233) or set a carnivore `loose` 20 m from 20 guests.
- **Metrics:** share fleeing within 2 s; time to exit; Safety part (-0.8).
- **Staging:** fear never decays (only `maxf`, V:1310): every fled guest leaves with -0.8 Safety.

### panic-spread
- **Does:** each runner alarms (up to 64 alarms, kept 5 s); a guest within 12 m of an alarm with hops < 2, after 0.07 s per meter, catches it at fear 0.5 (CR:26-30, 52-71).
- **Numbers:** PANIC_REACH 12, PANIC_HOPS 2, PANIC_LASTS 5, PANIC_WAVE 0.07, PANIC_FEAR 0.5.
- **Modes:** park, exercise.
- **Scenario:** `--crowdtest` panic part.
- **Metrics:** guests fleeing beyond 28 m of the animal; spread radius.
- **Staging:** `Crowd.reset()` between runs.

### guard-calm
- **Does:** within 18 m of a guard, fear x0.5 and panic from others is not caught; "guard_help"; no fright collapse (V:1307-1319).
- **Numbers:** CALM 18, FEAR 0.5 (GU:22-23).
- **Modes:** park, exercise.
- **Scenario:** `--securitytest` "keeps his head".
- **Metrics:** fear; share fleeing by panic.
- **Staging:** `--securitytest`.

### titan-scare
- **Does:** the giant within 50 m frightens guests like a carnivore (V:1303; TI:96-97).
- **Numbers:** SCARE 50 (TI:36).
- **Modes:** park only.
- **Scenario:** `--titan=X,Z` near guests.
- **Metrics:** share fleeing.
- **Staging:** `--titantest`.

### fright-collapse
- **Does:** a guest who saw the animal (not guarded) rolls 5% once; 3-10 s later collapses: "fright_fall" if fleeing with p 0.5, else "panic" (V:1316-1320, 3455-3459).
- **Numbers:** FRIGHT_CHANCE 0.05 (ME:42).
- **Modes:** park, exercise.
- **Scenario:** 400 guests frightened.
- **Metrics:** collapses / frightened (0.05); delay distribution.
- **Staging:** `--disperse` EMERGENCIES "frights %d" (GT:301).

### carnivore-hunts-guest
- **Does:** a loose carnivore with hunger > 0.3 hunts the nearest valid guest within 40 m; a guard within 12 m shields (DI:1936, 2457-2472, 2626-2650).
- **Numbers:** 40 (DI:2459); 0.3 (DI:1936); SHIELD 12 (GU:21).
- **Modes:** park, exercise.
- **Scenario:** `--preytest`.
- **Metrics:** time to the first strike; guests struck per minute loose.
- **Staging:** `--preytest`, `--breach`.

### maul-or-kill
- **Does:** a struck guest survives mauled with p 0.7 (critical case), feeding the attacker 0.25 hunger; else killed (V:3407-3418).
- **Numbers:** MAUL_SURVIVE 0.7 (ME:44).
- **Modes:** park, exercise.
- **Scenario:** 200 `take_damage` calls.
- **Metrics:** mauled share (0.7).
- **Staging:** `Medical.causes["mauled"]`.

### guest-death
- **Does:** each death adds four 0-happiness feedback entries and charges $5,000 (G:1940-1949).
- **Numbers:** DEATH_COMPENSATION 5000 (G:97).
- **Modes:** park, exercise.
- **Scenario:** one death in a park with 50 feedback entries of 0.8.
- **Metrics:** rating drop (from 4.0 to 3.68); Compensation.
- **Staging:** DAY line `deaths=` (M:5067).

## Q. Litter

### litter-drop
- **Does:** 8-40 s after food or drink, with p `litter_pressure` 0.3 litter on the cell (V:752-755); each thought also p `0.006 x steps x pressure` for 0.15 (V:1372-1373); only on path cells, capped 3 (UK:62; `native/src/map_kernel.zig`:136).
- **Numbers:** as above.
- **Modes:** park, exercise.
- **Scenario:** 200 guests, no cleaners, food and drink stands.
- **Metrics:** litter added per guest-hour; dirty tiles share (> 0.6, UK:109).
- **Staging:** `--cleantest`.

### litter-pressure
- **Does:** every 0.5 s, `clamp((guests - capacity)/(capacity x 0.5), 0, 1)` with capacity `30 + 80 x cleaners` (ST:135-136, 430-431).
- **Numbers:** FREE_GUESTS 30, GUESTS_PER_CLEANER 80 (ST:61-63).
- **Modes:** park, exercise.
- **Scenario:** 120 guests with 1 cleaner (capacity 110).
- **Metrics:** pressure (0.18).
- **Staging:** `Game.staff.litter_pressure`.

### litter-perception
- **Does:** `dirt` eases toward litter near him (`(center + 0.5 x 4 neighbors)/3`, UK:71-79) at `1 - 0.96^steps`; over 0.6 for 8 s, "dirty"; Cleanliness `-0.12 x clamp(dirt x 1.5)` (V:1360-1370, 1518).
- **Numbers:** LITTER_PENALTY 0.12 (G:871).
- **Modes:** park, exercise.
- **Scenario:** guest standing on litter 1.0 for 60 s.
- **Metrics:** dirt after 30 s; seconds to "dirty"; Cleanliness part.
- **Staging:** `map.add_litter(c, x)`.

### cleaner-sweep
- **Does:** every 1.5 s an idle cleaner picks the path tile with most litter >= 0.14 scored `amount - dist x 0.015`, skipping others' targets; walks at 1.7 m/s; sweeps 3 s at 0.6 a second (neighbors half, UK:82); with nothing to sweep walks to one of 4 random guests (CL:15-19, 37-128).
- **Numbers:** PACE 1.7, SWEEP_RATE 0.6, SWEEP_FROM 0.14.
- **Modes:** park, exercise.
- **Scenario:** `--cleantest` (scraps everywhere, all swept).
- **Metrics:** litter removed per cleaner-minute; time to clean 20 tiles.
- **Staging:** cleaner RNG per hut (CL:31).

### litter-warning
- **Does:** every 10 s, over 12% dirty tiles posts one warning a day (EV:244-257).
- **Numbers:** 0.12 (EV:246).
- **Modes:** park, exercise.
- **Scenario:** as litter-drop.
- **Metrics:** day of first warning.
- **Staging:** `--scratch`/`--crowd` "littered tiles %d%%" (M:5107).

## R. Scenery

### scenery-gain
- **Does:** every 2 s, gardens and decorations within 12 m are noted once per type; Amenities adds SCENERY_GAIN by count x taste (V:1374-1377, 3706-3727, 1485).
- **Numbers:** SCENERY_GAIN [0, 0.03, 0.045, 0.055, 0.06], SCENERY_NEAR 12 (G:885-886).
- **Modes:** park, exercise.
- **Scenario:** `--scenerytest`.
- **Metrics:** Amenities per number of kinds seen.
- **Staging:** amenity cap 0.2 (+0.05 family) applies to the sum.

### grass-overgrown
- **Does:** `scruff` eases to the grass untidiness beside him; over 0.45 "overgrown"; Scenery `-0.06 x clamp(scruff x 1.25) x untidy` (V:1387-1393, 1520). Grass grows over GROW_DAYS 2, untidy 0.55-0.9 (GR:16-19).
- **Numbers:** GRASS_PENALTY 0.06 (G:873).
- **Modes:** park, exercise.
- **Scenario:** `--grasstest`.
- **Metrics:** "overgrown" share; Scenery part.
- **Staging:** `--grasstest` (`g.set_cuts`).

### neglected-garden
- **Does:** a planted garden with care < 0.35 seen: "neglected_garden", -0.03 x untidy; care falls to 0 over 1.25 days (V:3724-3727; GR:102-106).
- **Numbers:** GARDEN_PENALTY 0.03 (G:882), CARE_DAYS 1.25 (GR:23).
- **Modes:** park, exercise.
- **Scenario:** `--grasstest` garden part.
- **Metrics:** thought share; Scenery part.
- **Staging:** `g.tended_at[origin]`.

### wild-livestock
- **Does:** every 2 s, wild goats and pigs within 16 m: `pests` eases 0.2 toward 1 if >= 7; over 0.45 "wild_pests" (-0.05); 1-4 near: "saw_wild" (+0.02 x scenery) (V:1466-1474, 1520-1521).
- **Numbers:** WILD_NEAR 16, WILD_FEW 4, WILD_MANY 7, WILD_HAPPINESS 0.02, WILD_PENALTY 0.05 (G:876-880).
- **Modes:** park, exercise.
- **Scenario:** 8 wild goats on a path cell by a frozen guest.
- **Metrics:** seconds to "wild_pests"; Scenery part.
- **Staging:** `--livestock` / `--wildtest`.

### gardener-work
- **Does:** every 2 s an idle landscaper picks a garden within 40 cells with care < 0.7 (score `1.4 - care - dist x 0.004`), a path block with grass >= 0.35, else a verge >= 0.5; mows 5 s, tends 7 s; stays home if a dinosaur shares his region (GA:14-23, 198-282).
- **Numbers:** WORK_RADIUS 40, MOW_TIME 5, TEND_TIME 7, MOW_FROM 0.35, TEND_BELOW 0.7, VERGE_FROM 0.5.
- **Modes:** park, exercise.
- **Scenario:** `--grasstest`.
- **Metrics:** blocks mowed per landscaper-hour; mean grass length on path blocks.
- **Staging:** `st.set_employed("landscaping", n)`.

## S. Emergencies

### ordinary-emergency
- **Does:** each thought, p `base_rate x risk x tdt`; risk x1.5 on a clear day 0.35-0.7, senior x2.5, child x0.6, energy < 0.15 x2, thirst > 0.85 x2; kinds fall, allergy, asthma, faint (hot/thirsty), heart (senior, or adult 15%) (V:3449-3479).
- **Numbers:** `base_rate = 1/(1000 x 480 x 1.2)` (ME:35-40, 81-82).
- **Modes:** park, exercise.
- **Scenario:** `--disperse` over 5 days with 300 guests.
- **Metrics:** ordinary emergencies per 1,000 guest-days (EMERGENCIES line, GT:301; expect about 1); mean risk vs 1.2.
- **Staging:** `Medical.guest_seconds`, `risk_seconds`, `causes` (ME:75-77).

### emergency-dispatch
- **Does:** a minor case within 36 m of a clinic is walked in by the party; else the nearest free paramedic, or the helicopter for a critical case if `by_air < by_road` (`dist/(10 x 0.75) + 5` vs `dist/(32 x 0.8) + 3 + 12`) (ME:248-274).
- **Numbers:** HELP_WALK 36 (ME:50); SPEED 10 (MD:13); CRUISE_SPEED 32, SPOOL_TIME 3 (HE:24, 30).
- **Modes:** park, exercise.
- **Scenario:** `--medtest`.
- **Metrics:** dispatch kind per distance; response seconds.
- **Staging:** `g.collapse("fall")`; clinic via `main._place_with_road`.

### emergency-clock
- **Does:** an unreached case counts down 150 s (minor) or 90 s (critical), at half speed with a guard within 3.5 m; at 0, mauled guests die, others are evacuated (ME:89-111, 231-245).
- **Numbers:** MINOR_LIMIT 150, CRITICAL_LIMIT 90 (ME:45-46); AID_SLOW 0.5, AID_REACH 3.5 (GU:24-25).
- **Modes:** park, exercise.
- **Scenario:** a collapse with no clinic; again with a guard beside.
- **Metrics:** time to failure (150 / 300).
- **Staging:** `case["left"]` can be set.

### medic-treat
- **Does:** paramedic buggy at 10 m/s (0.65 off road), on foot where no road; treats within 4 m for 8 s; critical cases carried to the clinic (MD:13-15, 275-345).
- **Numbers:** as above.
- **Modes:** park, exercise.
- **Scenario:** `--medtest`.
- **Metrics:** response time vs distance.
- **Staging:** as above.

### clinic-walk-in
- **Does:** walked to the clinic at half pace (DOWN flag, GZ:444), 15 s inside (V:3135-3140).
- **Numbers:** x0.5; 15 s.
- **Modes:** park, exercise.
- **Scenario:** a fall 20 m from a clinic.
- **Metrics:** total time to treated.
- **Staging:** `help_to(b)` (V:3534).

### emergency-witness
- **Does:** guests within 20 m witness (ME:127-130); help failing costs witnesses "no medic" -0.05 and the patient "no help" -0.3 (G:857-858; V:3583).
- **Numbers:** WITNESS_RANGE 20 (ME:51).
- **Modes:** park, exercise.
- **Scenario:** a failed case among 10 guests.
- **Metrics:** Safety part of witnesses.
- **Staging:** `--medtest`.

### stand-up-after
- **Does:** treated: "treated" thought, energy at least 0.5, walks on (V:3519-3531).
- **Numbers:** 0.5 (V:3527).
- **Modes:** park, exercise.
- **Scenario:** treat on the spot.
- **Metrics:** energy after.
- **Staging:** `--medtest`.

## T. Leaving

### leave-conditions
- **Does:** walking or watching, leaves when time is over `max_time`, or energy <= 0.02 after 60 s, or happiness < 0.15 after 60 s (V:1460-1462).
- **Numbers:** as above.
- **Modes:** park, exercise.
- **Scenario:** seeded `--scratch` days.
- **Metrics:** share of leavers by reason (add a tally); mean stay (REACH "stayed %.0f game-s", GT:284).
- **Staging:** `Visitor.log_exits = true` gives `exit_log` (V:3395-3399).

### route-out
- **Does:** to the gate nearest in a straight line that can be reached (V:3359-3370); party leaves together.
- **Numbers:** n/a.
- **Modes:** park, exercise.
- **Scenario:** `--entrancetest` "leaving by the nearer".
- **Metrics:** share leaving by the nearer gate.
- **Staging:** `--entrance2`.

### exit-feedback
- **Does:** at exit: "few_dinos" if no fear and excitement < 0.25; taste verdict; feedback recorded (V:3379-3402; G:1933-1937).
- **Numbers:** 0.25 (V:3391).
- **Modes:** park, exercise.
- **Scenario:** any day run.
- **Metrics:** "few_dinos" share (`--feedback`).
- **Staging:** as above.

### resort-booking
- **Does:** at 0.7 of `max_time`, an adult or senior with a resort in reach rolls `chance = clamp((h-0.45) x 2) x (1.3 tourist / 0.35 local) x clamp(1.6 - 0.6 r, 0, 1.2)`; nights 1 + enjoy (0-2) + novelty (0-2) + 1 tourist - round((r-1) x 3), +1 bargain (r <= 0.7), local max 1, MAX 5, afford `int(cash x 0.9)/price`; a refusal over 1.3 with h > 0.6 is "pricey_room" (V:3188-3299).
- **Numbers:** MAX_NIGHTS 5 (V:59); price $250, 48 rooms (G:358).
- **Modes:** park, exercise.
- **Scenario:** `--lodgetest` or a resort in `--demo`, 2 days.
- **Metrics:** booking share of eligible; nights mean; `--scratch` "resort guests %d" (M:5107).
- **Staging:** `resort_plan(b)` is pure given state.

### park-closed
- **Does:** when the park closes, day guests walking or watching leave; under 0.7 of their time, "sent_home" (Value -0.05) (V:1453-1455, 3339-3345).
- **Numbers:** CLOSED_PENALTY 0.05 (G:863).
- **Modes:** park, exercise.
- **Scenario:** `--parktest` close part.
- **Metrics:** seconds to empty; "sent_home" share.
- **Staging:** `--parktest`.

## U. Happiness and rating

### happiness-sum
- **Does:** `0.4 + Dinosaurs 0.45 x min(e,1) + Amenities + Value + Safety + Weather + Crowding + Cleanliness + Scenery`, clamped (V:1477-1546). Safety = +0.03 saw guard - 0.06 rowdy - 0.8 x fear - 0.04 dead - 0.015 sick - 0.3 no help - 0.05 saw no help (V:1512-1513).
- **Numbers:** G:830-896.
- **Modes:** park, exercise.
- **Scenario:** frozen guests with set fields.
- **Metrics:** each part (exact).
- **Staging:** `--feedback` "parts:" (M:5157).

### rating
- **Does:** rating = mean happiness of the last 50 feedback entries x 5 (G:1729-1738); feedback keeps 100.
- **Numbers:** 50, 100 (G:1724, 1734).
- **Modes:** park, exercise.
- **Scenario:** seeded multi-day.
- **Metrics:** DAY `rating=` (M:5067); star counts (`--feedback`).
- **Staging:** as above.

### taste-verdict
- **Does:** from half the visit and at exit: thrill met by a kill/hunt or a carnivore; nature by 2 herbivores (or 1 and scenery); family by play, amenity >= 0.1 or a newborn; learner by the museum or 3 species (V:1986-2003).
- **Numbers:** V:1991-1999.
- **Modes:** park, exercise.
- **Scenario:** `TT._verdicts()` (TT:210).
- **Metrics:** "taste_no_*" share per taste.
- **Staging:** `--tastetest`.

## V. Vehicles and people

### guest-yield-traffic
- **Does:** a guest about to step on a road waits while a vehicle moving >= 1 m/s within 18 m is coming (side allowance half-width + 1 m), at most 3.5 s, then crosses at x1.45; one already in the road hurries x1.45 (GZ:250-253, 268-300, 413-435).
- **Numbers:** YIELD_NEAR 18, YIELD_ROLL 1.0, YIELD_LIMIT 3.5, YIELD_HURRY 1.45.
- **Modes:** park, exercise.
- **Scenario:** `--movetest` crossing case.
- **Metrics:** wait at the curb; guests in a vehicle's path.
- **Staging:** `--movetest` prints MOVE lines.

### vehicle-waits-for-people
- **Does:** a vehicle stopped for someone on foot asks staff to step aside after 1 s; after 4 s creeps at 1.2 m/s (DR:654-684).
- **Numbers:** 1.0, 4.0, 1.2 (DR:658-684).
- **Modes:** park, exercise.
- **Scenario:** a bus on a road crowded by a crossing party.
- **Metrics:** held seconds; creeps.
- **Staging:** `--movetest`, `--vehiclebodytest` (`--vbodylog` prints a person run down).

### vehicle-parts-guests
- **Does:** guests drawn out of a vehicle's body (drawing only) (DR:2461-2475; PS:176).
- **Numbers:** PART_SIDE 0.35, PART_END 0.5, PART_AHEAD 0.5.
- **Modes:** park, exercise.
- **Scenario:** bus at a stop with a queue.
- **Metrics:** drawn guests inside the body (0).
- **Staging:** drawing only.

### staff-step-aside
- **Does:** staff asked to make way step 0.6 m (+0.3) aside for 5 s at x1.3 speed (SW:139-196).
- **Numbers:** ASIDE_ROOM 0.6, ASIDE_EXTRA 0.3, ASIDE_FOR 5.
- **Modes:** park, exercise.
- **Scenario:** a cleaner on a service road with a jeep behind.
- **Metrics:** delay to the jeep.
- **Staging:** `--staffbustest`.

## W. Staff

### ranger-job-order
- **Does:** every 0.5 s: manual treat, manual tranquilize, loose carnivores, loose herbivores, sick, spay, catch; nearest idle jeep in a fitting drive zone (ST:974-1008, 1023).
- **Numbers:** CREW ranger 2 (ST:23).
- **Modes:** park, exercise.
- **Scenario:** `--breach --sick` with 2 jeeps.
- **Metrics:** order served; time to assign.
- **Staging:** `--jobtest`.

### ranger-tranq
- **Does:** chase until within 14 m, aim 1.5 s, dart; then guard, or pick up within 5 m and drive home (VE:1201-1257).
- **Numbers:** 14.0, 1.5, 5.0; SPEED 11 (VE:22); `Jobs.SLEEP` 90, TOP_UP 60 (JO:13-14).
- **Modes:** park, exercise.
- **Scenario:** `--breach`.
- **Metrics:** seconds loose; DAY `returned=` (M:5067).
- **Staging:** `--dinos` prints jeep status.

### ranger-treat-spay
- **Does:** within 9 m: treat 4 s, spay 10 s (VE:1068-1086).
- **Numbers:** SPAY_TIME 10 (VE:24).
- **Modes:** park, exercise.
- **Scenario:** `--sick`.
- **Metrics:** time from sick to treated.
- **Staging:** `--jobtest`.

### maintenance-work
- **Does:** fences: drive within 5 m, 4 s (8 s by boat); buildings 6 s (VE:1014-1058).
- **Numbers:** as above.
- **Modes:** park, exercise.
- **Scenario:** break 3 buildings.
- **Metrics:** downtime per breakdown.
- **Staging:** `b.set_broken(true)`.

### building-breakdowns
- **Does:** every 10 s, p `(0.24 + min(0.6, (customers - at_fix) x 0.006)) x 10/480` (EV:225-230).
- **Numbers:** EV:229.
- **Modes:** park, exercise.
- **Scenario:** 5 days with `--scratch`.
- **Metrics:** breakdowns a building-day; `--scratch` "broken buildings %d".
- **Staging:** EV RNG seeded "events".

### guard-patrol
- **Does:** once a second decides; patrol to one of 5 random guests within 70 cells of the post, pause 3-8 s (GU:56-139, 191-212).
- **Numbers:** WORK_RADIUS 70, SPEED 1.6, RUN 3.4.
- **Modes:** park, exercise.
- **Scenario:** `--securitytest`.
- **Metrics:** share of guests within 12 m of a guard over time.
- **Staging:** GUARDS_ON_FOOT 2 (ST:35).

### guard-threat
- **Does:** with a threat for the post, goes to the guest nearest it within 60 m (GU:95-106; ST:726).
- **Numbers:** THREAT_NEAR 60 (GU:28).
- **Modes:** park, exercise.
- **Scenario:** `--breach` with a post.
- **Metrics:** guard reaction seconds.
- **Staging:** `--securitytest`.

### guard-first-aid
- **Does:** goes to a guest who is down, gives aid within 3.5 m (clock x0.5) (GU:59-69, 120-130).
- **Numbers:** AID_REACH 3.5, AID_SLOW 0.5.
- **Modes:** park, exercise.
- **Scenario:** `--securitytest` first aid.
- **Metrics:** case clock rate.
- **Staging:** as above.

### guard-shield-and-seen
- **Does:** carnivores cannot take guests within 12 m of a guard; guests who see one within 12 m: "saw_guard" +0.03 (V:1385-1386; DI:2649).
- **Numbers:** SEEN 12, SHIELD 12; GUARD_HAPPINESS 0.03 (G:860).
- **Modes:** park, exercise.
- **Scenario:** `--securitytest`.
- **Metrics:** "saw_guard" share.
- **Staging:** as above.

### security-scene
- **Does:** with >= 40 guests and open, each restaurant and resort rolls p 1/(4 x 480) a second; a guard or cart must reach within 45 s, then 8 s to settle; failure costs $1,000 and "rowdy_guest" to guests within 24 m (SE:26-35, 65-103, 194-210).
- **Numbers:** as cited.
- **Modes:** park, exercise.
- **Scenario:** `Game.security.start_scene(b)`.
- **Metrics:** settled / failed; reach time.
- **Staging:** cart ARRIVE 7 (SC:13).

### security-theft
- **Does:** souvenir shop p 1/(5 x 480), museum 1/(10 x 480) a second: prevented if a staffed post within 70 cells covers it, else $1,000 / $5,000 (SE:37-40, 214-235).
- **Numbers:** THEFT table.
- **Modes:** park, exercise.
- **Scenario:** 10 days with/without a post.
- **Metrics:** thefts a building-day; `prevented`.
- **Staging:** SE totals (SE:46-50).

### heli-loose-dino
- **Does:** every 1 s idle helicopters take loose awake dinosaurs, carnivores first, nearest (ME:376-395).
- **Numbers:** DART_HEIGHT 14, LOAD_TIME 8, UNLOAD_TIME 5 (HE:28-32).
- **Modes:** park, exercise.
- **Scenario:** `--flytest`.
- **Metrics:** seconds loose with a helipad.
- **Staging:** `--flytest`.

### shift-change
- **Does:** changes at 0.0 and 0.5 of the day with an offset +-0.025; relief leaves up to 0.2 day early by travel; hands over within 3 m (18 m for vehicles), or where he stands after 120 s late (SH:30-49, 124-216).
- **Numbers:** CHANGES, SPREAD 0.025, PATIENCE 120, MEET 3, VEHICLE_MEET 18, LEAD_MOST 0.2.
- **Modes:** park, exercise.
- **Scenario:** `--shifttest`.
- **Metrics:** handovers a day; `unmet` share.
- **Staging:** SH `handovers`, `unmet`, `outings`.

### staff-outings
- **Does:** after a handover, 30% go out; off duty, 0.15 a person a shift; pick one of the 5 nearest places within 90 cells with p 0.8, else a walk +-40 cells; no outing within 90 s of the shift (SH:43-49, 321-386).
- **Numbers:** AFTER_WORK 0.3, OUTINGS 0.15, OUTING_REACH 90; STAYS {meal 40, hunger 18, thirst 12, souvenir 20, museum 35, "" 16} (SH:49).
- **Modes:** park, exercise.
- **Scenario:** `--lodgetest`.
- **Metrics:** outings a day; money spent by staff.
- **Staging:** commuters pay posted prices (CM:200).

### commuter-bus
- **Does:** staff walk at 1.8, ride the bus past 60 cells, board after guests (CM:18-26; VE:1496-1507).
- **Numbers:** as above.
- **Modes:** park, exercise.
- **Scenario:** `--staffbustest`.
- **Metrics:** staff bus rides a day.
- **Staging:** `--staffbustest`.

### staff-housing
- **Does:** beds in lodges first, then hotel rooms at 2 staff a room, the rest commute (ST:309-358).
- **Numbers:** LODGE_RENT 20, STAFF_PER_ROOM 2, COMMUTE_COST 150.
- **Modes:** park, exercise.
- **Scenario:** `--lodgetest`.
- **Metrics:** housing figures; daily cost.
- **Staging:** `housing_text()`.

### staff-keep-to-paths
- **Does:** staff route on paths unless 1.5x longer (or 8 cells more); path within 16 (SW:16-25, 248-310).
- **Numbers:** SPEED 1.6, FAR 130, PATH_DETOUR 1.5, PATH_DETOUR_CELLS 8, PATH_NEAR 16.
- **Modes:** park, exercise.
- **Scenario:** `--staffbustest`.
- **Metrics:** share of staff steps on paths.
- **Staging:** as above.

### surveyor-ask
- **Does:** every 3 s picks a guest within 60 cells; asks within 4 m for 6 s; reports every 480/(4 x employed) s (SU:8-9, 26-56; ST:378).
- **Numbers:** as above.
- **Modes:** park, exercise.
- **Scenario:** a Guest Services Office with 2 staff.
- **Metrics:** surveyed per hour; report refresh interval (60 s).
- **Staging:** `Staff.report`.

### manager-walks
- **Does:** Dave/Paula: desk 25 s, then to the advice's cell if within 60, else a random path cell; look 8 s (PM:10-12, 38-80).
- **Numbers:** as above.
- **Modes:** park, exercise.
- **Scenario:** `--managerdemo`.
- **Metrics:** trips a day.
- **Staging:** uses `Game.staff.rng`.

## X. Marketing

### marketing-mix
- **Does:** campaigns add family (2), senior (3), thrill (1.5) party weights; taste push; wealthy guests 0.5 x strength get 2x cash (MK:70-79, 358-416).
- **Numbers:** as cited.
- **Modes:** park, exercise.
- **Scenario:** `TT._mix()` with a campaign.
- **Metrics:** party kind shares; mean cash.
- **Staging:** `Game.marketing.start_campaign(a, days)`.

### mascot-souvenirs
- **Does:** mascot pull raises souvenir trips (x(1 + 0.6 pull)) and the price limit (x(1 + 0.2 pull)) (MK:95-96; V:2031-2039).
- **Numbers:** as cited.
- **Modes:** park, exercise.
- **Scenario:** a mascot with pull 1.
- **Metrics:** souvenir trip share.
- **Staging:** `mascot_pull()` (MK:542).

### launch-flop
- **Does:** guests arriving on a launch day for something absent get "launch_flop" (Value -0.06) (PS:504-505; V:1510-1511).
- **Numbers:** LAUNCH_FLOP_PENALTY 0.06 (G:864).
- **Modes:** park, exercise.
- **Scenario:** announce a launch and don't build it.
- **Metrics:** Value part of that day's guests.
- **Staging:** `Game.marketing.announce`.

---

## Multi-day outcome metrics for seeded runs

Run each in both versions with 3 or more `--rng` seeds and compare means:

`godot --headless --path . --fixed-fps 60 -- --scratch --speed=4 --simtest=50400 --fin --feedback --rng=S` (7 days of 7,200 frames)

- **DAY line** (M:5067): money, profit, guests now/total, rating, deaths, dinosaurs, species, comfort, sick, states, weather, broken/damaged fences, `returned`, jeeps, riders.
- **FIN** (`--fin`, M:5080): peak guests and yesterday's money by category (Tickets, shops, Resort, Compensation, Theft, wages).
- **`--scratch`** (M:5088-5094): yesterday by category; attraction, cap, arrivals a day.
- **`--scratch` or `--crowd`** (M:5097-5134): resort guests, littered tiles %, broken buildings, cleaners; parties, mean size, children %, followers within 3 m of the leader %, kinds; three resort guests' reasons.
- **`--feedback`** (M:5135-5162): leavers' mean stars overall and by taste; whim and need stops per party; parts; star counts; tastes; advice; thought shares.
- **`--disperse=FRAMES`** (GT:140-330, with `--demo` or `--scratch`): DISPERSE share within 40 m and mean distance; AVERAGE; FINANCE; REACH percentiles, species seen, bus/tour/museum/view use; EMERGENCIES per 1,000 guest-days; REACH MONEY.
- **`--exhibits`** (M:5041-5049): each exhibit's mark and draw.
- **LEDGER PASS/FAIL** (M:5036): money moved only through earn/charge/spend.
- **`--ticks=N`** and **`--rowsum`** (M:4966-4971): checksums for runs that must be identical.
- Not printed but readable: `Game.medical.treated/flown/lost` (ME:69-71), `Game.security.settled/ignored/thefts/prevented/losses` (SE:46-50), `Game.staff.shifts.handovers/unmet/outings`, `ParkSim.need_marks`.
