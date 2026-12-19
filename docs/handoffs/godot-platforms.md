# 0.5.0 M5: cross-platform GDExtensions, desktop exports, and G5 verification

Status: open

Implements M5 of [godot-return.md](godot-return.md) on `dev` following M4 (`item-158`, closed at `22ebd0a5`). Keeps the standalone Zig SDL3 viewer (`src/view.zig`, `./play`, `tools/desktop.sh`) and Zig WebGL browser build (`src/web.zig`, `tools/web.sh`) compiling and untouched (Matt's decisions 5 & 9).

## Scope

- Add `tools/godot-native.sh` cross-compiling `linux` (`x86_64`), `linux-arm` (`aarch64`), `windows` (`x86_64-windows-gnu`), and `macos` (`x86_64-macos.11.0`, `aarch64-macos.11.0`) GDExtensions into `godot/bin/` and update `godot/dinopark.gdextension`.
- Add packaged-asset auto-discovery (`_resolve_base_dir()`) in `godot/scripts/host.gd` (plus reset `ShaderWarm._parts_warmed` on title transitions per M4 non-blocking Low review note).
- Add `godot/export_presets.cfg` and `tools/godot-desktop.sh` producing Linux, Windows, and macOS zips (`< 900 MB` unpacked, no upload path per Rule 5) using Godot `4.7.stable` desktop release export templates.
- Add `tests/godot_platforms.sh` verifying all 5 GDExtension binaries & `dinopark_host_init` exports, all 3 package layouts/sizes, unpacked Linux zip runtime `--flow_check` outside the repo, and save portability (`park verify` & `./play --check`).

## Done

- M5.1: Claimed M5 work item, ignored `godot/bin/` and `godot/export/`, and opened this handoff.

## Measured

(Pending M5 builds and G5 checks.)

## Choices made

- No upload/publish flags or `butler` calls (Rule 5).
- Standalone SDL3 viewer (`./play`, `tools/desktop.sh`) and WebGL build (`tools/web.sh`) remain intact.
- macOS runtime assets ship beside `Dinosaur Park.app` in the zip so Godot's ad-hoc bundle signature stays valid (`host.gd` resolves `exe_dir/../../..`).
- Audio uses WAV prepared by `tools/sound/prepare.py` (without `--compact-audio`, since `src/godot.zig` uses the default WAV loader).
- Extract only the 3 desktop release templates (`linux_release.x86_64`, `windows_release_x86_64.exe`, `macos.zip`, `version.txt`) to keep disk usage lean.

## Workarounds

- `wine` is not installed on `dellpc`; Windows verification covers PE32+ headers, DLL export, and zip layout. macOS runtime testing requires a Mac.

## Tests

(Pending.)

## Left

1. Add `tools/godot-native.sh` and update `godot/dinopark.gdextension`, cross-build all 5 targets, verify `dinopark_host_init` exports, and push.
2. Add packaged-asset auto-discovery in `host.gd`, `godot/export_presets.cfg`, and `tools/godot-desktop.sh`, extract Godot 4.7 desktop templates via `/tmp`, build all 3 zips, and push.
3. Add and run `tests/godot_platforms.sh` (Gate G5), verify `./play --check`, `tools/web.sh build`, `tests/godot_host.sh --skip-build`, and core/diff tests, obtain independent `--risk architecture` review, finish, and push.
