# Dinosaurs and wildlife comparison

Part of item-142. Reference is Dinosaur Park 0.3.1 at 0ac406c5. The original logs are the isolated item-123 runs. Zig work started at v0.4.0-beta.1+geaf844ca. The [per-case record](../../../tests/fixtures/comparison/herd.psv) distinguishes simulation evidence from unverified camera and audio work.

## Done

- Reconnected the drinking bank preference, lookout, baths, morning bask, guest approach, juvenile games, dusk answers, thunder, carcass rank and stepping clear for an assigned ranger.
- The land action handler was canceling newly initiated social states in the decision tick. Partners can now complete their shared behavior. Camera focus follows the greeting partner, a play target or the selected visitor cell.
- ECO5 is an optional extension to the animal section for plans with a pending or remembered routine. The reader still handles ECO1 through ECO4. The transient registry view belongs to one turn. Ranger orders repopulate the patient marker before each herd step.

- Restored parent defense of a nest or young animal, familiar companions, pack hunting and signaling, separate sparring and fighting, reserve bands that move and split while retaining calves, and reasons an animal cannot breed.
- Rechecked reach at giant trees, foliage and pasture use, fish reserves, wading and forays. A giant tree spectacle now requires a tall browser actually feeding. The visitor score for a flyer carrying prey requires a real kill in transit.
- Danger, shelter and relief decisions use actual access. A grazer approaching critical thirst can ignore a second-hand alarm or a nearby patrol while still fleeing a direct chase. A ranger can wait through a carry or flight and treat a swimmer from its own exhibit’s bank.

## Measured

The original behavior probe measured 1.7 s for a familiar companion to answer, a calf following its mother despite a nearer adult, two animals drinking from neighboring banks with thirst at 0.0712 and zero after 25 s and a 45 s stalk ending in a coordinated rush. The original fence test saw no sustained holds in 12,132 animal-seconds.

The first complete standalone Showcase pass ran 21,600 ticks from the opening save. It observed 570,146 grounded animal-ticks, 35,411 turning ticks, 10,384 backing ticks and no sustained fence stalls or penetrations over 0.1 mm. Continuing after the first turn with three workers and running from the start with one gave the same state at 111,826, digest prefix `1651dd6f069c2bb6`. Later routing tests on a shared revision also matched before and after the search optimization across 21,600 ticks. They had 568,171 grounded animal-ticks, 35,343 turning ticks, 10,025 backing ticks and no stalls or intrusions. The revision changed the trajectory, the route optimization alone preserved it.

Empty, ordinary and full reserve introductions yielded zero, 130 and 1,500 animals respectively. In reserve seed 987 the one-worker 86,400-tick run matched a reload at dusk on tick 71,280 followed by 15,120 ticks with three workers. Digest prefix `73a62a74144b482b`. A full 24-day run also agreed with the resumed state, digest prefix `b8c9b70b18952f52`.

### Reserve population after 24 whole days

The original runs and the standalone comparison used a 192-cell island and the same island and simulation seed. A Zig census at day 25 with 24 history entries corresponds to Godot’s day 24. Each tuple gives grazers, carnivores and livestock.

| Seed | Godot 0.3.1 | Zig, first complete pass |
| ---: | --- | --- |
| 987 | 125, 86, 59 | 445, 127, 0 |
| 718 | 33, 95, 62 | 483, 133, 80 |
| 12345 | 75, 81, 0 | 255, 91, 15 |

The late population balance remains open. Time budgets on seed 987 showed the drop in hunting after dry-season deaths left large amounts of scavengable meat. At the end of day 13 there were three dinosaur carcasses with 585 kg left. By day 19 there were 51 with 91,235 kg. At day 24 the hunters spent 89,880 of 93,108 animal-seconds at or below 25% hunger. Their combined hunt time that day was 221 seconds. This separates hunting opportunity from failure to engage nearby prey. A final census alone cannot determine which explanation fits.

## Choices made

Use 0.3.1's fresh-water and occupied-bank rules with the swept-body checks. Guest attention samples up to 128 slots per visit to bound work on busy paths. An answer cannot be delayed repeatedly by new calls. A lightning reaction uses the existing shared movement budget. Deterministic simulation changes can alter the subsequent path of a saved game.

## Tests

Use the isolated profile and Zig 0.17.1 from the [testing guide](../../testing-flags.md). The standalone probe accepts a fresh output path for the recipe and an empty directory for optional first-occurrence scenes. The second form accepts either an isolated save or a reserve stocking choice. The seed applies to fresh reserves.

```sh
python3 tools/comparison/reference.py "$reference" --probe tools/comparison/herd.gd --marker 'HERD PROBE PASS' -- --brushtest --demo --speed=0 --simtest=14
zig test -j3 -lc -lSDL3 src/ui/clay/layout.c --dep content --dep park --dep sdl -Mroot=src/unit.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -Msdl=src/web/sdl.zig --test-filter 'herd routine' --test-filter 'herd habitat' --test-filter 'herd life' --test-filter 'game.dinosaurs'
python3 tools/comparison/probe.py tools/comparison/herd.zig "$out/herd" -O ReleaseSmall
"$out/herd" showcase "$out/showcase.save"
mkdir "$out/scenes"
"$out/herd" "$out/showcase.save" 21600 1 3 "$out/scenes"
"$out/herd" "$out/scenes/turn.save" 21599 3
"$out/herd" empty 900 1 987
"$out/herd" full 450 1 987
for seed in 987 718 12345
do
  mkdir "$out/reserve-$seed"
  "$out/herd" normal 259200 1 "$seed" "$out/reserve-$seed"
done
"$out/herd" "$out/reserve-987/dusk.save" 15120 3
"$out/herd" "$out/reserve-987/day14.save" 10800 1 987 - 0
```

Set `reference` to an imported, compiled 0.3.1 tree and `out` to a fresh scratch directory. Reproduce the Godot census inside that tree with `python3 tools/test/reserve_runs.py --days 24 --island 987 --seeds 987 -j 1 --out "$out/original-987" -- --cells=192` and repeat with the other seeds. The final Zig command samples every animal above 90% thirst or hunger once per second. A nonzero last argument follows one hatch number.

The probe uses the original two-meter headway and 0.6 m fence margin. It counts ticks with intent across repeated attempts at the same location. Half the attempted ticks must be near a fence. An episode begins at 15 seconds and fails at 60. Per-species counts are males, females and herds.

## Left

The ledger marks unresolved camera and sound comparisons separately from direct simulation checks. In particular, verify underwater and bank contact from the player camera, wrist and foot orientation on slopes, the nest and care labels and live audio onset. Reserve population balance still needs a matched-seed rerun after any foraging correction.
