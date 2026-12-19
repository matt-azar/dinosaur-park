# 0.5.0 M2: Godot host foundation

Status: open

Stage M2 of the [0.5.0 plan](godot-return.md). Implements the remaining Godot host calls and flows so the entire Zig game runs through Godot (`godot/`, GL Compatibility) on `dev` without touching `item-142`'s claimed paths (`src/world/`, `src/game/`, `src/presentation/`, `src/ui/`, `src/saves/`, `src/tests/`, `src/kernels/`, `src/view.zig`, `src/web/`, `src/web.zig`).

## Goals

- Wire all remaining host calls: HUD and management windows, 3D world overlays (cursors, walk marker, rain, tracks, dust, seabirds, litter, rooms, camp items), minimap, pasture texture, `AudioStreamGenerator` audio output, pointer capture/input edge cases, clipboard, file dialogs, `SDL_TimeToDateTime` (local UTC offset), and `SDL_OpenURL`.
- Implement full lifecycle: title screen (wordmark, rotating exhibit dinosaur on studio floor, buttons), staged loading screen, new park, play, save, load, Continue, quit, and clean RID/session shutdown.
- Fix minor M1 review notes in `tools/godot.sh` (`--xvfb`/`--headless` unsetting pre-set PRIME vars, missing-argument handling under `set -u`).

## Gates

- **G2a:** The key comparison run through the Godot host (`tools/godot.sh --headless --mute --inputdiff`, all 23 states, 1,380 cases) matches `.zig-cache/inputdiff/zig.tsv` from `zig build test-inputdiff` exactly (`diff -u` empty).
- **G2b:** Deterministic scripted sessions (`--check` and `--window-test`) produce identical 64-hex SHA-256 `Simulation.digest` checkpoint hashes in both the SDL viewer (`./play`) and the Godot host (`tools/godot.sh`).
- **Flow check:** Title -> New park (seed 12345, size 128) -> play/HUD/audio -> Quick Save -> Title -> Continue (matching digest) -> Quit, with zero Godot errors, warnings, or leaked RIDs.
- **Suite:** `zig build test-core`, `zig build test`, `tests/run_all.sh -q`, `./play --check`, and `tools/web.sh build` pass.

## Done

(pending)

## Measured

(pending)

## Choices made

- **2D HUD color precision:** Godot 2D `ArrayMesh` `ARRAY_COLOR` stores unorm RGBA8 `[0, 1]`. Overlay mode is carried in `ARRAY_TEX_UV` (`UV.x = -2.0` solid/shade with coverage in `COLOR.a`, `UV in [0, 1]` premultiplied atlas art, `UV.x >= 1.5` text glyphs) rather than packing `-1.0`/`2.0` into color channels.
- **Runtime `inputdiff.zig`:** Mirrors `src/integration/input_diff_test.zig` using `std.heap.smp_allocator` and runtime `std.Io` so `zig build godot` does not depend on `std.testing`.

## Workarounds

(none yet)

## Tests

(pending)

## Left

- Execute parallel implementation across Zig bridge, shaders, launcher/harness, and Godot scripts.
- Verify G2a, G2b, flow check, visual captures, real-GPU GTX 1660 Ti run, regression suite, independent architecture review, and push.
