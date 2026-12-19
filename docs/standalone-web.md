# Dinosaur Park in the browser

Use a keyboard and mouse in a WebGL 2 browser. Click in the game to start sound. The title, park controls, first-person play and pause menu are shared with the desktop game. The browser build is the Zig WebGL 2 host and stays until desktop 0.5.0 ships (Matt, 2026-12-18). It is not a Godot export. In flight use **C** to descend. The browser can close a tab on Ctrl+W. Hold Alt to use the pointer while walking or flying. With the rifle or darts selected in a mission, hold the right mouse button to aim, hold Ctrl to steady the view and click left to fire. Use Caps Lock to toggle running without a browser shortcut. Change keys independently under **Settings → Controls**.

Small (128 cells) and Medium (192) islands are available. Large and Huge islands and the 256-cell exercise **The Long Walk** are marked **Desktop version only**. The other five exercises and all five missions are available. The web edition includes music and effects and shows conversations as text. Recorded voices are in the desktop edition. These choices follow 0.3.1's web edition.

## Browser requirements

Use a browser that provides WebAssembly, WebGL 2 and IndexedDB. If the game reports that it cannot start WebGL 2, check browser graphics acceleration and driver support. Try a different graphics-capable browser or the desktop build if the device blocks WebGL 2.

Sound uses Web Audio and Ogg Vorbis. On Linux, WebKitGTK may need GStreamer’s base and good plugins. If a system decoder stalls, the game stops waiting after 10 seconds per clip and shows a warning. You can keep playing and saving with missing audio.

## Build locally

Use the project's pinned Zig and Python 3.11 or later. The source checkout contains the generated game data, HUD and embedded models. If those have been removed, the build invokes the corresponding data and art generators, including the HUD generator that uses uv, Pillow and rsvg-convert. The browser game itself needs no installed runtime.

From the repository root, choose a new output directory.

```sh
tools/web.sh build --output /tmp/dinosaur-park-web
tools/web.sh check /tmp/dinosaur-park-web
python3 -m http.server 8000 --bind 127.0.0.1 --directory /tmp/dinosaur-park-web/site
```

Open [the local game](http://127.0.0.1:8000/). A static HTTP server is sufficient. Serve module scripts as JavaScript. All resources load relative to the page. The game uses a single WebAssembly instance with no worker pool or cross-origin isolation requirement.

The output directory contains the preview in `site/`, `DinosaurPark-web.zip` with `index.html` at its root, and a SHA-256 file. No command uploads a build. The package check enforces the project's web limits of 1,000 files, 500 MB extracted in total and 200 MB per file. It warns above 190 MB per file.

To include both ready-made parks, generate them once with the standalone game or reuse the two checkpoints from the desktop package. Choose unused filenames. Both files must fit the browser size limits.

```sh
GAMES=$(mktemp -d)
tools/run.sh starter --save "$GAMES/starter.save"
tools/run.sh showcase --save "$GAMES/showcase.save"
tools/web.sh build --output "$GAMES/web" \
  --starter "$GAMES/starter.save" --showcase "$GAMES/showcase.save"
tools/web.sh check "$GAMES/web"
```

Without a starter file the title builds Staffed park using the engine's operations script. Without a showcase file that entry is omitted. Omitting the model pack builds it locally. A prebuilt native pack writer can be supplied through `PARK_EXE`. Omitting notices regenerates the shared credits and license text. To reuse a prepared pack and notices, pass their paths explicitly.

```sh
tools/web.sh build --output "$NEW_DIRECTORY" \
  --starter "$GAMES/starter.save" --showcase "$GAMES/showcase.save" \
  --models "$MODELS" --notices "$NOTICES_DIRECTORY" --jobs 2
```

## Save and transfer a park

Saves and settings live in this browser profile's IndexedDB for the current origin. Keep the same address and port. A different browser, private session or embedded host can have separate storage. Take a copy before clearing site data.

- **F5** quick saves. **F9** asks for confirmation to load the quick save. Replacing a save keeps one previous version under **Load park → Backups**.
- **Save as** makes a named slot. **Return to title** saves the last visit in ordinary park play. Save before closing a tab.
- **Load park → Export** downloads a standalone `.save`. On desktop, use **Load park → Import a save** to bring it in. To send a park to the browser, export it on desktop, then import the file or drop it into the browser's Load park panel.
- Import validates the native checkpoint before creating a new local slot. Browser slots keep the same backup and integrity checks as desktop. The database and its `.dps` slot headers stay local.
- If storage is blocked, fills up or changes in another tab, you may still be able to play and save **in this tab only**. The warning describes what happened. Opening the save in the same tab does not prove that it reached the browser database.
- To keep a temporary park, open **Load park → Export** before closing or refreshing. Check that the download finished. For a custom exercise, **Copy design** preserves its rules. Terrain edits still need working storage.
- Dismissing the warning keeps the game accessible. It does not repair storage. The game asks the browser to warn before leaving with a pending write or a temporary park or design. A browser can suppress that prompt. Keep the downloaded copy.

### Edit a challenge

Open **Developer tools → Details → Data**. Choose a [section](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-designs.md), click its text, press Ctrl+A and paste a JSON value up to 32 KiB. On a Mac use Command. Line breaks are preserved here. Other fields use one line. Choose **Apply** to check the edit, then **Save as new** to make a practice copy. **Copy text** copies one section. **Copy design** copies the full JSON document. These actions require clipboard access in the browser. Saved practice copies stay in this browser profile.

## Verify a trusted build

The opt-in browser check needs Chromium and a recent Node.js. Set `CHROMIUM` to override the executable path. The check runs a local server with a temporary profile, opens Staffed park, samples rendered pixels, quick saves, reloads the page, uses Continue and checks that another save creates the expected backup.

```sh
tools/web.sh check /tmp/dinosaur-park-web --play
```

The default uses software WebGL. On a Linux host with suitable Vulkan drivers, set `PARK_WEB_VULKAN=1` to exercise ANGLE's Vulkan path. Follow the shared-machine GPU lock convention when running a graphics check there. Only run `--play` on trusted local output.

For release acceptance, also open the showcase, create a Medium reserve and stock it, enter a first-person mission, listen after the first gesture, and transfer a quick save in both directions. Check both the top-level page and the intended embed before publishing. [Local tests](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-browser.md) covered park startup, rendered pixels, saving, reloading and Continue in Chromium, Firefox and WebKitGTK on Linux. The latter two used isolated virtual displays. Firefox required software WebGL permission in the test profile. Check Safari on Apple hardware separately, along with storage, audio and pointer capture in the intended embed.

## Implementation

`src/web.zig` drives the viewer from requestAnimationFrame. It uses the same simulation, catalog, staffing, conversations, adviser model, input handlers, saves, mesh generation and mixer. The adapter in `src/web/` maps browser events to the viewer's input interface, uses the shared render layouts with WebGL 2, schedules stereo from the game mixer on Web Audio, and exposes a private in-memory WASI directory for assets and a separate directory for the local profile. The JavaScript file layer commits changes from a frame together and checks a revision before writing to protect another open tab.

The shader pack is built from `src/viewer/shaders/`. WebGL 2 reads the same placement and skinning data through integer textures. `tools/standalone/web/shaders.py` also handles the difference in clip depth and render-target orientation. Keep changes to uniforms, vertex layouts, camera fields and placement storage in sync with both backends.
