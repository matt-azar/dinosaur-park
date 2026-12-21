# License audit: Geonomos and Dinosaur Park (read-only, 2026-12-21)

Revisions checked: geonomos `master` 34a040d plus `origin/dev` cdb2a7d (adds src/physics.zig and docs/physics.md, with no third-party material). dinosaur-park `dev` 2e71558. The dinosaur-park clone is shallow, so git history could not be used to trace where files came from.
Status key: OK / NEEDS ATTRIBUTION / UNKNOWN / RISK. Anything marked *guess* was inferred and not confirmed from a file.

---

## 1. Geonomos

**Own license:** MIT, "Copyright (c) 2026 Matt Azar" (`LICENSE`). Referenced in `README.md:147`. `build.zig.zon` lists `LICENSE` under `.paths` and has no dependencies. `docs/getting-started.md:3` says "no third-party Zig dependencies". All 37 commits are by a single author (Matt Azar). His personal email is in the commit metadata, which matters if the repo is published.

### Inventory

| Category | Path | Origin | License evidence | Status |
|---|---|---|---|---|
| Font (rasterized) | `examples/valley/atlas.rgba.z` (129 KB) + `examples/valley/atlas.zig` | Glyphs from the Liberation fonts (Arimo-compatible), baked by `tools/bake-ui.cjs` from `/usr/share/fonts/truetype/liberation` | `examples/valley/FONT-LICENSE.txt` contains the full SIL OFL 1.1 text and the Google/Red Hat copyright. `atlas.zig:1` points to it | OK (OFL text ships) |
| Shaders | `desktop/shaders/*.glsl` (6), `examples/valley/shaders/*.glsl` (2) | Appear to be original | No URLs, author lines, "shadertoy" or license strings found. No hits for known third-party snippets (ACES, Hoskins hash, simplex and so on) | OK |
| 3D model | `examples/models/windmill.glb` (513 KB) | Built procedurally with Blender by `tools/make-windmill.py` ("original Windmill Hill GLB fixture") | Own code. Covered by MIT | OK |
| Image | `docs/alder-reach.jpg` (437 KB) | Screenshot of the Alder Reach example (`README.md:9`). *Guess*: this is a render of the project's own code | No separate record | OK (*guess*) |
| SVG | `examples/valley/web/icons.svg` | Hand-written path data (crest, coins and similar) | No attribution in the file | OK (*guess*: original) |
| Sounds | none (`web/audio.js` synthesizes them with WebAudio) | — | — | OK |
| C code | `tools/consumer/adapter.c`, `probe.gdextension`, `project.godot`, `verify.gd` | Own test harness. Includes `gdextension_interface.h` from the installed Godot, which is not vendored | — | OK |
| npm | `tools/package.json`: devDependency `playwright-core` 1.62.1 (Apache-2.0 per the lockfile). Only used for optional checks, not vendored | — | — | OK |
| System libs | SDL3 and OpenGL loaded from the system (`desktop/sdl.zig`, `desktop/gl.zig`). Nothing vendored | zlib (SDL3) | — | OK |

### Q1: Game content or game code inside Geonomos

- **No game art, sounds, models, fonts, speech or data files are checked in.** A grep across src/desktop/web/examples/bench found no dinosaur species names, "herbivore" or "carnivore". The examples use generic names (deer, guests, lookouts, "Alder Reach", "Windmill Hill").
- **There are references to the private game repo that would ship with a public release:**
  - `tools/park_reference.py:11`, `tools/compare-park.sh:5`, `tools/standalone.py`, `tools/stress_park.py`, and `tools/compare-{glb,vehicle,hydrology,perspective,management,systems}.sh`/`.zig`, `tools/compare-clock.zig`, `tools/systems.zig` (which uses `.dinosaur` route mode). These **download and compile game source** (`native/src/*`, `engine/*`) from `matt-azar/dinosaur-park` at run time. None of that source is stored in Geonomos. Outside users cannot run these tools, and the files reveal the private repo's name and layout.
  - Docs link to the private repo: `docs/separation.md` (whole file, "Separating Geonomos from Dinosaur Park"), `docs/slots.md:5`, `docs/resources.md:70`, `docs/hydrology.md:72`, `docs/perspective.md:61`, `docs/performance.md:13`.
  - `src/rng.zig:52`: a test named "reference streams from Dinosaur Park 46a5601", which holds 9 u64 reference values produced by the game's RNG.
- **Provenance:** `docs/separation.md` says the systems were extracted from the game ("Extract stable systems against a reviewed game revision"). Dinosaur Park has **no LICENSE** (all rights reserved; README has no license statement). Relicensing that code as MIT only works because both repos have the same copyright holder. That is fine as long as Matt owns all of the game code. Agent-written code is assumed to be his, which I could not verify. I found no third-party game dependencies (Clay, Tracy, musl, meshoptimizer) copied into Geonomos (grep returned nothing).
- Recommendation for publishing: move or strip the `tools/compare-*` / `park_reference.py` / `standalone.py` / `stress_park.py` group and `docs/separation.md`, or mark them maintainer-only. Rename the RNG test. Decide whether the personal email in git history is acceptable.

### Q2: Compatibility with MIT

Every third-party file in Geonomos is compatible: the OFL 1.1 font glyphs (with the license text included) and Apache-2.0 playwright-core (dev-only, not vendored). Nothing GPL, non-commercial or unlicensed was found.

---

## 2. Dinosaur Park

**Own license:** none (no root LICENSE). The central notice file is `assets/licenses/credits.txt` (1,137 lines; sections: Dinosaur Park, Dinosaur models, Ground textures, People, Voices, Ask Dave, Fonts, Native library, CC BY 3.0, CC BY-SA 3.0, CC BY-SA 4.0). It ships as `LICENSES.txt` (`tools/godot-desktop.sh:153`) and in the in-game Credits window (`tools/standalone/notices.py`, which also adds Clay's zlib license plus the Apache-2.0 and CC-BY-4.0 texts from `assets/licenses/`). `src/model_test.zig:56` checks that the credit files exist.

Note: `tools/standalone/notices.py:7` hard-codes 10 chapters and does not include "Ground textures", which credits.txt now has at line 49. The `CHAPTERS` check would fail (*not run*).

### Asset groups (git ls-files counts; du)

| Group | Files / size | Origin | Record | Status |
|---|---|---|---|---|
| `assets/speech/**` | 4,818 .ogg + index.json, 97 MB | Kokoro-82M v1.0 TTS (kokoro-onnx 0.6.1), generated offline (`tools/speech/build.py:55-60`) | `tools/speech/README.md:101-130` gives versions, hashes and Apache-2.0 for weights and voices, with a license reading. `tools/speech/manifest.json` hashes each clip. Credit in `credits.txt` "Voices" with Koniwa CC BY 3.0 and SIWIS CC BY 4.0. The full CC BY 3.0 text ships | NEEDS ATTRIBUTION — credit present. Lines and names are original (`tools/speech/lines.json`, `conversations.json`) |
| `assets/sounds/*.ogg` | 53 | Synthesized by `tools/sound/sounds.py` ("nothing is recorded or downloaded", `tools/sound/build.py:3-4`). Every file except one has a recipe | Own code | OK |
| `assets/sounds/music_menu.ogg` | 1 | Rendered from `tools/music/uncharted_shores.riff.json` with an external `riff` song editor (`tools/music/build.py`) | `credits.txt`: "We created the music ... with Riff." What Riff is, and the license of its instruments or samples, is not recorded | UNKNOWN (tool terms) |
| `assets/models/` dinosaurs | 12 glb, 36 png, 12 .hits (80 MB) | 7 are image-to-3D from Wikimedia paleoart (fal: Hunyuan 3D). T-rex is "text-generated". Deinosuchus, Ankylosaurus, Thescelosaurus and Quetzalcoatlus are fal Nano Banana 2 + Hunyuan 3D 3.1 Pro | `assets/models/CREDITS.md` and `credits.txt` give the artist, URL and license for all 7 | NEEDS ATTRIBUTION — credit present. **RISK:** 5 sources are CC BY-SA (Triceratops, Stegosaurus, Deinonychus, Allosaurus BY-SA 4.0; Brachiosaurus BY-SA 3.0), so those GLBs and textures must be offered under BY-SA (ShareAlike). The CREDITS file already says "each adaptation retains the indicated license". The T-rex's generator is not named. Hunyuan 3D / fal output terms are not recorded (*guess*: Tencent's open Hunyuan3D community license has territory limits, and the hosted Pro API terms may differ) |
| `assets/people/` | 43 (13 MB) | owner: fal Nano Banana + Hunyuan 3D. Skeleton and clips: Quaternius UAL 1+2 (CC0). Crowd figures are own | `assets/people/CREDITS.md`, `credits.txt` "People" | OK (CC0 credited voluntarily). fal terms not recorded |
| `assets/standalone/people/rigged_*` + `src/presentation/animation/crowd_walks.bin` | 58 | Own meshes plus **CMU mocap** walks | `assets/people/CREDITS.md` only. **CMU is missing from credits.txt** | NEEDS ATTRIBUTION — credit missing from the shipped notices (CMU asks for acknowledgement) |
| `assets/standalone/environment/` Poly Haven | 12 glb + textures (`rock_scan`, `fallen_log`, `rock_boulder`, `rock_dark`, `rock_granite_a/b`, `rock_red`, `rock_moss_a-e`) | Poly Haven scans | Recorded only in handoffs: `docs/handoffs/polyhaven-trial.md:12-15`, `polyhaven-rocks.md:9-19` (CC0, with asset URLs). Not in credits.txt | OK (CC0). Recording them in an assets-level file is recommended |
| `assets/standalone/environment/` trees | `broadleaf_a*`, `conifer_a*`, `conifer_b*` | Generated by ez-tree (MIT, not vendored) with fal-painted textures | `tools/trees/README.md:3-5` | OK |
| `assets/environment/` | 127 (106 jpg, 19 png; 46 MB) | fal references and textures. Prompts in `tools/environment/prompts.json` (124 keys) | 99/127 filenames match a prompts.json key. Ground textures in `assets/environment/ground/README.md` and `credits.txt:49` | Mostly OK. About 28 files have no per-file source (only the blanket "other original art with fal" line, `credits.txt:7`) |
| `assets/standalone/buildings` (121, 57 MB), `environment` (102, 39 MB), `camp` (180, 13 MB), `rooms` (61, 30 MB), `owner` (8), `wildlife` (2) | ~474 | fal-generated (`tools/environment/model.py`) or code- or Blender-built (`tools/blender/props/*`, `tools/environment/*_props.py`, `shelter_room.py`, `vulture.py`, `docs/handoffs/standins-audit.md`) | `assets/standalone/README.md` describes the pipeline but has no per-file provenance. Filename match against prompts.json: buildings 52/68 stems, environment 24/73, camp 14/118, rooms 19/42 (rough heuristic; most of the remainder look code-built) | UNKNOWN per file. Covered only by the blanket fal statement |
| `assets/icons/build` 74 png, `assets/portraits` 2 png, `assets/boot.png`, `assets/standalone/icons` 25 svg | ~102 | Built by `tools/standalone/art/hud.py`. *Guess*: fal for the portraits and boot illustration | No per-file source. The shallow clone prevented history lookup | UNKNOWN |
| `assets/dave/*.bin` | 2 | mxbai-embed-large-v1 (Apache-2.0) vectors + wordfreq list | `assets/dave/CREDITS.md` and `credits.txt` "Ask Dave". **Inconsistency:** CREDITS.md says the wordfreq list is Apache 2.0, but credits.txt says the data is CC BY-SA 4.0. The CC BY-SA 4.0 text ships | NEEDS ATTRIBUTION — credit present, inconsistency to fix |
| `data/` | 35 MB | Game data (dpz packs, islands, json) | Own. Census figures are public domain (`credits.txt` People) | OK |

### Q4: Fonts

| File | Font | License | Notice |
|---|---|---|---|
| `assets/fonts/fraunces/Fraunces-Italic.ttf` | Fraunces (Undercase Type) | OFL 1.1 | `assets/fonts/fraunces/OFL.txt` + `credits.txt` Fonts section (full OFL text, around lines 104-200) |
| `assets/fonts/sourcesans3/SourceSans3.ttf` | Source Sans 3 (Adobe, RFN "Source") | OFL 1.1 | `assets/fonts/sourcesans3/OFL.txt` + credits.txt |

Both OK. The OFL text ships in packages through credits.txt → LICENSES.txt. These are the only .ttf/.otf/.woff files in the repo.

### Q5: Shaders

51 files (`godot/shaders/*.gdshader(inc)` 32, `src/viewer/shaders/*` 19). A grep for URLs, author, copyright, license, MIT, shadertoy, iq/Quilez, Hoskins, ACES/Hable/AgX, simplex/perlin found **no external sources**. The "Ported from" comments point to the game's own 0.3.1 (`zig_model.gdshaderinc:532`, `zig_tree_far.gdshader:2`) or `src/viewer/shaders/tracks.glsl`. `godot/shaders/sun.gdshaderinc:71` reimplements Godot's Filmic curve (Godot is MIT). Status OK.

### Q6: Speech

Kokoro-82M v1.0 (hexgrad, Apache-2.0) through kokoro-onnx 0.6.1 (MIT). Phonemes come from phonemizer + espeak-ng (GPL-3, build-time only, not shipped) (`tools/speech/README.md:101-130`). The terms and their interpretation are recorded (dated 2026-12-07, "not legal advice"). Credit is in credits.txt. There is no cloud TTS service. OK.

### Third-party code (game)

| Item | Path | License file | Shipped notice | Status |
|---|---|---|---|---|
| Clay 0.14 | `src/ui/clay/` (3) | `src/ui/clay/LICENSE` (zlib) | Appended by notices.py and godot-desktop.sh | OK |
| Tracy + libbacktrace (+ lz4, rpmalloc, concurrentqueue, SPSCQueue inside) | `src/trace/tracy/**` (~85) | `src/trace/tracy/LICENSE` (BSD-3), `libbacktrace/LICENSE` (BSD) | Not in credits. Only built with `-Dtracy=true` (`build.zig:95-98`) | OK while it stays out of release builds |
| Zig std / musl math | — | — | credits.txt "Native library" | OK |
| libogg / libvorbis | `tools/sound/park_vorbis.c` (system headers) | — | Added by `tools/desktop/vorbis.py` in godot-desktop.sh | OK (*not run*) |
| SDL3 | `src/viewer/sdl.h` (system headers) | zlib | No notice required for binaries | OK |
| **Godot 4.7 engine** (exported runtime) | — | MIT + Godot's third-party notices | **Not found** in credits.txt, notices.py or godot-desktop.sh | NEEDS ATTRIBUTION — missing (Godot's license requires its notice in exported games) |
| meshoptimizer | `tools/standalone/art/meshopt.py` (build tool, source not vendored) | MIT, named in the file | Not shipped | OK |
| ez-tree, playwright, Python tool deps | run through uv/npm, not vendored | — | — | OK |

### Summary of gaps (Dinosaur Park)

1. The Godot engine license notice is missing from the shipped LICENSES.txt and Credits.
2. The CMU mocap credit is missing from credits.txt (it is only in `assets/people/CREDITS.md`).
3. The terms of the generated-asset services (fal: Nano Banana 2, Hunyuan 3D 3.1 Pro, and the unnamed T-rex generator) and of the Riff music tool are not recorded anywhere.
4. About 470 standalone art files, the 74 build icons, the portraits and boot.png have no per-file source. Only the blanket "original art with fal" line covers them.
5. The ShareAlike duty on the 5 CC BY-SA dinosaur adaptations is acknowledged, but it affects how those GLBs may be distributed.
6. wordfreq is listed as Apache-2.0 in one file and CC BY-SA 4.0 in another.
7. Poly Haven CC0 assets are recorded only in handoff docs.
8. The `notices.py` CHAPTERS check looks out of date after the "Ground textures" section was added.
