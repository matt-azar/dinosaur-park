# Dinosaurs and wildlife comparison

Status: open

Part of item-142. Reference is Dinosaur Park 0.3.1 at 0ac406c5. The original logs are the isolated item-123 runs. Zig work started at v0.4.0-beta.1+geaf844ca. The [per-case record](../../../tests/fixtures/comparison/herd.psv) distinguishes simulation evidence from unverified camera and audio work.

## Done

- Reconnected the drinking bank preference, lookout, baths, morning bask, guest approach, juvenile games, dusk answers, thunder, carcass rank and stepping clear for an assigned ranger.
- The land action handler was canceling newly initiated social states in the decision tick. Partners can now complete their shared behavior. Camera focus follows the greeting partner, a play target or the selected visitor cell.
- ECO5 is an optional extension to the animal section for plans with a pending or remembered routine. The reader still handles ECO1 through ECO4. The transient registry view belongs to one turn. Ranger orders repopulate the patient marker before each herd step.

## Measured

Ten focused routine checks passed in Debug. An existing Showcase checkpoint advanced 4,800 ticks with 125,881 animal-ticks on land, 5,575 turning ticks, 1,172 backing ticks and no 15-second fence stalls or measured penetrations above 0.1 mm. One worker from the start and three workers after the first active turn produced the same digest at tick 95,026, `5fc1c902eeb27287827f135446d2b47925a44697e7fecd22f3405cfb0809de52`.

## Choices made

Use 0.3.1's fresh-water and occupied-bank rules with the swept-body checks. Guest attention samples up to 128 slots per visit to bound work on busy paths. An answer cannot be delayed repeatedly by new calls. A lightning reaction uses the existing shared movement budget. Deterministic simulation changes can alter the subsequent path of a saved game.

## Tests

Use the isolated profile and Zig 0.17.1 from the [testing guide](../../testing-flags.md). The standalone probe accepts a fresh output path for the recipe and an empty directory for optional first-occurrence scenes. The second form accepts either an isolated save or a reserve stocking choice. The seed applies to fresh reserves.

```sh
zig test -j3 src/ui/clay/layout.c --dep content --dep park --dep sdl -Mroot=src/unit.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -Msdl=src/web/sdl.zig --test-filter 'herd routine'
python3 tools/comparison/probe.py tools/comparison/herd.zig "$out/herd" -O Debug
"$out/herd" showcase "$out/showcase.save"
mkdir "$out/scenes"
"$out/herd" "$out/showcase.save" 21600 1 3 "$out/scenes"
"$out/herd" normal 75600 1 987
"$out/herd" empty 45 1 987
"$out/herd" full 45 1 987
```

The probe uses the original two-meter headway and 0.6 m fence margin. It counts ticks with intent across repeated attempts at the same location. Half the attempted ticks must be near a fence. An episode begins at 15 seconds and fails at 60. Per-species counts are males, females and herds.

## Left

Complete the remaining herd comparisons and inspect the camera and sound evidence.
