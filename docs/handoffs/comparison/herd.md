# Dinosaurs and wildlife comparison

Part of item-142. Reference is Dinosaur Park 0.3.1 at 0ac406c5. The original logs are the isolated item-123 runs. Zig work started at v0.4.0-beta.1+geaf844ca. The [per-case record](../../../tests/fixtures/comparison/herd.psv) distinguishes simulation evidence from unverified camera and audio work.

## Done

- Reconnected the drinking bank preference, lookout, baths, morning bask, guest approach, juvenile games, dusk answers, thunder, carcass rank and stepping clear for an assigned ranger.
- The land action handler was canceling newly initiated social states in the decision tick. Partners can now complete their shared behavior. Camera focus follows the greeting partner, a play target or the selected visitor cell.
- ECO5 is an optional extension to the animal section for plans with a pending or remembered routine. The reader still handles ECO1 through ECO4. The transient registry view belongs to one turn. Ranger orders repopulate the patient marker before each herd step.

- Restored parent defense of a nest or young animal, familiar companions, pack hunting and signaling, separate sparring and fighting, reserve bands that move and split while retaining calves, and reasons an animal cannot breed.
- Rechecked reach at giant trees, foliage and pasture use, fish reserves, wading and forays. A giant tree spectacle now requires a tall browser actually feeding. The visitor score for a flyer carrying prey requires a real kill in transit.
- Danger, shelter and relief decisions use actual access. A thirsty grazer still flees a nearby patrol and a second-hand alarm, matching 0.3.1. Nerve only shortens the sight radius. A ranger can wait through a carry or flight and treat a swimmer from its own exhibit’s bank.

## Measured

The original behavior probe measured 1.7 s for a familiar companion to answer, a calf following its mother despite a nearer adult, two animals drinking from neighboring banks with thirst at 0.0712 and zero after 25 s and a 45 s stalk ending in a coordinated rush. The original fence test saw no sustained holds in 12,132 animal-seconds.

The first complete standalone Showcase pass ran 21,600 ticks from the opening save. It observed 570,146 grounded animal-ticks, 35,411 turning ticks, 10,384 backing ticks and no sustained fence stalls or penetrations over 0.1 mm. Continuing after the first turn with three workers and running from the start with one gave the same state at 111,826, digest prefix `1651dd6f069c2bb6`. Later routing tests on a shared revision also matched before and after the search optimization across 21,600 ticks. They had 568,171 grounded animal-ticks, 35,343 turning ticks, 10,025 backing ticks and no stalls or intrusions. The revision changed the trajectory, the route optimization alone preserved it.

Empty, ordinary and full reserve introductions yielded zero, 130 and 1,500 animals respectively. In reserve seed 987 the one-worker 86,400-tick run matched a reload at dusk on tick 71,280 followed by 15,120 ticks with three workers. Digest prefix `73a62a74144b482b`. A full 24-day run also agreed with the resumed state, digest prefix `b8c9b70b18952f52`.

### Motion and interaction

The later movement comparison put the same Showcase save through 21,600 ticks with one worker and three. Both reached `15402b6c8aa9735c8db5bec2a82aee1c481f86dc0f04eac6878df3056d9fbe32`. There were 559,278 grounded samples, 13,574 reversing ticks and 37,130 turns. No persistent holds or penetrations over 0.1 mm were observed. The separate direct-control trial drove a Brachiosaurus 116.24 m in each direction along a ten-meter lane and verified return to autonomous movement after stopping at a wall.

In the 690-tick family replay, trunk overlap fell from 578 to 545 pair-ticks with the added steering. The longest overlap fell from 140 to 102 ticks. A second 120-tick replay in a crowded reserve fell from 7,912 to 6,776. Some grazing or sleeping animals can still intersect. Steering is a cue during voluntary movement. It never pushes an animal sideways through water or a fence.

We measured the cost of this extra steering in isolated one-worker ReleaseSmall runs on the Dell. The figures are median wall seconds after one warm-up and five samples, alternating run order. The last two columns produced identical digests in every scene, including the 21,600-tick one- and three-worker Showcase replays. The hip-only build takes different paths.

| Scene | Hip circles | Trunks | Cached bearings |
| --- | ---: | ---: | ---: |
| Showcase, 3,600 ticks | 1.4009 | 1.3985 | 1.4332 |
| Dusk reserve, 1,125 ticks | 0.3076 | 0.3503 | 0.3376 |
| Full reserve, 160 ticks | 0.4290 | 0.4905 | 0.4684 |

The extra spacing still has a cost in dense reserves. In a separate fixed-position 1,104-dinosaur sample, caching bearings and testing the side axes first cut steering time from 265 to 157 microseconds per tick. The sampled turns summed to the same values. A sparse 30-dinosaur sample took about one microsecond either way.

Ground checks use the real skinned feet at 60 Hz. On the live plated adult at over 160% grade, the number of planted sole gaps above ten centimeters fell from 319 to 62. Mean error fell from 13.33 to 2.47 cm and seven collinear elbows were eliminated. The two live pterosaurs had 679 misses before the correction and zero among 3,445 samples after. The extreme defensive pivot still slides up to 23 cm, down from 1.50 m. Separately the 12 rigs made 484 controlled contacts, retaining the horizontal root and the neutral poses.

The first mud capture exposed a dry lip. The burst was 42.6 cm under the bank. A new Stegosaurus capture at tick 91,740 had its hips only three centimeters above water. Two splashes showed white droplets and spreading rings as the animal shifted its weight. A Quetzalcoatlus on dry ground shifted under folded wings and raised a small spray of grains. A follow-up capture showed a soft puff trailing the grains. A tyrannosaur had been brushing through saplings during a bath. The game now checks for a tree-free space under the shoulders before choosing a bath. The path through the woods stays open. At dusk the production Observer and Mixer played eight calls in 705,600 stereo frames. The Quetzalcoatlus at tick 92,617 was 7.2 m away at pitch 0.62. The near cry and more distant calls were audible at peak 0.300795.

The 0.3.1 scene and the standalone hunt tests preferred a healthy animal ten meters away except when the more distant one at 14 m was young or hurt. A scarce target 46 m away became eligible when hurt. The park partner came from the nearest available hunter or a chase already underway. The opening behavior, emergency return and hunting decisions are directly exercised. The visual comparisons use selected subjects rather than every possible species and camera combination.

### Livestock families

The original `DINOTEST` let 15 goats share a herd, introduced number 16 and reported two groups of eight at 55 m after 150 seconds. The standalone engine had a head count cap. It now splits the far half along the longest axis, keeps the young with their mothers, assigns new grazing ground and lets groups smaller than four find neighbors with room within 80 m. Membership is rebuilt each second from persisted band numbers, kind and current enclosure. It uses the same spatial index as movement. The grazing ground and band numbers already had save fields.

Five `stock family` checks passed. The Zig run repeated the introduction and duration with goats and pigs. The split groups grazed 35.8 m and 27.0 m apart respectively, above the original threshold of 1.5 times species spread. A lone animal joined, a fence blocked an adjacent merge and 1,000 newcomers stayed within the herd size limit. A hungry mother deferred birth. Feeding restored each kind's original litter range. The children nursed through reload until they grew up or lost their mother. Both stock inspectors were drawn and their nursing links followed the correct parent while she lived. Weaned and orphaned young show their own food and water needs.

### Grazing, water and sleep

The previous stock decisions held the grazing head down continuously and retained routes to drained water. Adults now look around between bites, take turns watching, visit different pasture and seek shade or storm cover. Drinking routes check the bank and any newly added fence. Pigs choose a freshwater edge in the heat of the day. A pig in the test lay down in full mud, dried gradually and still had more than 100 seconds left on its cooldown after 100 seconds.

For six goats over 120 seconds starting 30% into daylight, Godot recorded 12,858 still observations out of 14,400 (89%), 2,189 grazing head down (15%) and at least one lookout in 1,210 of 2,400 samples (50%). Zig recorded 8,783 still observations out of 10,800 (81%), 2,352 grazing head down (22%) and a lookout in 1,352 of 1,800 samples (75%). The original uses an open patch in its generated park and 20 Hz stock steps. The 15 Hz Zig field has no trees except in the separate shelter trial. After advancing both clocks to 95% of the daylight hours, Godot had all six asleep by 15 seconds. The Zig herd finished a grazing journey and all slept after 40.6 seconds. Both herds had unprompted contests and abandoned the lost bank.

With these changes the 21,600-tick Showcase replay on one and three workers again had no penetrating or held positions in 557,108 grounded observations. Both hashes were `4046793fa1f83a5f2cc4f756516d8db9807f82cdbfefcd66a79c2a909e3879b6`.

### Stock contests, alarm and traffic

Original `HERDTEST` reported three clashes for each billy and one winner. The previous Zig decision awarded a win at once. Two to four synchronized three-second rounds now back away, turn and lower both heads during the rush. Both stop on contact. The three-round check measured three clashes, a 2.85 m backing distance between bodies and a closest gap of 1.10 m. Four `stock bout` checks covered an interrupted charge, an unpaired older pose, a checkpoint during a rush, a defending pig saved with its attacker and slot reuse in both tables. The old pig opponent field is still in place. Its interpretation depends on species. A pre-change reserve snapshot at tick 71,280 contained 100 livestock. A further 150 ticks on one and three workers produced the same hash `bea0a8e780ea79586d11a90c966189956fda8e67ddf8d9c981cbc32105ee4a05`.

The original curious goat approached to 3 m while another kept 10 m away. In the `stock traffic` checks, a still owner drew a curious goat within 3.5 m. The same goat moved at least 9.5 m away once the owner started walking. The reserve trial changed stance and wind, then measured one hop to another goat out of direct range, with both animals together again after 30 seconds. The same test group checked trucks going forward and reversing after reload, parked vehicles, speeds under 2 m/s, vehicles moving away, and the first applicable lane in a dense fleet.

The lane timing probe compares a direct scan against the implemented query, including the cost of building its index. Each pass has 1,500 points over 384 m and 300 repetitions. All hit counts agreed. At 16 vehicles a grid took 34 µs versus 26 µs for a direct scan, so up to 24 now use direct checks. In the second ReleaseFast run, 32, 64 and 512 vehicles measured 39, 49 and 136 µs against direct scans of 49, 95 and 627 µs respectively. These are isolated query costs. Vehicle motion remains the responsibility of the driver.

### Inspector, relocation and family

Five `herd UI` tests render the actual controls using a disposable park session. They press and release in the center of the Clay hit boxes, issue keyboard commands and use a top-down map ray for placement. The new `src/tests/hud_text.zig` compares atlas coordinates and relative positions after layout. It catches truncated labels and missing spaces but cannot detect occlusion or inspect the final GPU image.

- The name test follows Hazel and Oak separately, reads age, weight, sex, temperament, health and hatch time, then uses two quick saves to visit living and deceased family links.
- The two-clutch test opens a nest on the map and visits both parents. An invalid water destination leaves relocation active. The next dry destination costs $500. Only the moved clutch hatches after cancelling and then confirming a sale of the other one.
- Reopening an inspector previously preserved the sale confirmation until its four-second timeout. Cancelling, leaving and reopening now keep the animal. The final sale removes the selection and pays $600. A waiting Triceratops pays $2,200. The escaped animal has no sale control.
- In Operations the player cancels an airlift, retries after aiming in water and moves a sleeping animal across a new fence. The camera follows the new site before it wakes. Dave quotes the fee and points out the need for a helipad.
- The raid trial lets an unsupervised egg thief approach and reach a clutch, then brings a parent into range. Three inspector readings distinguish approach, eating eggs and guarding.

The `herd life` tests also read rendered labels for 17 breeding states and ask Dave about the same changing exhibits. The original mate search uses a sphere. A male 44 m away and 10 m up no longer qualifies. He does at the same elevation, until the horizontal gap reaches 45 m. The revised welfare readout uses the same thresholds as scoring, including the distinction between lacking the minimum pool and preferring a larger one. The initial suite with `research-story Dave` passed 87 checks.

### Opening and reading a reserve

The original skips modal dialogs on its headless driver. The software run below uses Xvfb to press both original welcome buttons while the clock is paused. The Zig `herd reserve:` checks use the live welcome and report controls, including their scrolled positions. Both games held tick zero until the choice. An empty start had no animals. Normal stocking on seed 987 had the same counts for males and females of all 14 species. The heaviest founder was #29 at 44.0 t. Oldest was #27 at 15 days in Godot and #32 at 12.37 days in Zig.

| Opening at 192 cells | Animals | Nearest other centre in metres, minimum / median / p90 / maximum | Animals sharing centres |
| --- | ---: | --- | ---: |
| Original normal | 130 | 0 / 2.83 / 7.21 / 16.12 | 6 |
| Zig normal | 130 | 2 / 4 / 6.32 / 12 | 0 |
| Zig full | 1,500 | 2 / 2 / 4 / 10 | 0 |

Both reports closed eight days with controlled births and deaths. The last day showed eight births and two deaths. The hunter had eight kills and the family had three living descendants. The rolling report retained seven goat kills by Deinonychus. Each of the four individual buttons selected its subject, both default graph lines could be turned off and the Edmontosaurus series could be turned on. Zig also saved and reopened the report at dusk. The heaviest label now uses one decimal place in tonnes from 1,000 kg.

### Reserve population after 24 whole days

The original runs and the standalone comparison used a 192-cell island and the same island and simulation seed. A Zig census at day 25 with 24 history entries corresponds to Godot’s day 24. Each tuple gives grazers, carnivores and livestock.

| Seed | Godot 0.3.1 | Zig first pass | Zig after foraging changes | Zig after daily stock routines |
| ---: | --- | --- | --- | --- |
| 987 | 125, 86, 59 | 445, 127, 0 | 392, 134, 2 | 314, 88, 0 |
| 718 | 33, 95, 62 | 483, 133, 80 | 415, 133, 49 | 419, 105, 2 |
| 12345 | 75, 81, 0 | 255, 91, 15 | 424, 127, 38 | 328, 107, 8 |

A December 18 cloud rerun kept the same gap. Current Godot 0.3.1 seed 987 day 24 ended at 125, 86, 59. Current Godot seed 718 ended at 33, 95, 62. Current Godot seed 12345 ended at 75, 81, 0. Before the restore, Zig ended at 395, 111, 4, then 342, 101, 3 and 375, 110, 3.

A night trace on seed 987 showed Godot Edmontosaurus 193 flee a patrolling Deinonychus while thirst was above 0.8, reverse away from the bank and die after a late drink. Zig had been letting thirsty grazers ignore that patrol and a second-hand alarm, and it broke a food trip whenever thirst passed 0.85. Those rules now follow 0.3.1. After the restore, Zig day 25 with 24 history entries ended at 81, 79, 20 on seed 987, 191, 76, 19 on seed 718 and 181, 96, 13 on seed 12345. Seed 987 day 17 hunting stayed at 0 while carcass meat reached 122,367 kg. The case stays regressed.

The late population balance remains open. Time budgets on seed 987 showed the drop in hunting after dry-season deaths left large amounts of scavengable meat. On the foraging rerun, day 13 had four dinosaur carcasses with 3,958 kg left. By day 19 there were 41 with 69,876 kg. At day 24 the hunters spent 92,272 of 94,143 animal-seconds at or below 25% hunger. Combined hunt time was 95 seconds and carcass feeding was 3,640 seconds. These long runs preceded the steering and hunt score changes. This separates hunting opportunity from failure to engage nearby prey. A final census alone cannot determine which explanation fits.

## Choices made

Use 0.3.1's fresh-water and occupied-bank rules with the swept-body checks. Guest attention samples up to 128 slots per visit to bound work on busy paths. An answer cannot be delayed repeatedly by new calls. A lightning reaction uses the existing shared movement budget. Deterministic simulation changes can alter the subsequent path of a saved game.

## Tests

Use `python3 tools/comparison/probe.py tools/comparison/herd_traffic.zig "$out/lanes" -O ReleaseFast` and run `"$out/lanes"` to repeat the stock traffic measurements.

Use the isolated profile and Zig 0.17.1 from the [testing guide](../../testing-flags.md). The standalone probe accepts a fresh output path for the recipe and an empty directory for optional first-occurrence scenes. The second form accepts either an isolated save or a reserve stocking choice. The seed applies to fresh reserves.

```sh
python3 tools/comparison/reference.py "$reference" --software --probe tools/comparison/herd_island.gd --marker 'ISLAND PROBE PASS' --timeout 150 -- --reserve --seed=987 --rng=987 --cells=192 --brushtest --speed=0 --simtest=40
python3 tools/comparison/reference.py "$reference" --probe tools/comparison/herd.gd --marker 'HERD PROBE PASS' -- --brushtest --demo --speed=0 --simtest=14
python3 tools/comparison/reference.py "$reference" --probe tools/comparison/herd_stock.gd --marker 'STOCK PROBE PASS' -- --brushtest --demo --speed=0 --simtest=14
zig test -j3 -lc -lSDL3 src/ui/clay/layout.c --dep content --dep park --dep sdl -Mroot=src/unit.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -Msdl=src/web/sdl.zig --test-filter 'herd routine' --test-filter 'herd habitat' --test-filter 'herd life' --test-filter 'game.dinosaurs'
python3 tools/comparison/probe.py tools/comparison/herd.zig "$out/herd" -O ReleaseSmall
"$out/herd" showcase "$out/showcase.save"
mkdir "$out/scenes"
"$out/herd" "$out/showcase.save" 21600 1 3 "$out/scenes"
"$out/herd" "$out/scenes/turn.save" 21599 3
"$out/herd" empty 900 1 987
"$out/herd" full 450 1 987
for choice in empty normal full; do
  "$out/herd" "$choice" 0 1 987
done
for seed in 987 718 12345
do
  mkdir "$out/reserve-$seed"
  "$out/herd" normal 259200 1 "$seed" "$out/reserve-$seed"
done
"$out/herd" "$out/reserve-987/dusk.save" 15120 3
"$out/herd" "$out/reserve-987/day14.save" 10800 1 987 - 0
python3 tools/comparison/probe.py tools/comparison/herd_motion.zig "$out/motion" -O Debug
"$out/motion" "$out/reserve-987/dusk.save" 120 pairs
"$out/motion" "$out/reserve-987/dusk.save" 120 rigs
python3 tools/comparison/probe.py tools/comparison/herd_life.zig "$out/life" -O Debug
"$out/life" "$out/scenes/mud.save"
mkdir "$out/poses"
"$out/life" "$out/scenes/mud.save" "$out/poses" 2 7 19
```

Set `reference` to an imported, compiled 0.3.1 tree and `out` to a fresh scratch directory. Reproduce the Godot census inside that tree with `python3 tools/test/reserve_runs.py --days 24 --island 987 --seeds 987 -j 1 --out "$out/original-987" -- --cells=192` and repeat with the other seeds. The final `herd` command samples every animal above 90% thirst or hunger once per second. A nonzero last argument follows one hatch number. For `motion`, pass a row instead of `rigs` for per-foot output. For `life`, inspect the first listing before choosing rows. The five saves use the same initial condition. Injury and death are staged. Airborne animals skip voluntary dozing.

The probe uses the original two-meter headway and 0.6 m fence margin. It counts ticks with intent across repeated attempts at the same location. Half the attempted ticks must be near a fence. An episode begins at 15 seconds and fails at 60. Per-species counts are males, females and herds.

## Left

The ledger marks unresolved camera and sound comparisons separately from direct simulation checks. In particular, verify underwater and bank contact from the player camera, wrist and foot orientation on slopes, the nest and care labels and the synchronization between jaw motion and a call. Reserve population balance still needs a matched-seed rerun after any foraging correction.
