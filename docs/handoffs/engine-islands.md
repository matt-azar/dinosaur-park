# Zig island generation

Status: done

## Done

Codex@cloud-6d6f claimed item-67 in `5928aed2`. `5856b888` adds MAP1 and SCN1 writers with fresh region and height probes. `8be7e904` from subagent initial_population added empty, tuned guest and animal state. Subagent empty_view confirmed support for parks with no residents. `2f18cfea` from subagent terrain implemented deterministic heightfields from a full 64-bit seed. `2ce2fa34` from subagent island_forest added habitat-sensitive trees, giant spacing and rock placements. Added standalone park creation, a self-contained catalog section, the new command and a repeatable four-size integration test. `9ac79a17` completed the work (Start a standalone park with saved game definitions and no capture).

## Measured

A synthetic island preserved its layers, including a gate, high fence, bus link and water, through serialization and a second region flood. All 41 animal tuning fields and 20 livestock values matched both baseline captures. In 144 game-sized maps the land fraction was 55–69%, all had inland water and peaks ranged from 43.5 to 62.7 meters. At seed 12345 the 256-cell park had 40,615 land, 1,167 freshwater and 23,754 sea cells with 5,322 trees and 295 rocks. Debug and ReleaseSafe made identical 128-cell saves.

## Choices made

Keep the capture format's independent verification on load. New maps compute their own reference samples when assembled. Serialize the source layers so later edits can reuse the writer. Vary the coast, relief, basin and mountain range using warped noise and smooth the steepest points. Keep the starting site gently rolling.

## Tests

Seven map and three scenery tests passed. The tests check malformed input, allocation failures, region rebuild, placement validation and exact bytes. Population tests passed 69/69 including first admission, hatch, serialization and reload. The 11 viewer tests and a separate empty-world check passed. Three terrain tests passed, including a 17-field survey. Additional sweeps covered 144 game sizes and seeds and 480 smaller custom islands. The forest checks include SCN1 round trips on 18 synthetic maps up to 1,024 cells per side, with coverage across the map at the placement limit. All 131 standalone root tests passed. The four sizes reproduced the same day after 7,200 ticks and a restart at 1,337. The CLI and software Vulkan viewer made identical saves after 15 ticks. A hidden window resized to 736 × 464. Both original capture regressions passed 12,500 ticks. The full game suite passed 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

The game inputs, selection and release library hash matched the earlier full run. The following lines were identical before and after at 30 and 144 FPS and with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

The new generator has its own noise and terrain smoothing. It does not run the Godot erosion pass. Generated parks start without buildings or residents. Use trusted input files.
