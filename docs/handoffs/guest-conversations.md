# Guests hold conversations

Status: done

Matt (2026-12-19): "Make NPCs talk to each other (sparingly, so it's not annoying). They'll probably need to be given significantly more lines. They should mainly talk to others within their own party. Make them have conversations rather than simply blurting out single lines." Item 4 of his message, item-164.

## Done (`521d422b`)
- 87 recorded conversations, 218 lines, in `tools/speech/conversations.json`: 16 small-talk, 7 about dinosaurs, 8 about one species each, 30 about needs, weather and how the day is going, 18 between a child and a grown-up, 3 between two children, 7 between strangers. Two to four turns each.
- `tools/speech/catalog.py` turns each turn into a line `cv_<id>_<n>` (groups `talk_adult` = m1-m3, f1-f3 and `talk_child` = boy, girl). `build.py` writes the turn order to `index.json` under `talks`, checks it in `--check`, and deletes the m3/f2 takes that only exist to make a child's clip. 1,222 new clips (about 6 MB).
- `src/game/advisers/conversations.zig` picks a partner and a talk. `speech.guestVoice` is the one voice rule for remarks, replies and conversations.
- `src/presentation/audio/audio.zig` plays the turns in the remark slot. How it chooses and paces is in `tools/speech/README.md`, "Guest conversations".
- Tests: `src/tests/guest_conversation_test.zig` (voices and parts, a hungry pair talks about food, no repeats, distance, strangers; every talk voiced in each part's voices).

## Choices made (not confirmed by Matt)
- Two times in three a remark becomes a conversation when someone stands within 3.5 m. After a conversation 45-90 s pass before the next, after a single remark 25-50 s (it was 22-45 s). So guests speak a little less often than before, but in exchanges.
- Strangers talk only when the guest's own party is not beside them, or one time in eight. Children never talk to strangers.
- Seniors who speak with the older voices (one in eight seniors) take no part, to keep the clip count down. Staff take no part.
- No captions. Remarks had none in 0.3.1 either.
- Guests do not stop or turn to face each other. That would be a simulation change.
- The sound setting is still labeled "Guests remark as you walk past" and turns both off.

## Workarounds
- `src/game/` and `src/presentation/` are inside item-142's claim. The Zig edits are small and in files item-142 has not changed (rule 13), so this item claims only `tools/speech/` and `assets/speech/`.

## Tests
    zig build test
    tests/run_all.sh -q
    uv run --with numpy --with scipy --with soundfile python tools/speech/build.py --check
    uv run --with numpy --with scipy --with soundfile python tools/speech/test_speech.py

## Left
- Listen in the game (walk among a family in the showcase). Not heard by ear in the cloud.
- More lines are cheap to add: about 0.6 s a clip on 4 cores in the cloud, the whole set in 25 minutes.
