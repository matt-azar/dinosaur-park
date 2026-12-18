# Research, advisers and story

Status: open

Item-142 compares Dinosaur Park 0.3.1 at `0ac406c5` with the Zig game. The [69-case ledger](../../../tests/fixtures/comparison/research-story.psv) records each observation, test and outstanding variation.

## Done

- Restored the opening review cadence, stable ordering, release offers, complaint thresholds, housing estimates, service coverage, foliage losses, bus complaints and current ticket advice. Adviser cards validate prices and availability again on use. Release starts placement and leaves the animal in the hatchery until a legal site is chosen.
- Repaired question routing, species jokes, simple arithmetic, current bindings, interior guidance and stale adviser offers. Live replies now distinguish names, animal numbers and bus numbers, report completed digs, next goals, fair prices, casualties and current crowds. The research pages agree on the next action. Fossil sales offset research in the summary and remain separate in the books.
- Kept the journal through a long game and sandbox conversion. Restored distance rounding, witness locations, confirmation timing and final charge behavior. A nonlethal shot during the charge leaves the charge active.

## Measured

Seed 12345 starts with $250,000 and two teams. Fourteen expeditions and five paid studies produced the same 50.04% Stegosaurus genome. After release at tick 53500 and opening at 53650 the Zig replay reached tick 63000 with two reviews, $77,350 and three guests. Ten restarts reproduced the events and checkpoint byte for byte across one and four workers. The reference's 62 logged questions reached the same intents in a paid park. The cast test compares 572 dialogue records with 0.3.1 including speaker, condition, text and clip. It does not play every clip.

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
    --test-filter 'owner encouragement' --test-filter 'room prompts' \
    --test-filter 'food and drink counter' --test-filter 'employee names and' \
    --test-filter 'adviser rounds' --test-filter 'saved Thought' --test-filter 'saved Incident' \
    -lc -L "$sdk/lib" -rpath "$sdk/lib" -lSDL3 src/ui/clay/layout.c \
    --dep park --dep content --dep sdl -Mroot=src/unit.zig \
    -Mpark=src/kernels/standalone.zig -Mcontent=data/root.zig -Msdl="$sdk/sdl.zig"
```

## Left

Check the partial rows for remaining interactive variants, including park safety, sight lines, physical screen and audio behavior. A routed question alone cannot verify the displayed numbers, location target or recording.
