# Standalone sound, music and speech · item 79
Status: done

Codex@dellpc working under the shared standalone engine claim.

## Done

`9625d33` added the standalone viewer's sound controller and offline checks. It uses the existing [recordings and controller](../sound.md) for the menu theme, optional park music, environmental layers, visitor, staff and adviser voices, footsteps, dinosaur calls, UI and vehicle sounds.

Three UI slots respect priority, fourteen positional voices enforce distance and priority, the six closest motors retain their phase and each environmental sound gets one slot. Two positional speech slots follow the current conversation and nearby unsolicited remarks. The advisers share one queue. The speech catalog supplies the exact text of the selected variant even when its audio file is missing. The final pass connected a visible dinosaur's gait to footfalls and played its roar animation when the matching call reached the mixer.

## Measured

On dellpc, both the Vorbis and PCM runs reached the first SDL dummy playback callback in about 14 ms after requesting a device. The one-time 42-cue load took 329–377 ms from Vorbis and about 118 ms from PCM in the diagnostic build. This measures software startup. Physical playback delay depends on the device and audio driver.

The optional packer exported 3,715 recordings, including all 3,662 speech clips, to 526,492,950 bytes of PCM WAV files plus the index. No generated recordings are checked in.

## Choices made

SDL3 requests interleaved stereo in its existing audio thread. The callback mixes at 44.1 kHz in blocks of at most 512 frames. It never loads files, does simulation work or waits for a video frame. The host decodes a spoken line before exchanging it with the active slot. The listener has independent random state. The simulation and command line need no audio device.

The viewer's interactive host initializes `Audio` with the assets directory and supplies `frame(settings, world, orbit)`, using a null world during the menu or loading screen. Forward each observed event once, call `poses(models)` after drawing residents, and use `ui`, `preview`, `advice`, `say`, `talk` and `hush` for user interaction. Skip initialization in headless, screenshot and command-line muted modes. No game state or saves refer to an audio device.

The regular source tree plays through a dynamically loaded system libsndfile when available. To ship to a machine without a decoder, run `python engine/sound/prepare.py assets OUTPUT_DIRECTORY` on a build machine with libsndfile. Use this separate directory as the viewer's audio root. The optional `--without-speech` keeps the subtitle index and skips voice recordings. No codec install is needed for a PCM bundle.

## Tests

Both audio roots passed the focused checks. They exercised an actual SDL dummy callback, the cue bank, priorities, stereo, clipping, music, persistent engines, muting, adviser repeat limits, speech, UI previews, weather, stride and roar feedback, and an unchanged digest after sampling a live operations park. From `engine/`, run

```sh
zig test -lc -lSDL3 -fno-llvm -OReleaseSafe --dep park \
  -Mroot=audio_test.zig -Mpark=../native/src/standalone.zig --test-filter 'sound:'
```

Set `PARK_AUDIO` to the prepared directory to run the same check on PCM.

## Left

The shared viewer host owns interactive wiring and packaging. The checks use dummy output and do not verify speakers or subjective dialogue balance. Existing speech pronunciation review stays with the speech assets.
