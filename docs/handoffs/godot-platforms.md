# 0.5.0 M5: cross-platform GDExtensions, desktop exports, and G5 verification

Status: done

Work item: `item-159` (`Antigravity@dellpc`). Implements M5 of [godot-return.md](godot-return.md) on `dev` following M4 (`item-158`, closed at `22ebd0a5`). Keeps the standalone Zig SDL3 viewer (`src/view.zig`, `./play`, `tools/desktop.sh`) and Zig WebGL browser build (`src/web.zig`, `tools/web.sh`) compiling and untouched (Matt's decisions 5 & 9).

## Scope

- Add `tools/godot-native.sh` cross-compiling `linux` (`x86_64`), `linux-arm` (`aarch64`), `windows` (`x86_64-windows-gnu`), and `macos` (`x86_64-macos.11.0`, `aarch64-macos.11.0`) GDExtensions into `godot/bin/` and update `godot/dinopark.gdextension`.
- Add packaged-asset auto-discovery (`_resolve_base_dir()`) in `godot/scripts/host.gd` (plus reset `ShaderWarm._parts_warmed` on title transitions per M4 non-blocking Low review note).
- Wire compact Ogg Vorbis audio (`tools/desktop/vorbis.py`, pinned `libogg-1.3.6` + `libvorbis-1.3.7`) into `src/godot.zig`, `tools/godot-native.sh`, and `tools/godot-desktop.sh` so all 3 desktop packages stay well under itch.io's 900 MB unpacked limit.
- Add `godot/export_presets.cfg` and `tools/godot-desktop.sh` producing Linux, Windows, and macOS zips (`< 900 MB` unpacked, no upload path per Rule 5) using Godot `4.7.stable` desktop release export templates.
- Add `tests/godot_platforms.sh` verifying all 5 GDExtension binaries & `dinopark_host_init` exports, all 3 package layouts/sizes, unpacked Linux zip runtime `--flow_check` outside the repo, and save portability (`park verify` & `./play --check`).

## Done

- `8034b53d` (M5.1): Claimed `item-159` (`--risk architecture`), ignored `godot/bin/` and `godot/export/`, and opened this handoff.
- `bdb4b934` + `30fa3fb4` (M5.2–M5.3): Added `tools/godot-native.sh`, updated `godot/dinopark.gdextension` for all 5 desktop targets, added `_resolve_base_dir()` auto-discovery in `godot/scripts/host.gd`, reset `ShaderWarm._parts_warmed` on title entry, and added `godot/export_presets.cfg`, `tools/godot-desktop.sh`, and `tests/godot_platforms.sh`.
- Compact Ogg Vorbis + ETC2 ASTC + G5 fixes (this commit):
  - Enabled `textures/vram_compression/import_etc2_astc=true` in `godot/project.godot` (required by Godot 4.7 for universal macOS export).
  - Added `pub const compact_audio = @hasDecl(sdl, "park_compact_audio");` in `src/godot.zig` (dev `zig build godot` stays non-compact with `build.zig` untouched).
  - Linked pinned `libogg-1.3.6` + `libvorbis-1.3.7` (`tools/desktop/vorbis.py` + `tools/sound/park_vorbis.c`) in `tools/godot-native.sh` and switched `tools/godot-desktop.sh` to `--compact-audio` with Xiph notices in `LICENSES.txt`.
  - Fixed `tests/godot_platforms.sh`: avoided `pipefail` + `grep -q` SIGPIPE on symbol checks, passed `--audio-driver Dummy` in isolated `env -i` Xvfb run, verified interactive `.dps` slot + `--session_check` raw `.save`, and reused cached `park-view` with `software.sh` + `DINOPARK_GPU=integrated` for cross-frontend round-trip verification.

## Measured

### Cross-Platform GDExtensions (`tools/godot-native.sh desktop`, ReleaseFast + compact Ogg Vorbis)

| Binary | Format | Size (bytes) | `dinopark_host_init` |
|---|---|---:|---|
| `libdinopark_host.linux.x86_64.so` | ELF64 `x86_64` | `41,673,648` | `T dinopark_host_init` (`nm -D`) |
| `libdinopark_host.linux.arm64.so` | ELF64 `aarch64` | `40,289,384` | `T dinopark_host_init` (`nm -D`) |
| `dinopark_host.windows.x86_64.dll` | PE32+ `x86_64` | `42,069,504` | exported (`objdump -p`) |
| `libdinopark_host.macos.x86_64.dylib` | Mach-O 64 `x86_64` | `41,392,298` | symbol present |
| `libdinopark_host.macos.arm64.dylib` | Mach-O 64 `arm64` | `40,250,112` | symbol present |

### Desktop Export Packages (`tools/godot-desktop.sh all`, Godot `4.7.stable`, `< 900 MB` limit)

With WAV audio (`526.5 MB`), macOS hit `971,270,545 B` (`926 MiB`, over the `900 MB` guard). With compact Ogg Vorbis (`79.7 MB`, 3,715 recordings, `-446.8 MB`), all 3 desktop packages fit comfortably:

| Package | Zip Size (bytes) | Unpacked Size (bytes) | Unpacked MiB | SHA-256 |
|---|---:|---:|---:|---|
| `DinosaurPark-godot-linux.zip` | `294,160,145` | `386,599,175` | `368.7 MiB` | `51edceaf827b4845eb9bc24198ac303d10a8b7b1224c19b589a191937ecc454c` |
| `DinosaurPark-godot-windows.zip` | `305,350,699` | `422,714,239` | `403.1 MiB` | `31ae5dbe29c76480e0182117cb4b22127b1e5fa06135f63c9cb953765af` |
| `DinosaurPark-godot-macos.zip` | `354,824,559` | `524,984,909` | `500.7 MiB` | `5aad91bd48ad7ff9656494d62b5d6aa18f7040eb8ff4859b7a71132e6c2a5659` |

## Choices made

- No upload/publish flags or `butler` calls (Rule 5).
- Standalone SDL3 viewer (`./play`, `tools/desktop.sh`) and WebGL build (`tools/web.sh`) remain intact.
- macOS runtime assets ship beside `Dinosaur Park.app` in the zip so Godot's ad-hoc bundle signature stays valid (`host.gd` resolves `exe_dir/../../..`).
- Compact Ogg Vorbis (`libogg-1.3.6` + `libvorbis-1.3.7`) saves `446.8 MB` per desktop package and avoids runtime `libsndfile` dependencies across platforms.
- Extracted only the 3 desktop release templates (`linux_release.x86_64`, `windows_release_x86_64.exe`, `macos.zip`, `version.txt`, `292 MB` total) into `~/.local/share/godot/export_templates/4.7.stable/`.

## Workarounds

- `wine` is not installed on `dellpc`; Windows verification covers PE32+ headers, DLL export, and zip layout.
- macOS runtime testing requires a Mac; macOS verification covers Mach-O headers, dylib exports, and universal `.app` zip layout.

- `66bba63b` Fixed all 3 Medium findings (plus Low polish) from independent architecture review `f72b2289`: normalized relative `--out`, `mktemp` + error cleanup for template `.tpz`, logged `godot --import`, eliminated `readarray` process-substitution masking for `vorbis.prepare()`, added Mach-O `LC_SYMTAB` export verification, narrowed Windows `objdump -p` check to `[Ordinal/Name Pointer] Table`, verified both `sounds/*.ogg` and `speech/*.ogg` + `index.json` + Xiph `LICENSES.txt`, added signal traps and `zig build run -- verify` fallback.

## Tests

- `zig fmt --check src/godot.zig src/godot/` — PASS.
- `zig build godot` (non-compact dev build) — PASS (`DEV_BUILD OK`).
- `bash tools/godot-native.sh desktop` (compact Ogg Vorbis, 5 targets) — PASS.
- `bash tools/godot-desktop.sh --out /tmp/dinopark-m5-pkgs --skip-native all` — PASS (Linux `368.7 MiB`, Windows `403.1 MiB`, macOS `500.7 MiB` unpacked; relative `--out` re-verified at `66bba63b`).
- `bash tests/godot_platforms.sh --packages-dir /tmp/dinopark-m5-pkgs --skip-package` — **`G5 ALL CHECKS PASSED`** (`G5.1`, `G5.3`, `G5.4` unpacked Linux zip outside repo `FLOW_CHECK PASS` digest `75344768…` zero errors/leaks, `G5.5` `.dps` slot + `park verify` + `park-view --check` + `park verify` round trip).
- `bash tools/web.sh build --output /tmp/dinopark-web-check` — PASS (`180,827,912` bytes).
- `bash tests/godot_host.sh --skip-build` — PASS (`G2A PASS 1380 exact`, `G2B PASS 65b037a4… / 86918e04…`, `FLOW_CHECK PASS`, `M3_CHECK PASS chunks=105 far_trees=1439`, zero errors/leaks).
- `PYTHONPATH=tools/standalone python3 -B -m unittest discover -s tools/standalone -p 'test_release.py'` — `2/2 OK`.
- `zig build test-core && zig build test-inputdiff && zig build test-uidiff && zig build test-paritydiff` — PASS.
- Independent `--risk architecture` review (`f72b2289-1455-4723-9951-0b317e9d5b24`) — **`Verdict: Approve`** at `66bba63b` (non-blocking Low notes: optional `!N_PEXT` check in `LC_SYMTAB`, optional SHA-256 pin for Godot 4.7 template `.tpz`).

## Left

- Optional hardware/runtime verification when available: Windows runtime (on Windows or Wine) and macOS runtime (on a Mac).
- Optional non-blocking polish: `!N_PEXT` flag check in `tests/godot_platforms.sh` and pinned SHA-256 for the Godot 4.7 export templates `.tpz`.
