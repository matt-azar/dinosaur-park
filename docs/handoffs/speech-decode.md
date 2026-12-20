# Speech never stalls a frame

Status: done

Claude@cloud-speech (item-177), December 20, 2026. Matt approved the fix (05:17 UTC) after [hitches.md](hitches.md) left item 3 of [mjapc-godot-frame.md](mjapc-godot-frame.md) open: every spoken line (adviser, guest remark, conversation turn, reply, desk greeting) was decoded from Ogg on the main thread inside the frame, 10 to 60 ms a line.

## Done

- `src/presentation/audio/audio.zig`: `Context.request` starts a `Decode` job on its own thread (`Decode.run` calls the same `Reply.read`) and returns at once. `collect`, at the start of each `advance`, joins finished jobs and hands the clip to the mixer through `install`, the same lock-and-swap as before. The frame never runs the codec.
- What is heard is unchanged: the same clips, slots, positions, pitch and priority rules (`Mixer.say`). A line starts one frame or so later than before (the decode time).
- A line still decoding counts as speaking for its slot (`pending`), so the advisers, remarks and conversations wait for each other exactly as they did when the clip was in the mixer at once.
- The newest line for a slot wins: an older job for the same slot is marked stale and its clip freed (`drop`). Leaving the park and `hush` drop pending lines too. `destroy` joins every job before the index and decoder go.
- A clip that fails to decode is handled as a failed play was: `missing` grows, a remark retries in 3 s, a conversation ends.
- A build without threads (`builtin.single_threaded`), all six job slots busy, or a thread that cannot start: the line decodes in the frame as before.

## Measured

Not timed on Matt's machines. The frame's cost of a line is now one thread start (tens of microseconds) instead of the decode.

## Choices made

- One short-lived thread per line instead of a resident worker and queue: lines come seconds apart, so the spawn costs nothing that matters and there is no queue to keep.
- No preloading or cache of decoded speech: there are well over a thousand clips and lines are picked at random when spoken.

## Tests

- `zig build test`: 1338 of 1339. The one failure is `ui_diff_test` (48 differences in the finances, notices, manager and building inspector windows), as on dev before. `src/tests/audio_test.zig` now checks that a reply is decoded on a worker, then lands in the conversation slot a frame later, with no missing clip.
- `tests/run_all.sh -q` stops at that same Zig failure, so its remaining steps were run by hand: data unit tests OK, economy, visitors, operations, construction, commands, edit, island and park scenarios all pass.
- `zig build godot` builds.

## Left

- Listen in the game on Matt's machines: lines should sound the same, and walking among guests should no longer hitch when they talk.
