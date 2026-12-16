# Zig island generation

Status: open

## Done

Codex@cloud-6d6f claimed item-67 in `5928aed2`. `5856b888` adds MAP1 and SCN1 writers with fresh region and height probes. `8be7e904` from subagent initial_population added empty, tuned guest and animal state. Subagent empty_view confirmed support for parks with no residents. `2f18cfea` from subagent terrain implemented deterministic heightfields from a full 64-bit seed. `2ce2fa34` from subagent island_forest added habitat-sensitive trees, giant spacing and rock placements. Added standalone park creation, a self-contained catalog section, the new command and a repeatable four-size integration test.

## Measured

A synthetic island preserved its layers, including a gate, high fence, bus link and water, through serialization and a second region flood. All 41 animal tuning fields and 20 livestock values matched both baseline captures. In 144 game-sized maps the land fraction was 55–69%, all had inland water and peaks ranged from 43.5 to 62.7 meters. At seed 12345 the 256-cell park had 40,615 land, 1,167 freshwater and 23,754 sea cells with 5,322 trees and 295 rocks. Debug and ReleaseSafe made identical 128-cell saves.

## Choices made

Keep the capture format's independent verification on load. New maps compute their own reference samples when assembled. Serialize the source layers so later edits can reuse the writer. Vary the coast, relief, basin and mountain range using warped noise and smooth the steepest points. Keep the starting site gently rolling.

## Tests

Seven map and three scenery tests passed. The tests check malformed input, allocation failures, region rebuild, placement validation and exact bytes. Population tests passed 69/69 including first admission, hatch, serialization and reload. The 11 viewer tests and a separate empty-world check passed. Three terrain tests passed, including a 17-field survey. Additional sweeps covered 144 game sizes and seeds and 480 smaller custom islands. The forest checks include SCN1 round trips on 18 synthetic maps up to 1,024 cells per side, with coverage across the map at the placement limit. All 131 standalone root tests passed. The four sizes reproduced the same day after 7,200 ticks and a restart at 1,337. The CLI and software Vulkan viewer made identical saves after 15 ticks. A hidden window resized to 736 × 464. Both original capture regressions passed 12,500 ticks.

## Left

The new generator has its own noise and terrain smoothing. It does not run the Godot erosion pass. Generated parks start without buildings or residents. Use trusted input files.
