# Browser edition · item 105

Status: active

Codex@dellpc working under the shared standalone engine claim.

## Done

The [build and transfer guide](../standalone-web.md) covers the packaged site, limits, checks and operator controls. `56390efa` builds a playable browser edition with the shared viewer, simulation and game data. `7d381fd5` adds an optional check in an isolated Chromium profile. The build targets wasm32-wasi with the existing Zig toolchain and the same native module entrypoint. Browser-specific host code lives in `engine/web.zig`, `engine/web/` and `tools/standalone/web/`. The simulation, native code, random numbers and dependency selection stay shared.

WebGL uses the authored mesh pack, original shaders adapted to ES 3, animation matrices, material maps, sun shadows, lights, pasture data, UI atlas and minimap. Web Audio schedules the regular mixer after user interaction. The page reads the game's sound clips, speech index, staff scripts and adviser model locally. Browser saves go through the desktop slot code and a site-local IndexedDB transaction, with revision checks across tabs. Import and export use portable native checkpoints.

## Measured on December 17

- The initial 128-cell WebAssembly probe ran the real construction script through tick 1100 and saved. Desktop resumed through 1120 with 14 buildings.
- A first site with a packaged starter and no showcase had 74 files, 208,739,638 bytes extracted, 170,649,742 bytes in its largest file and a 167,116,136-byte ZIP. The shared standalone notices appear as `credits.txt` and `LICENSES.txt`.
- Isolated Chromium 159 at 1280 × 720 rendered the title and Staffed park on software WebGL. ANGLE Vulkan on the GTX 1660 Ti completed the broader check. WebGL returned zero errors on the captured frames. Both the software and Vulkan paths passed the optional save and Continue check. The first input started stereo output with measured sample peak 0.117. This verifies nonzero sound through Web Audio while the host output stayed muted.
- F5 twice produced a quick slot and its backup. F9 twice loaded it. Export downloaded a playable save, which the desktop CLI advanced another 45 ticks. Import of a desktop save created another slot, and re-export matched the original bytes. Reloading the page and using Continue reopened the imported island.
- In a separate temporary profile the actual Import button opened Chromium’s file chooser. A 256-cell checkpoint was refused without creating a slot. A valid import named starter.save did not replace the bundled starter. Simulating another tab’s write stopped the stale profile from creating or overwriting a persistent slot and showed the export warning.
- New park offered both supported sizes and identified the two desktop-only sizes. A Medium reserve with Stock the island started 94 dinosaurs and 36 livestock. A browser export resumed on desktop with all 130 animals. Summit Run opened its briefing and Enter began first-person play. Observed WebAssembly linear memory reached 493,682,688 bytes in a Staffed park, 545,062,912 in the reserve and 550,436,864 in Summit Run. These sizes exclude browser heap, textures and driver memory.

## Remaining checks

Check the complete release with the native showcase and latest office changes. The hosted embed, Firefox, Safari and other devices have not been exercised. No upload or player profile is involved in the local checks.
