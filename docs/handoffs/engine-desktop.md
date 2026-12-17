# Item 106 · Standalone desktop distribution
Status: done

Codex@dellpc · December 17, 2026

## Done

- `dfb2d13` locates packaged resources relative to the executable or app Resources directory and uses the SDL preference directory for interactive sessions. Explicit `PARK_*` overrides remain available.
- `0667d17` added the desktop drivers. The shader builder produces the same eight graphics stages for Vulkan and Metal from one set of sources. The viewer selects the SDL backend at compile time. Windows uses the existing PCM reader because Zig 0.17.1 does not implement `std.DynLib` there.

- `32912ce7` added `engine/desktop.sh linux`. It builds the viewer, SDL, shaders, playable saves and resources, validates the package and writes an archive and checksum. See [the build guide](../standalone-desktop.md).

- `c24dd7c7` added the Windows GUI build, original game icon and PE checks. `7e12de0c` keeps slot and achievement writes serialized under Windows and Wine.
- The universal app includes the bundled SDL framework, Metal sources, game icon, standalone notices and ad hoc signatures for both architectures.

- `e852cfda` added a [portable checker](../standalone-desktop.md#check-the-same-park-on-another-computer) with a transferable checkpoint and a report. It accepts both clean and command-bearing native saves and checks the two bundled parks before extracting the package.

## Measured

An initial Linux trial used a private SDL 3.4.22 built with Zig's glibc 2.31 target. Its highest imported glibc symbol was 2.30. A launch from another directory with a space in the installation path loaded 58 models and 44 textures, with zero model failures. The camera changed 282,753 pixels at 800 × 450. The isolated trial used a prepared model pack and two earlier Zig test saves.

The first Linux archive used independently rebuilt art (134 GLBs, 161 images), the new starter and the earlier grove playthrough as a temporary showcase. It measured 624,571,134 bytes packed and 739,859,795 installed. A fresh extraction passed `check --play` under Xvfb. The window and renderer resized together to 736 × 464. Reopening the new save loaded 87 models and 79 textures with zero failures, followed by the showcase, title, sandbox, reserve and damaged-save recovery checks.

The Windows package measured 625,891,559 bytes packed and 743,517,013 installed. A new Wine 11.23 prefix under Xvfb passed `check --wine` including resize, save, restart, the showcase and title tests. Both model counts, all reported motion pixel counts, the title save digest and the reserve save digest matched Linux.

The universal Mac app measured 653,081,309 bytes packed and 778,060,000 installed. The two executable slices linked against SDL's universal framework and the system library. Checked that both binaries had ad hoc SHA-256 signatures, with matching code pages and resource seals in all four slices. No Apple development key, signing service or remote machine was used.

The first portable transfer trial followed one staffed park across Linux, Windows under Wine and Linux. The input and output SHA-256 prefixes were `54ac1a0b39` → `a6a4969928` → `91d3924baf` → `8e8cf5c896`. The simulation advanced from tick 1100 to 1106, 1117 and 1128. Each leg received the exact previous output, rendered it after saving and passed independent CLI verification. The trial used the earlier two packages above.

### Linux install and rollback · 20d6307b

The default Linux ZIP measured 625,710,807 bytes, or 742,607,729 installed. SHA-256 starts with `63cc7a4cfe72`. The normal title opened the 192-cell showcase through the visible controls, saved with F5, quit and continued. The 128-cell office ran from a read-only install at a path containing a space, with a clean profile, no network and no checkout. The monitor, table, help, minimize and restore worked there. The exported park verified at tick 41,393. The office shortcut in a separate preview profile saved 7,060 points. SDL's PulseAudio driver delivered a stereo 44.1 kHz stream to a private PipeWire device. Its 48 kHz monitor returned 409,600 frames with peak −11.91 dBFS and RMS −33.97 dBFS.

| Display check | Logical size | Renderer pixels |
| --- | --- | --- |
| X11, private Xvfb and NVIDIA Vulkan | 736 × 464 | 736 × 464 |
| Wayland, private compositor at 150% and CPU Vulkan | 736 × 464 | 1,104 × 696 |
| Wayland, private compositor at 200% and CPU Vulkan | 736 × 464 | 1,472 × 928 |

The three windows rendered six test frames, changed speed and resized. All three produced the same 659,975-byte park, SHA-256 prefix `48a8dfe49b20`, at tick 3,326. These are virtual displays on Linux. Physical multi-monitor changes still need review.

The [reinstall procedure](../standalone-build.md#before-changing-a-release) used the earlier packaged Linux ZIP `ab557c7bfdf1` and the default candidate. The old program saved at tick 1,135. Continue on a copy of its profile using the new installation reached 1,167. The original installation resumed its original profile to 1,172 and the newer installation resumed its own to 1,203. F5 and Last visit worked on all four legs. Each profile retained all its hashes while the other ran. The two current Last visit payloads and their two backups matched the four independent exports byte for byte.

### Desktop packages from the same source

| Target | ZIP bytes | Installed bytes | SHA-256 prefix | Local evidence |
| --- | ---: | ---: | --- | --- |
| Linux x86-64 | 625,710,807 | 742,607,729 | `63cc7a4cfe72` | Native NVIDIA Vulkan and software Vulkan |
| Windows x86-64 | 627,033,185 | 746,272,243 | `7f1b3a8942a5` | Wine 11.23 on Linux |
| Universal macOS | 655,148,158 | 782,484,478 | `794a4370cd8f` | Archive, shaders, executable slices and resource seals |

All three use the default PCM representation with 53 effects and music cues and 3,662 voices. The [portable checker](../standalone-desktop.md#check-the-same-park-on-another-computer) followed the starter across Linux → Windows under Wine → Linux at ticks 3,326, 3,337 and 3,348. Each export hash matched the next input. The SHA-256 sequence was `cb116807ca6e` → `48a8dfe49b20` → `95572387a5fb` → `0b5057f2b03b`. Each of the three checks also exercised resize, a separate showcase, walking, HQ, title, sandbox, reserve and recovery from a damaged Last visit. No installation used a personal profile. The simulator verified all three output files.

## Choices made

Use Vulkan on Linux and Windows, Metal on macOS. SPIRV-Cross retains explicit binding numbers. Metal uses one buffer namespace, so the model vertex shader's two storage slots follow the two uniforms. The builder checks for missing, duplicate and unexpected Metal bindings. Keep all 3,715 voices, effects and music recordings in PCM WAV format for playback without a codec install.

## Tests

- Ran `engine/viewer/setup.sh` and `spirv-val` on all eight outputs. Compared the Vulkan model vertex binary before and after the binding change. It was identical.
- Ran `python3 engine/viewer/shaders/build.py --metal DIR` with SPIRV-Cross. All eight stages passed the resource checks.
- Completed Zig semantic checks for Linux x86-64, Windows x86-64, macOS Intel and Apple Silicon with each target's SDL headers. Ran the first Linux trial with `--check` under the GPU lock and a dedicated profile.
- Ran the focused `audio_test.zig` test filtered to `sound: ship` on both the source Vorbis library and all 526,492,950 bytes of prepared WAVs. The dummy playback callback ran in each case.

- Synthetic archive trials reject absolute paths, parent traversal, alternate separators, drive prefixes, NT devices, name collisions across case and Unicode normalization, arbitrary symlinks and child writes under links. Only three fixed framework aliases may appear.
- A Wine 11.23 trace isolated an unsupported NT lock call during profile save. The three slot tests and two achievement merge and recovery tests passed under Wine with a synchronous Win32 lock held until the writer closes.
- Combined the two native Mach-O slices and checked the application and framework resource manifests, page hashes and both bundle seals in a signed test app.

## Left

Item 84 owns native acceptance for each release revision. On a clean system, run `check --play` on Windows x64 with Vulkan, an Intel Mac on macOS 11 or newer, and an Apple Silicon Mac on macOS 13 or newer. Both Macs require Metal. Verify Finder launch and audio on those hosts. The cross-build checked the Metal shader bindings, signed code and resources. Only a Mac can check runtime Metal compilation and Apple's signature policy. No upload or change to player data.
