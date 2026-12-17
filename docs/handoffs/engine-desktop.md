# Item 106 · Standalone desktop distribution
Status: open

Codex@dellpc · December 17, 2026

## Done

- `dfb2d13` locates packaged resources relative to the executable or app Resources directory and uses the SDL preference directory for interactive sessions. Explicit `PARK_*` overrides remain available.
- `0667d17` added the desktop drivers. The shader builder produces the same eight graphics stages for Vulkan and Metal from one set of sources. The viewer selects the SDL backend at compile time. Windows uses the existing PCM reader because Zig 0.17.1 does not implement `std.DynLib` there.

- `engine/desktop.sh linux` builds the viewer, SDL, shaders, playable saves and resources, validates the package and writes an archive and checksum. See [the build guide](../standalone-desktop.md).

## Measured

An initial Linux trial used a private SDL 3.4.22 built with Zig's glibc 2.31 target. Its highest imported glibc symbol was 2.30. A launch from another directory with a space in the installation path loaded 58 models and 44 textures, with zero model failures. The camera changed 282,753 pixels at 800 × 450. The isolated trial used a prepared model pack and two earlier Zig test saves.

The first Linux archive used independently rebuilt art (134 GLBs, 161 images), the new starter and the earlier grove playthrough as a temporary showcase. It measured 624,571,134 bytes packed and 739,859,795 installed. A fresh extraction passed `check --play` under Xvfb. The window and renderer resized together to 736 × 464. Reopening the new save loaded 87 models and 79 textures with zero failures, followed by the showcase, title, sandbox, reserve and damaged-save recovery checks.

## Choices made

Use Vulkan on Linux and Windows, Metal on macOS. SPIRV-Cross retains explicit binding numbers. Metal uses one buffer namespace, so the model vertex shader's two storage slots follow the two uniforms. The builder checks for missing, duplicate and unexpected Metal bindings. Keep all 3,715 voices, effects and music recordings in PCM WAV format for playback without a codec install.

## Tests

- Ran `engine/viewer/setup.sh` and `spirv-val` on all eight outputs. Compared the Vulkan model vertex binary before and after the binding change. It was identical.
- Ran `python3 engine/viewer/shaders/build.py --metal DIR` with SPIRV-Cross. All eight stages passed the resource checks.
- Completed Zig semantic checks for Linux x86-64, Windows x86-64, macOS Intel and Apple Silicon with each target's SDL headers. Ran the first Linux trial with `--check` under the GPU lock and a dedicated profile.
- Ran the focused `audio_test.zig` test filtered to `sound: ship` on both the source Vorbis library and all 526,492,950 bytes of prepared WAVs. The dummy playback callback ran in each case.

## Left

Finish Windows and macOS packages and rerun with the final showcase. Windows and macOS still need native runtime checks. No upload or change to player data.
