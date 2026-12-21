# Browser version of 0.5.0 (Godot web export)

Status: open

Work item: `item-204` (`Claude@cloud-godotweb`). Matt, 2026-12-21 00:04 UTC: ship 0.5.0 in the browser on itch.io ("We're not just testing it, we're doing it"). Uploads go through butler, only when Matt says so. Browser rules from 0.3.1 (Matt, 2026-12-13): no time limit, no recorded voices, Small and Medium islands only (Large and Huge say "Desktop version only"), exported saves move between browser and desktop, and the browser never constrains the desktop game.

## How it works

- Godot's web export (Compatibility renderer on WebGL 2) with **Extensions Support** and no threads: the template `web_dlink_nothreads_release.zip` (Godot 4.7, Emscripten 4.0.20). No SharedArrayBuffer or cross-origin isolation needed, so itch's SharedArrayBuffer option stays off.
- The Zig game (`src/godot.zig`, the same host as desktop) is built by `tools/godot-native.sh web` for `wasm32-emscripten` as a WebAssembly side module, `-fsingle-threaded`, ReleaseFast: `godot/bin/libdinopark_host.web.wasm32.wasm`, about 50.7 MB, listed as `web.wasm32` in `godot/dinopark.gdextension`.
  - No Emscripten SDK. Zig gets a libc paths file whose headers are Zig's own wasm musl headers and which names no libraries, so every C library call (malloc, openat, getdents, ...) is an import that the engine's main module (`index.wasm`, which exports its whole C library) answers when it loads the side module.
  - All allocation goes through the engine's malloc: the module shares the engine's memory, and growing it directly would collide with the engine's allocator. `src/godot.zig` sets `alloc` and `root.os.heap.page_allocator` to `std.heap.c_allocator` in the browser.
  - Zig 0.17's `std.Io.Threaded` has no directory reading for Emscripten (`dirReadUnimplemented` returns `error.Unexpected`). `web_io` in `src/godot.zig` replaces only `dirRead`, using the C library's `getdents` (Linux dirent64 layout).
- `src/presentation/rendering/host.zig`: `godot` is now true for the Godot host on any target, and `page` means the Zig WebGL page (`src/web.zig`). Rendering choices that used `isWasm()` to mean "the Zig page" now read `page` (skin palette layout, tree clusters, far models, kept terrain buffers), so the Godot browser build draws like the Godot desktop build. `src/web/edition.zig` gained `page` for the page's own JavaScript imports; `edition.browser` (islands, labels) is true for both browser builds.
- `godot/web/shell.html` (the export's HTML shell) fetches `dinopark-files.json`, then copies every listed file (model pack, the two ready-made parks, data, ground textures, WAV sounds and music) into the engine's file system under `/dinopark` before the engine starts, with one progress bar for all of it. The pack is copied to the absolute `/index.pck` because the game changes the working directory to `/dinopark`. `godot/scripts/host.gd` uses `/dinopark` as the root in the browser and one simulation thread.
- The profile is `user://profile` = `/userfs/profile`, in the browser's IndexedDB. The Zig game writes it through the C library, which Godot does not notice, so `host.gd` writes `user://.profile-sync` every second, and closing that file makes Godot store the whole profile.
- The official template starts its memory at 32 MB, and Emscripten places a preloaded side module's 43 MB of built-in data in that starting memory before the allocator runs. `tools/godot-web.sh` rewrites the memory section of the exported `index.wasm` to start at 128 MB (it still grows to 2 GB).
- Sounds: the browser uses the WAV path (`tools/sound/prepare.py --without-speech`, 23 MB) instead of linking libvorbis, so no Xiph download is needed for the web build. The speech index stays, so conversations show as text.

## Build

```sh
tools/godot.sh --no-build --headless --rendercount   # once, to prepare ~/.cache/dinopark/trial/{models.dp,showcase.save}
tools/godot-web.sh                                   # web library + export + files + zip
python3 -m http.server 8765 --bind 127.0.0.1 --directory ~/.cache/dinopark/godot-web/site
```

`tools/godot-web.sh` writes `site/` and `DinosaurPark-web.zip` with its `.sha256` under `~/.cache/dinopark/godot-web` (or `--out DIR`) and fails if the site breaks itch's limits (1,000 files, 500 MB extracted, 200 MB a file, 240-character paths). The template comes from the tool cache (`/mnt/project-files/tool-cache/web_dlink_nothreads_release.zip` in cloud threads). Cloud gotcha: `downloads.xiph.org` and GitHub release downloads are blocked here.

## Measured (2026-12-21)

- Release zip from master 07d39b31 (tag v0.5.0, boot plate "v0.5.0"): 87 files, 347.9 MB extracted, largest `files/models.dp` 190.4 MB (itch cap 200 MB a file, the tightest limit), zip 254 MB. Copy with sha256 in project files `web-build/godot-050-v0.5.0/`. Matt (01:38 UTC): no size trimming.
- Cloud, headless Chromium with SwiftShader: title and showcase play, `?args=--flow_check` gives FLOW_CHECK PASS with the same digest as desktop (8b6c1b29...). Saves land in IndexedDB `/userfs/godot/app_userdata/Dinosaur Park/profile` and the game lists them after a browser restart and after a same-tab reload (persistent Playwright profile). In a throwaway (non-persistent) Playwright context the list came back empty after a reload although the files were in memory: not seen with a real profile, not explained.
- dellpc, GTX 1660 Ti, Chromium through ANGLE/OpenGL, 1920x1080, starter park (128 cells), dev dc9f2e3e: vsync on 60 fps on Low, Medium and High. Uncapped: Low 139 fps (1% low 78), Medium 106 (59), High 81 (49), worst High shot 62. Draw CPU 1.6 / 2.4 / 2.9 ms.
- dellpc: every park open freezes about 55-60 s on its first frames (drawing, not script: shader compiles through ANGLE), also on a second visit with the same browser profile. Title ready about 97 s after the page opens on a local server.

- dellpc normal path (title, then Showcase park), seconds from page open, before -> after 038f28b1 (browser warm-up cut): first visit title on screen 41 -> 27, title warm-up done 110 -> 71, park playable 119 -> 80; second visit (Chromium's own shader cache) playable 39 -> 27. A park opens in about 7.5 s once the title's warm-up is done. Clicking Showcase as soon as the title shows: 77 -> 87 s (one run each, several seconds of noise), the loading bar then sits ~20 s at "Lighting the park". Walk mode and V afterwards: one 160 ms hitch, no stalls.

## Choices made
- Browser warm-up (038f28b1): the title's stage waits 6 frames, then compiles 2 of 8 states (outdoor, no extra light and both lights); the park's ShaderWarm skips the other shadow mode. Indoor and single-light variants compile on first use.

- No threads (nothreads template): the simulation costs about 0.5 ms a frame on mjapc, and this needs no cross-origin isolation.
- WAV sounds instead of an Ogg decoder in the browser.

## Tests

- `tools/godot-native.sh web`, `tools/godot-web.sh --skip-native`, a Playwright run of the site (driver kept outside the repository).
- Desktop: `zig build godot` and `tools/godot.sh --xvfb --no-build --mute --flow-check` (FLOW_CHECK PASS) with the shared changes; the Zig page still compiles (`zig build-exe ... src/web.zig`, as `tools/standalone/web/package.py` does).

## Left

- First visit still needs ~70-80 s before play (shader compiles). Next: answer a title click at once and show real compile progress (an early click is now the slowest path), and measure Windows Chrome (D3D11) and Firefox.
- First person throws "WrongDocumentError ... pointer lock" every frame when the page never got a click (seen in unattended runs). AudioWorkletNode error at quit.
- `tools/godot.sh --headless --rendercount` exits with LoadingTipTooLong (opening the title) after writing the trial files; harmless for packaging, but it is a real tip wrap failure at small window sizes.
- Export download and import (picker or drop) are coded but not driven end to end in a browser; check `park verify` on a downloaded file.
- Hide the voice settings in the browser's Sound tab as 0.3.1 did.
- itch.io page and a butler push (`butler push site/ <user>/<game>:html5`), only at Matt's word. HTML5 page settings: SharedArrayBuffer off, 1920x1080 viewport, fullscreen button on.

Note for tests: in test modes (`--flow_check` and the like) `host.gd` `_process` returns early, so the one-second IndexedDB sync does not run and saves reach the browser's storage only at quit. In normal play `.profile-sync` and the profile reach IndexedDB within seconds (checked 2026-12-21).
