# Browser edition · item 105

Status: done

Codex@dellpc working under the shared standalone engine claim.

## Done

The [build and transfer guide](../standalone-web.md) covers the packaged site, edition limits, checks and controls.

- `5301351` and `66dda0e2` made the shared viewer and simulator work on wasm32 with graphics, audio and input adapters.
- `69f6fea0` applies the existing web edition limits. `56390efa` builds the site and ZIP with the shared game data.
- `7d381fd5` checks a trusted package in a temporary Chromium profile. `5326a60f` protects saves across tabs and imports, and documents transfer.
- `f19a9886` handles simultaneous mouse buttons, keyboard variants and long editor text. `39c53afa` restores [independent actions](engine-bindings.md). `f6206a5f` shares portable input declarations with viewer checks.
- `20d6307b` reports when an in-memory save failed to reach storage. It replaces the quick save confirmation, keeps Export accessible and asks the browser to warn before closing with temporary park or design edits.
- `051de0a8` limits waiting for a stalled system decoder. The game displays an audio warning and continues when the browser cannot decode an Ogg clip.

## Measured

- The initial 128-cell WebAssembly probe ran the real construction script through tick 1100 and saved. Desktop resumed through 1120 with 14 buildings.
- A first site with a packaged starter and no showcase had 74 files, 208,739,638 bytes extracted, 170,649,742 bytes in its largest file and a 167,116,136-byte ZIP. The shared standalone notices appear as `credits.txt` and `LICENSES.txt`.
- Isolated Chromium 159 at 1280 × 720 rendered the title and Staffed park on software WebGL. ANGLE Vulkan on the GTX 1660 Ti completed the broader check. WebGL returned zero errors on the captured frames. Both the software and Vulkan paths passed the optional save and Continue check. The first input started stereo output with measured sample peak 0.117. This verifies nonzero sound through Web Audio while the host output stayed muted.
- F5 twice produced a quick slot and its backup. F9 twice loaded it. Export downloaded a playable save, which the desktop CLI advanced another 45 ticks. Import of a desktop save created another slot, and re-export matched the original bytes. Reloading the page and using Continue reopened the imported island.
- In a separate temporary profile the actual Import button opened Chromium’s file chooser. A 256-cell checkpoint was refused without creating a slot. A valid import named starter.save did not replace the bundled starter. Simulating another tab’s write stopped the stale profile from creating or overwriting a persistent slot and showed the export warning.
- New park offered both supported sizes and identified the two desktop-only sizes. A Medium reserve with Stock the island started 94 dinosaurs and 36 livestock. A browser export resumed on desktop with all 130 animals. Summit Run opened its briefing and Enter began first-person play. Observed WebAssembly linear memory reached 493,682,688 bytes in a Staffed park, 545,062,912 in the reserve and 550,436,864 in Summit Run. These sizes exclude browser heap, textures and driver memory.

### Complete package

Built the code at `f19a9886` in an isolated source snapshot containing only `engine/`, `native/src/`, `tools/standalone/` and `assets/`. The build used the default native pack writer, the Zig 128-cell starter and 192-cell Day 13 showcase, and included Orbit Rex Pinball. Both the site and ZIP passed inspection. The ZIP SHA-256 file verified independently.

| Item | Bytes |
| --- | ---: |
| Extracted site, 75 files | 211,177,740 |
| Largest file, models.dpk | 170,649,742 |
| WebAssembly | 30,732,361 |
| ZIP | 168,183,195 |

## Choices made

The build targets wasm32-wasi with the existing Zig toolchain and the same native module entrypoint. Browser-specific code lives in `engine/web.zig`, `engine/web/` and `tools/standalone/web/`. The simulation, native code, random numbers and dependency selection stay shared.

WebGL uses the authored mesh pack, original shaders adapted to ES 3, animation matrices, material maps, sun shadows, lights, pasture data, UI atlas and minimap. Web Audio schedules the regular mixer after user interaction. The page reads the game's sound clips, speech index, staff scripts and adviser model locally. Browser saves go through the desktop slot code and a site-local IndexedDB transaction, with revision checks across tabs. Import and export use portable native checkpoints.

## Tests

Chromium with ANGLE Vulkan passed `engine/web.sh check DinosaurPark-web.zip --play` on this archive. This exercised the packaged starter, rendered pixels, F5, page reload, Continue and a second F5 with backup. Separate checks in the extracted site used the same build.

- In Summit Run, holding right mouse and Ctrl displayed “Holding your breath”. One left click reduced the counter from 5/10 to 4/10. Chromium dispatches that second mouse button as a pointer movement. Before the input fix the counter stayed at 5/10. Holding Alt released the pointer, releasing Alt captured it again and Escape opened the menu. A separate input check covered keypad and modifier bindings and a 640-byte accented briefing.
- The showcase opened at 14:30 on Day 13 with $960,940 and 215 guests. The browser quick-saved and downloaded the park. The desktop CLI advanced it 45 ticks to 90,278 with 218 guests, 30 dinosaurs, 65 staff, 13 vehicles and 11 livestock. WebAssembly linear memory reached 553,189,376 bytes.
- A 128-cell desktop checkpoint made by walking to the HQ computer imported into a fresh browser profile. Pressing F opened the desktop. Clicking Pinball opened Orbit Rex. Space launched, arrows moved the flippers and nudged the table, P paused and two Escapes resumed and minimized it. IndexedDB stored the high score of 10,400 in `orbit-rex.txt` and kept the achievements backup. Web Audio peaked at 0.199. No WebGL errors appeared on any captured frame.

### Cross-browser checks

Temporary Linux profiles on December 17 used the same packaged assets with the subsequent contextual control update. Each run opened Staffed park, sampled 192 × 96 pixels, pressed F5, reloaded the page, used Continue, and pressed F5 again. Both profiles kept the same slot and created its backup in IndexedDB. All four frames returned WebGL error code 0.

| Browser | First visit, distinct colors | After Continue | Conditions |
| --- | ---: | ---: | --- |
| Firefox 162.0.1 | 6,595 | 6,667 | Xvfb and llvmpipe. This virtual display required a private profile allowing software WebGL 2. |
| WebKitGTK 2.54.3 | 6,477 | 6,468 | Xvfb with software graphics. Temporary GStreamer 1.28.9 base and good plugins supplied Ogg, Vorbis and audio elements. |

The Firefox profile first refused WebGL 2 on the virtual display, and the game explained the graphics requirement. WebKitGTK with no Ogg decoder reported the missing sound support. A partial GStreamer setup with Ogg but no deinterleaver left `decodeAudioData` pending even after 23 seconds. In the same setup with the new per-clip timeout, the warning appeared after 10 seconds and the game reached the title at 12.69 seconds. Staffed park rendered 6,468 sampled colors and saved successfully. A separate JavaScript check covered normal PCM generation and a delayed decode completing after its partner failed.

### Office on three platforms

The [office transfer](engine-pinball.md#office-save-transfer-on-december-17) exercised real Linux, Windows under Wine and Chromium sessions. The browser imported a saved visit to the desk, played Orbit Rex, kept its own high score in IndexedDB and exported a usable park to Linux.

### Exercise editor

`ca47607c` lets the Data editor paste a complete 32 KiB section without increasing each slot in the input queue. On a packaged site in Chromium the Red Ink layout began at 713 bytes. The check copied it, pasted a reformatted 1,200-byte value with tabs and CRLF, then compared all 151 lines after whitespace normalization. Trying a 32,769-byte paste preserved the draft. A multiline title became “Étude 3” on one line. After Apply, Copy design and Save as new, a full refresh showed the practice. Its 2,831-byte JSON matched the edited design apart from the new variant number. The SDL queue test covers several simultaneous full sections, a dropped file, UTF-8 and buffer reuse.

### Storage blocked or full

The first local embed used a parent on 127.0.0.1 and a separate localhost frame with its own origin. After a quick save and a full reload of the parent, Continue reopened the park and a second F5 kept a backup. The download verified on desktop at tick 3,343. A second embed removed permission to retain its origin. The game initially reported a successful quick save in that case. With `20d6307b` the same test showed the new warning, requested a leave prompt only after saving, and exported the temporary park. The desktop verifier read tick 3,326.

In a separate Chromium profile, save a staffed park normally and record the SHA-256 of its IndexedDB slot. Constrain that test origin to one byte of quota and reload. The first two quick retries still had usable browser storage. With 41 seconds after reload, the next F5 produced an actual quota failure and a visible full-storage warning. The original slot retained its SHA-256, the attempted overwrite created no backup, and the tab requested a leave prompt. Load park → Export downloaded the newer park, which verified at tick 3,350 on desktop. Check the warning and database contents because a requested quota alone cannot establish that a write failed.

### Packaged browser at 20d6307b

The inspected ZIP contains 75 files, 212,499,458 bytes unpacked, 168,235,120 bytes compressed. The largest file, `models.dpk`, is 170,649,742 bytes. The WebAssembly program is 32,042,511 bytes. The package check accepted the site and Chromium's normal save, reload, Continue and backup test passed.

The 192-cell showcase rendered at 1280 × 720 in Chromium with the same park and camera as Linux. WebAssembly linear memory measured 446,824,448 bytes at the title, 556,859,392 in the park and 556,924,928 after resizing to a 1440 × 810 canvas. Those measurements exclude browser and GPU allocations. All three WebGL samples reported zero errors. The exported park verified on desktop at tick 90,251 with 215 guests and 30 dinosaurs.

The local cross-origin iframe saved, reloaded its parent, continued, saved again and downloaded a park with a working backup in the original profile. Desktop verification reached tick 3,342. With the frame's storage blocked, the visible warning, leave prompt request and export worked. The downloaded park verified at 3,326.

The final office transfer used one seat at Park HQ and three local profiles. The park advanced through Linux, Windows under Wine, Chromium and Linux again at ticks 41,393 → 41,509 → 41,542 → 41,671. The owner returned to the same position and facing on all four visits. Orbit Rex best scores were 1,030, 2,850, 5,120 and 1,030. The receiving player's own score survived the transfer.

#### Browser output

Actual playback went to a private PipeWire sink on Linux. The monitor recorded two channels at 48 kHz. Firefox 162.0.1 and WebKitGTK 2.54.3 ran the Staffed park test at 1280 × 720 using software WebGL. Each displayed the park, continued after reload and created the quick save backup. The numeric samples count distinct colors in a 192 × 96 rectangle.

| Browser | First sample | Second sample | Captured audio frames | Peak dBFS |
| --- | --- | --- | ---: | ---: |
| Chromium 159 | 1,098 at title | 9,519 in showcase | 704,512 | −17.68 |
| Firefox | 6,211 | 6,187 | 1,392,640 | −17.60 |
| WebKitGTK | 6,010 | 6,041 | 1,097,728 | −18.14 |

WebKitGTK first reported unavailable sound in the test without GStreamer's `autoaudiosink`. With the output, PulseAudio, deinterleave, Ogg and Vorbis plugins and a working sink it produced sound without the warning. All browser profiles and the audio devices were private to the checks.

## Left

Item 84 covers the hosted embed, Safari on real Apple hardware and additional devices. Check actual speaker playback and repeat the saving and transfer steps there. No site was uploaded.
