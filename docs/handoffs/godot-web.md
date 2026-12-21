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

## Measured (2026-12-21, cloud container)

- Site: 87 files, 340.7 MB extracted, largest `files/models.dp` 186.3 MB, zip 247 MB. Engine `index.side.wasm` 44 MB, game library 50.7 MB, sounds 23 MB, environment textures 19 MB.
- Headless Chromium with SwiftShader (software WebGL): all files load, the engine starts, the game library loads, the title screen draws (picture: project files `agent-shots/2026-12-21-godot-web/title-in-chromium.png`). The first frames take seconds each in software rendering: no frame rate figure yet.

## Choices made

- No threads (nothreads template): the simulation costs about 0.5 ms a frame on mjapc, and this needs no cross-origin isolation.
- WAV sounds instead of an Ogg decoder in the browser.

## Tests

- `tools/godot-native.sh web`, `tools/godot-web.sh --skip-native`, a Playwright run of the site (driver kept outside the repository).
- Desktop: `zig build godot` and `tools/godot.sh --xvfb --no-build --mute --flow-check` (FLOW_CHECK PASS) with the shared changes; the Zig page still compiles (`zig build-exe ... src/web.zig`, as `tools/standalone/web/package.py` does).

## Left

- Play the showcase, a new Medium park and a mission in the browser; quick save, reload, Continue; export to desktop and import from desktop.
- Frame rate on a real GPU (Matt's laptops, Chrome and Firefox), and the download size versus 0.3.1's 143 MB zip. Ideas if it is too big: trim `models.dp`, shrink the library's 43 MB of built-in data.
- Hide the voice settings in the browser's Sound tab as 0.3.1 did.
- itch.io page and a butler push (`butler push site/ <user>/<game>:html5`), only at Matt's word.
