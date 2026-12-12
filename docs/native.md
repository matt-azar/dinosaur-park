# Native code (Zig)

The game's native library: small numeric kernels for the simulation's hot spots, written in Zig against Godot's C extension interface. Matt chose Zig on 2026-12-12 after the spike (`docs/native-plan.md` has the profile, the plan and the C++ comparison). The build was set up the same day. What is ported is listed under Kernels.

## Layout

- `native/src/gdext.zig`: our own thin binding (classes extending RefCounted, methods taking and returning numbers and packed arrays). `gde.zig` is Godot's `gdextension_interface.h` through `zig translate-c`. No libc, no allocator of ours.
- `native/src/main.zig`: the one entry point, `dinopark_native_init`, and `VERSION`. It registers `DinoparkNative` (only `version()`) and every kernel class. A new class: a file with a `register()` and a line in `main.zig`'s `register`. The binding passes whole numbers, floats, packed arrays (float32, float64, int32, byte, Vector2) and Vector3.
- `native/src/height_field.zig`: plain Zig, no Godot types. `native/src/map_kernel.zig`: class `MapKernel` (`set_heights(heights, n, cell)`, `height_at(x, z)`, `heights_at(points)`). Kernels go in plain files like `height_field.zig` and are wrapped by a class file, so the arithmetic can be read and tested apart from the binding.
- `native/build.sh [linux|linux-arm|windows|macos|web|desktop|all]` (default linux; a library that fails to compile is removed, so an old one is never taken for new) writes `bin/` at the project's root: the libraries and `bin/dinopark.gdextension`, which lists only the libraries that are there. `bin/` and `native/.zig-cache/` are not in git: libraries are built, never committed. All six build from one Linux machine in about 15 s.
- `native/spike/`: the spike's C++ half and its comparison project, kept for reference. Its Zig half became `native/src`.

## Zig

Pinned to 0.17.1 (`ZIG_VERSION` in `native/build.sh` and in `tools/setup.sh`, keep them in step). `tools/setup.sh` installs it from the Zig project's PyPI package (`ziglang`; ziglang.org is blocked from cloud threads), checked against its sha256, kept in the tool cache (`/mnt/project-files/tool-cache/` in a cloud thread), unpacked in `~/.local/opt/zig-0.17.1` and linked as `~/.local/bin/zig`. It then builds the library for the machine it runs on, before the import. `--no-native` skips both. With no pinned Zig on the machine `build.sh` falls back to `uv run --with ziglang==0.17.1`.

Zig is pre-1.0 and changes its language and standard library between releases (the spike needed three fixes against 0.17). Moving to a new Zig is a deliberate change: new version and checksums in both scripts, `native/build.sh all`, `--nativetest`, the web check below.

## The web

The web library needs no Emscripten. `zig build-lib -dynamic -fPIC -target wasm32-freestanding` links through LLD with `-shared`, which writes an Emscripten side module: the `dylink.0` section and the `env.memory`, `__indirect_function_table`, `__stack_pointer`, `__memory_base`, `__table_base` imports that Emscripten's loader wants. Zig's own compiler_rt supplies what `fmin`/`fmax` and the like would have taken from libc. (The `wasm32-emscripten` target asks for an Emscripten libc and fails; the spike's `emcc` step is no longer needed.) Checked 2026-12-12 in headless Chromium in the spike's project: loads, bit for bit, 36 ns a lookup in a batch, where the `emcc`-linked one was 57; 9 KB.

The Web export preset has Extensions Support on (`variant/extensions_support=true`), so it uses Godot's `web_dlink_nothreads_release.zip` template (in the tool cache; copy it to `~/.local/share/godot/export_templates/4.7.stable/`). The export copies `bin/libdinopark.web.wasm32.wasm` beside `index.html`. `tools/web/build.sh` runs `native/build.sh web` first. The dynamic-linking engine is about 4.5 MB larger (`index.side.wasm` 44 MB against `index.wasm` 39.5). Not tried: Firefox, Safari, a real GPU, itch.io itself.

## The fallback

`scripts/util/native.gd` (`Native`): `Native.make("MapKernel")` is a new kernel object, or null when the library is not loaded, is older than `Native.VERSION` (a stale `bin/`; it warns once), lacks the class, or the game was started with `--nonative`. Every kernel keeps its GDScript version as the reference and the fallback, and the two must give the same results to the bit (GDScript floats are 64-bit, `Vector2`/`Vector3` and packed float arrays 32-bit: use the same widths at each step, or seeded tests drift). `Native.status()` says which and why.

Godot finds the extension through `.godot/extension_list.cfg`, written when the project is imported. So after the first build, import once (`tools/setup.sh` does). If `bin/` is deleted after that, the next start prints three "Error loading extension" lines and runs the GDScript; an import clears them.

## Tests and CI

- `--nativetest` (in `run_all.sh` as `nativetest`): `MapKernel` against `Terrain.height_at_gd` on the seed 7 island (and `Terrain.height_at`, which asks its own kernel, after each kind of edit and a load), 200,000 points on and off the map and on cell corners, one call at a time (64-bit, exact) and batched (32-bit); its copy of the heights is its own; wrong-sized heights are ignored; one reference (an older binding leaked every object). Prints the speeds. Fails without the library. `nativeoff` runs it with `--nonative`, which checks the library is off. A new kernel adds its comparison here.
- `--demo --crowd=150 --guesttest` (`guesttest`, and `guestoff` with `--nonative`): `GuestKernel` against `GuestDraw`'s GDScript on 300 made-up guests over 240 frames (walking, standing, lying, jumping, pushed, in exact places, on a bridge patch, four step sizes), its `render` against `render_gd` in 24 culled views, both against the sums the renderer did before (a Basis and `Person.custom`), `follow` against `follow_gd` and that against `_follow`'s old vector sums on 40,000 made-up steps, and that every guest in the park has a row.
- `DINOPARK_NONATIVE=1 tools/test/run_all.sh` runs the whole suite on the GDScript (the two tests that need the library fail, as they should). Run it when a kernel changes what the game computes.
- Measured headless here 2026-12-12: GDScript 1,171 ns a lookup, native one call at a time 160 ns, batched 27 ns (43 times).
- CI (`.github/workflows/tests.yml`): setup builds the Linux library and imports, then `native/build.sh all`, and the six libraries are kept as the `native-libs` artifact for a week. The Windows, macOS and ARM Linux libraries are built but have never been loaded: the first time each is used on such a machine is its test. macOS: unsigned apart from Zig's ad hoc signature, so Gatekeeper may need the quarantine flag removed from a downloaded build.

## Kernels

| Class | Stands in for | Since |
|---|---|---|
| `MapKernel.height_at`, `heights_at` | `Terrain.height_at_gd` | 2026-12-12. `Terrain.height_at` calls the kernel since the same day (234 ns against 1,023 through the game's call; `_kernel`, handed the heights again after every edit through `_kernel_stale`). `heights_at` has no caller yet |
| `GuestKernel` (`native/src/guests.zig`, `guest_kernel.zig`) | `GuestDraw.present_gd`, `render_gd` (`scripts/entities/guest_draw.gd`) | 2026-12-12. How guests are drawn: a row of 28 numbers a guest lives in the kernel (in `GuestDraw.rows` without it), `present` steps one guest's drawn place, legs and facing (called from `Visitor._present`, 0.7 µs against 2.2), `render` culls and fills the MultiMesh buffers for all of them (23 µs against 147 for 300 guests). The same to about 1e-12, not to the bit: `exp`, `sin` and `atan2` are Zig's own. It shares the terrain's heights and the map's `bridge` cells, handed over again when `Terrain.rev` or `ParkMap.bridge_rev` moves (bump `bridge_rev` wherever `bridge` is written). On a bridge cell the kernel answers `GROUND` and the script supplies `ground_y`. `follow` (same day) is a party member's step to its place by the leader, `GuestDraw.follow_gd` in GDScript, called from `Visitor._follow`: simulation, the new place comes back in the row's `SX`..`SYAW` (0.6 µs against 1.3) |
