# Optional desktop Vorbis packages · item 106

Status: done

Codex@dellpc · December 17, 2026 · `5e5e6bb0`

## Done

The [desktop builder](../../engine/desktop/package.py) accepts `--compact-audio` on Linux, Windows and macOS. Add the flag to the corresponding `engine/desktop.sh` build in [the desktop guide](../standalone-desktop.md) and choose a fresh output directory. It places the existing Ogg recordings and speech index in the package unchanged. The [standalone source builder](../standalone-build.md) also accepts `--compact-audio` for a desktop channel or `all`. Ordinary packages still use 16-bit WAV. The browser, source viewer, headless simulation and native imports are unchanged.

## Measured

All 53 effects and music cues and 3,662 voice recordings have the same rates, channel counts and frame counts as the WAV export. The raw recordings occupy 79,679,811 bytes in Ogg and 526,492,950 bytes in WAV. Across 263,164,745 interleaved samples the maximum absolute difference from the local libsndfile float decoder was 0.000000298. Repeating the WAV quantization differed by at most one 16-bit step.

The cue bank occupies 47,406,112 decoded bytes. Speech loads on demand before the SDL stream lock. The longest recording takes 1,400,036 decoded bytes. Even doubling that line for a joined reply fits the existing three speech buffers in 8,400,216 bytes total. The mixer still plays at most two voices together.

The timing runs used two CPU cores and files extracted from each package. Times include local file access with a warm cache and exclude opening the output device.

| Target | Load 53 cues | Voice median | Voice 95th percentile |
| --- | ---: | ---: | ---: |
| Linux x86-64 | 343 ms | 2.19 ms | 5.89 ms |
| Windows x86-64 under Wine 11.23 | 375 ms | 2.37 ms | 6.50 ms |

The original Ogg files occupy 77,307,087 bytes in each ZIP. The earlier desktop ZIPs used 456,583,193 bytes for the same set of recordings. The measured package sizes include models, two parks, licenses and platform libraries.

| Target | ZIP bytes | Installed bytes |
| --- | ---: | ---: |
| Linux x86-64 | 246,577,772 | 296,040,524 |
| Windows x86-64 | 247,895,121 | 299,702,798 |
| macOS universal | 276,084,029 | 336,018,886 |

### Independent build

At `e97dbb60`, `engine/standalone.sh all OUT --software --compact-audio` ran from a separate source tree. The complete run verified 4,717 source inputs, 12 generated files and 17 outputs. The resulting Linux, Windows and universal Mac ZIPs measured 246,581,568, 247,899,443 and 276,089,339 bytes. Each included 53 cues and 3,662 voice lines. The browser ZIP retained its separate set of recordings. The [default candidate](engine-desktop.md) uses PCM.

## Choices made

[The desktop recipe](../../engine/desktop/vorbis.py) checks the [published Xiph SHA-256 values](https://www.xiph.org/downloads/) for libogg 1.3.6 and libvorbis 1.3.7. It reuses the desktop download cache for offline builds. Zig compiles the reference C sources for the selected target. The package carries both BSD notices and the additional [preserved LPC notice](https://github.com/xiph/vorbis/blob/v1.3.7/lib/lpc.c) in `LICENSES.txt`.

[Zig](../../engine/src/presentation/audio/vorbis.zig) owns the bytes read from disk and the final interleaved float samples. [The decoder](../../engine/sound/park_vorbis.c) uses [memory callbacks](https://xiph.org/vorbis/doc/vorbisfile/ov_open_callbacks.html), so Windows uses the game's normal path handling. No C file handle crosses runtimes. Each input is limited to 4 MiB. The largest current file is 1,269,231 bytes. The usual rate, channel and frame bounds apply to decoded samples.

## Tests

- An isolated comparison decoded all 3,715 files against both the current WAV export and libsndfile float output.
- A temporary Zig test runner set `pub const compact_audio = true` and asserted the selected root at compile time. Ordinary `zig test` uses Zig's own runner as its root and exercises the default loader. With the explicit compact runner, SDL dummy output played the menu on Linux and under Wine 11.23. The test read every indexed voice, mixed joined replies, exercised the two-speaker rule and rejected empty, short-header and over-limit inputs.
- A normal WAV-only test loaded the full cue bank without any Xiph build inputs. The 53 newly exported WAVs matched the previous exports byte for byte.
- Built each platform with the download cache populated and network fetching disabled. The portable checker accepted all three compact archives and the prior Windows PCM build. Compared all 3,715 Ogg files, the speech index and all three notices with their source files byte for byte.
- The optional checker reported a damaged Vorbis identification header and a missing license section in two temporary negative checks.
- Opened the installed Linux package from a different working directory in a private X11 display with CPU Vulkan. Recorded 599,040 stereo frames at 44.1 kHz through the SDL disk output. The title music matched the original PCM after accounting for volume. Clicking Staffed park replaced that track with nonzero game audio. A clean exit wrote a new profile slot.
- The universal app passed both architecture and ad hoc resource seal checks. Both Mach-O executables import the packaged SDL framework and libSystem only. Two Intel builds in separate temporary directories produced identical executable hashes.
- Also played the compact Linux office build through SDL's PulseAudio driver. A private PipeWire sink accepted a 44.1 kHz stream. The monitor captured 425,984 stereo frames at 48 kHz, with a peak of −16.44 dBFS and RMS of −35.04 dBFS. Pinball saved 1,030 points. This checks the device output path without routing sound to the laptop speakers.

## Left

Native playback still needs checking on Windows x86-64 and both Mac architectures. Use an interactive title session, enter a park, trigger a conversation and check the mute and speech controls. The automated window and title checks do not open the audio device. The release default remains PCM.
