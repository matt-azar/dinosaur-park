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

The viewer's interactive host initializes `Audio` with the assets directory and supplies `frame(settings, world, orbit)`, using a null world during the menu or loading screen. Forward each observed event once, call `poses(models)` after drawing residents, and use `ui`, `preview`, `card`, `say`, `reply` and `hush` for user interaction. Headless and screenshot runs skip initialization. Interactive `--mute` calls `Audio.initText` so the speech index still supplies replies without a codec or an audio device. No game state or saves refer to an audio device.

The regular source tree plays through a dynamically loaded system libsndfile when available. To ship to a machine without a decoder, run `python engine/sound/prepare.py assets OUTPUT_DIRECTORY` on a build machine with libsndfile. Use this separate directory as the viewer's audio root. The optional `--without-speech` keeps the subtitle index and skips voice recordings. No codec install is needed for a PCM bundle.

## Tests

Both audio roots passed the focused checks. They exercised an actual SDL dummy callback, the cue bank, priorities, stereo, clipping, music, persistent engines, muting, adviser repeat limits, speech, UI previews, weather, stride and roar feedback, and an unchanged digest after sampling a live operations park. From `engine/`, run

```sh
zig test -lc -lSDL3 -fno-llvm -OReleaseSafe --dep park \
  -Mroot=audio_test.zig -Mpark=../native/src/standalone.zig --test-filter 'sound:'
```

Set `PARK_AUDIO` to the prepared directory to run the same check on PCM.

## Follow-up against the shipping game

The interactive host now forwards the actual adviser card, including the survey or embryology study. Hiring an adviser plays the introduction. Reviews announce new important issues and suppress the messages already on file when loading a park. The two advisers still take turns. Warning, alert, informational and favorable chimes use the severity of the park's own notices and the original one-, three-, two- and one-second cooldowns respectively.

Guest replies use the person addressed, even when a party member shares a plan with the leader. Each speaker has a separate turn counter keyed by handle, generation and person number. First introductions include the recorded owner greeting before the current thought. Party members in view remember the meeting. A second conversation with a cleaner or vehicle crew while the owner bonus is active gets the shorter response. Paired lines share a voice, position and pitch. The subtitle includes the same two sentences. The listener uses the owner's current eye height and walk phase. A parked helicopter is silent, and reserve ambience follows the daytime and night clock used for lighting.

The focused run passed all 23 entries on both source Vorbis and the prepared PCM directory. It includes a group of two adults and two children, a first and repeat exchange, a cleaner's reply, a survey card, a cooldown shared by two different alerts and the same park digest before and after listening. The latest dummy callback started in 12 ms on Vorbis and 20 ms on PCM, with local machine load affecting both.

Staff replies now follow the current job. The two advisers have separate lines for their desks, a report, a walk and the way home. Other staff distinguish work in progress from the trip to a job. A helicopter pilot collecting a patient answers differently from a pilot moving an animal. A player conversation and a headline can both play. When those overlap, the mixer drops any incidental remark to keep the two-voice limit.

The 23 checks passed again with both audio roots. They now check the eight adviser responses, muted text and the priority of an incoming conversation or headline over unsolicited speech.

## Equipment and weather

All 53 cue names in `scripts/audio.gd` now have a sound table entry, a source recording and a clip in the PCM export. The newly connected eleven include the two variants of the owner's rifle, cycling and reload sounds, both impact cues, the helicopter gun, the axe, the tree falling and the campfire loop. The existing packer already exports every recording in the sounds directory.

The kit listens to successful simulation actions. The owner's normal shot and The Stray's quieter dart use different pitch and volume, with a delayed `rifle_bolt` after a dart. The normal cycle and reload use `bolt_open`, `round_in` and `bolt_close` when the saved clocks cross the original sound markers, including partial refills. In The Tables Turn these sounds come from the crouching owner. A second click while the equipment is busy produces no second shot. Camp work retains the struck cell for the host even if the player immediately turns. The fire burns in the same six positional loop slots as engines. The helicopter can have both rotor and gun loops. The story's hit and roar counters supply new effects once, and Moby's feet follow the visible rig when available.

`2da7046` repaired a mismatch between weather in the reserve and its nighttime presentation. The season holds at dusk while actual weather advances through the 240-second night, following `Game.sim_tick` and `Events.sim_tick`. The ecology, sky and sound now use the same weather. The park calendar remains unchanged. Wading suppresses footsteps according to the terrain under the player even when the body moves up. A bridge crossing remains dry. Thunder follows the original distance delay, level and pitch variation.

All 24 checks passed on both source Vorbis and the PCM export. The focused equipment check used an empty reserve to harvest a real tree, turn before hearing it fall, build a fire, shoot, reject an immediate second attempt and complete a partial reload with a fresh listener. It then exercised the dart command and wading, and supplied the helicopter and story counters directly to isolate audio from the chase logic. The three weather checks passed. Seed 63 at 128 cells had a storm over the seventh sunset. Resuming from a dusk checkpoint reproduced the three strikes in the next minute and the final digest. Rain stopped that night while seasonal growth stayed fixed until dawn.

## Left

The checks use dummy output and do not verify speakers or subjective dialogue balance. Existing speech pronunciation review stays with the speech assets. Conversation turn counters live in the viewer, while first meetings and the active staff bonus belong to the saved park.
