# Optional desktop Vorbis packages · item 106

Status: open

Codex@dellpc · December 17, 2026

## Done

The [desktop builder](../../engine/desktop/package.py) accepts `--compact-audio` on Linux, Windows and macOS. Add the flag to the corresponding `engine/desktop.sh` build in [the desktop guide](../standalone-desktop.md) and choose a fresh output directory. It places the existing Ogg recordings and speech index in the package unchanged. Ordinary packages still use 16-bit WAV. The browser, source viewer, headless simulation and native imports are unchanged.

## Measured

All 53 effects and music cues and 3,662 voice recordings have the same rates, channel counts and frame counts as the WAV export. The raw recordings occupy 79,679,811 bytes in Ogg and 526,492,950 bytes in WAV. Across 263,164,745 interleaved samples the maximum absolute difference from the local libsndfile float decoder was 0.000000298. Repeating the WAV quantization differed by at most one 16-bit step.

The cue bank occupies 47,406,112 decoded bytes. Speech loads on demand before the SDL stream lock. The longest recording takes 1,400,036 decoded bytes. Even doubling that line for a joined reply fits the existing three speech buffers in 8,400,216 bytes total. The mixer still plays at most two voices together.

## Choices made

[The desktop recipe](../../engine/desktop/vorbis.py) checks the [published Xiph SHA-256 values](https://www.xiph.org/downloads/) for libogg 1.3.6 and libvorbis 1.3.7. It reuses the desktop download cache for offline builds. Zig compiles the reference C sources for the selected target. The package carries both BSD notices and the additional [preserved LPC notice](https://github.com/xiph/vorbis/blob/v1.3.7/lib/lpc.c) in `LICENSES.txt`.

[Zig](../../engine/sound/vorbis.zig) owns the bytes read from disk and the final interleaved float samples. [The decoder](../../engine/sound/park_vorbis.c) uses [memory callbacks](https://xiph.org/vorbis/doc/vorbisfile/ov_open_callbacks.html), so Windows uses the game's normal path handling. No C file handle crosses runtimes. Each input is limited to 4 MiB. The largest current file is 1,269,231 bytes. The usual rate, channel and frame bounds apply to decoded samples.

## Tests

- An isolated comparison decoded all 3,715 files against both the current WAV export and libsndfile float output.
- The Zig audio test with SDL dummy output played the menu on Linux and under Wine 11.23. A temporary driver read every indexed voice, mixed joined replies, exercised the two-speaker rule and rejected empty, short-header and over-limit inputs.
- The portable checker accepted the existing Windows PCM package. A normal WAV-only test loaded the full cue bank without any Xiph build inputs.

## Left

Finish archive and interactive checks. Windows on hardware and both native Mac targets still need playback checks. This flag is opt-in. It does not authorize changing the release default.
