# Research, advisers and story

Status: done

Item-142 compares Dinosaur Park 0.3.1 at `0ac406c5` with the Zig game. The [69-case ledger](../../../tests/fixtures/comparison/research-story.psv) records each observation, test and remaining difference.

## Done

- Restored the opening review cadence, stable ordering, release offers, complaint thresholds, housing estimates, service coverage, foliage losses, bus complaints and current ticket advice. Adviser cards validate prices and availability again on use. Release starts placement and leaves the animal in the hatchery until a legal site is chosen.
- Repaired question routing, species jokes, simple arithmetic, current bindings, interior guidance and stale adviser offers. Live replies now distinguish names, animal numbers and bus numbers, report completed digs, next goals, fair prices, casualties and current crowds. The research pages agree on the next action. Fossil sales offset research in the summary and remain separate in the books.
- Kept the journal through a long game and sandbox conversion. Restored distance rounding, witness locations, confirmation timing and final charge behavior. A nonlethal shot during the charge leaves the charge active.

## Measured

Seed 12345 starts with $250,000 and two teams. Fourteen expeditions and five paid studies produced the same 50.04% Stegosaurus genome. After release at tick 53500 and opening at 53650 the Zig replay reached tick 63000 with two reviews, $77,350 and three guests. Ten restarts reproduced the events and checkpoint byte for byte across one and four workers. The reference's 62 logged questions reached the same intents in a paid park. The cast test matched all 572 dialogue records with 0.3.1 on speaker, condition, text and clip. The SDL test decoded 4,267.49 seconds and verified that every recording started and could be interrupted. It sampled playback and checked the text instead of listening to each recording to the end.

The six-person test matched 30 guest requests to the original clips and checked first meetings, hunger, a favorite species after seven seconds, interruptions and silent captions. Native input at 960×600 showed “F Talk to Jennifer Lopez.” The first meeting wrapped the speaker’s name and both sentences. F again showed her shorter hunger reply. The counter and duty tests checked 80 counter greetings and 28 field replies. The office walk reached the desk, opened the 4.3-star overview with 45 guests, $44,336 in cash and yesterday’s −$3,742, then returned to the chair with Escape.

The gate test covered an inaccessible entrance, an investigation and paid admissions after reopening. In the shared exhibit comparison, separating and reuniting two Edmontosaurus changed comfort from 60% to 45% and back. Paula had been reporting each animal below 65%. She now raises a single priority-1 item per species and exhibit below 35%, as in 0.3.1. After removing two rows of screening trees, 20 seconds of viewing produced 22 clear units from 112 and an eased 5.37267 mark in both engines.

The long-journal test exercised 513 entries, paging, sandbox conversion, 257 unread entries and malformed saves. The 98-test native sample passed with dummy SDL audio. It includes a seated owner using desktop controls, welcome portraits, binding labels, the 4-second confirmation and both Moby outcomes.

The 59-test native adviser run checked a seated and standing Show me click, two speaker colors, all ten panel choices and the Paths tool with unchanged cash. It sampled a real sale before and after relocating the shop, counted a live patient and one casualty, and timed one egg through release eligibility. A crowded block or repeated weather or queue complaints now lead to a concrete map location and tool.

The physical-line tests rejected the undersized habitat and accepted 4095 of 16380 traversable cells. Each deliberate obstruction produced its own warning and cleared after repair. Remaining in breach through dawn foreclosed a second search. The gun trace hit a goat, a guest and an employee in order, and charged the two $5,000 compensation payments. Both endings checked Rupert, Silas, Starbuck and Horatio.

## Choices made

The reference completes a nominal 30-second egg in 451 floating-point steps. Zig uses exactly 450 simulation ticks. The comparison releases at a fixed later tick. Journal continuations switch to STY3 only above 256 entries. A bounded continuation accepts up to 131072 entries. Existing layouts remain readable. The archive deliberately uses pages to keep all entries reachable in the smaller HUD.

## Workarounds

Run the original script in a temporary copy of an imported reference project. The probe seeds the same paid research decisions and stages some comparison states directly, including review totals and adviser scores. Existing original test logs cover longer scenarios. Controlled contacts and a mid-visit save make Moby's damage repeatable. Those checks do not assert identical unscripted movement.

## Tests

Follow the [testing guide](../../testing-flags.md) and set `REF` to the imported original checkout, `ASK` to its asktest.log and `OUT` to an empty scratch directory. The probe creates no files in the original checkout.

```sh
export PARK_PROFILE="$OUT/profile"
python3 tools/comparison/reference.py "$REF" --probe tools/comparison/research_story.gd \
    --marker 'RESEARCH STORY PROBE PASS' --timeout 95 >"$OUT/reference.log"
zig build-exe -j3 -ODebug --dep content --dep park -Mroot=src/main.zig \
    -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -femit-bin="$OUT/park"
python3 tools/comparison/research_story.py "$OUT/park" \
    --godot-log "$OUT/reference.log" --ask-log "$ASK"
PARK_EXE="$OUT/park" tests/research.sh
sdk=$(src/viewer/setup.sh)
PARK_AUDIO="$PWD/assets" SDL_AUDIO_DRIVER=dummy zig test -j3 \
    --test-filter research-story --test-filter 'sound:' --test-filter 'worker keeps' \
    --test-filter 'open-operate holding pen' --test-filter 'open-operate company splits' \
    --test-filter 'owner encouragement' --test-filter 'room prompts' \
    --test-filter 'food and drink counter' --test-filter 'employee names and' \
    --test-filter 'adviser rounds' --test-filter 'saved Thought' --test-filter 'saved Incident' \
    -lc -L "$sdk/lib" -rpath "$sdk/lib" -lSDL3 src/ui/clay/layout.c \
    --dep park --dep content --dep sdl -Mroot=src/unit.zig \
    -Mpark=src/kernels/standalone.zig -Mcontent=data/root.zig -Msdl="$sdk/sdl.zig"
```

The office probe uses a populated sandbox with a headquarters. The staffed park recipe is in [Open and operate](open-operate.md). It continues the existing park to the second statement, enters the room, walks toward the desk and activates the computer through the owner's actual use prompt. The two saves isolate the change of view.

```sh
python3 tools/comparison/probe.py tools/comparison/research_story_room.zig "$OUT/room" -O Debug
"$OUT/room" "$OUT/staffed.park" "$OUT/history.park" "$OUT/desk.park"
"$OUT/park" verify "$OUT/history.park"
"$OUT/park" verify "$OUT/desk.park"
```

For the conversation, use the day-nine save and the exhibit probe in [Open and operate](open-operate.md). Stand beside the guest, press F twice and compare the two replies. The name and current need follow the person in the save.

```sh
python3 tools/comparison/probe.py tools/comparison/research_story_talk.zig "$OUT/talk" -O Debug
"$OUT/talk" "$OUT/books.park" "$OUT/guest.park"
"$OUT/park" verify "$OUT/guest.park"
```

## Left

All 69 checks have evidence. The route combines a paid replay with controlled story, desk, adviser and spoken encounters. It does not require the two independent engines to choose the same random path through every unscripted conversation.
