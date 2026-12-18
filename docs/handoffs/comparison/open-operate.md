# Opening and operating a park

Status: open

[The 60 cases](../../../tests/fixtures/comparison/open-operate.psv) distinguish the measured results from the remaining controls and scene comparisons. The reference is Dinosaur Park 0.3.1 at `0ac406c5`.

## Done

- Restored tick-by-tick admission credit, whole-party capacity checks and exit handling when the last gate disappears. Restarts retain both the old forecast and the next waiting party.
- Restored personal receipts, room decisions and status in inspections. The visitor inspector follows one generation of a guest slot. Its entries retain individual origin, price, ticket and purchases even when the leader changes.
- Updated observed bus waits and trip durations, transfer estimates, slow bus feedback and interrupted vehicle refunds. A removed route forgets its timing. Active routes keep what they learned after loading.
- Compared prices, promotion timing, age fares, campaign draw, kitchen rebates, daily statements, sales by item, reputation and feedback windows. The attendance report includes the displayed attraction breakdown, favorable or adverse weather and no-rating state.
- Compared guest decisions and observations around food, rest, rain, lodging, recommended activities, crowds, alarm propagation, viewing distance and cleanup. The ledger gives the individual test names.

## Measured

The standalone 0.3.1 Showcase trace followed Laura, Samuel and Teresa Romano from tick 176 through 14894. The 1,222 samples included nine needs stops, two impulse stops, seven seen species and a 1,200-tick queue. Their $2,109 group purse fell to $7 after $852 in food and $1,250 in accommodation. Admission was $750 separately. Their last reported happiness values were 52.44%, 52.44% and 65.88%.

A December 18 controlled family itinerary matched receipts 390, 330 and 240 and the learner and child ratings. Godot nature adult rated 0.59598650 with value -0.01 and thought `pricey_museum`. Zig rated 0.60598650 with value 0. The case stays partial.

In a paid Zig park, seed 12345, the first three-person family entered at tick 23056 and left at 28039. The two adults paid $301 each and the child paid $151. They spent a further $208, $84 and $126 and retained separate bills. All fourteen queue entries reached service on the next tick. They saw two species and remembered three shows. All three named Deinonychus as their favorite. The individual reviews matched their last receipts. These measurements use different parks. A separate fixed-price probe exercises the same ticket rounding and family billing in both games.

The paid run starts at $250,000, opens gates, borrows and repays $10,000, changes prices, advertises to families and wealthy visitors, chooses a mascot, closes and reopens, then closes again. One uninterrupted worker and four workers across 56 restarts gave the same event stream and final save. There were twelve closes, 93 guest admissions, 93 departures, $22,743 in tickets and $12,477 in guest purchases. Employees bought another $384 on breaks. On day ten eight of thirteen active visitors favored family experiences. The following close brought 24 exit interviews and an empty park. The last balance was negative $1,611, with a 91.59% recent-review mean and 82.87 reputation.

Peak sampled attendance on that route was thirteen. There were no litter drops. A separate burst admitted 105 visitors to two copies of the same operations park. After 1,500 ticks the park without a cleaning hut had 17 spills and 30 pieces. The largest pile measured 2.85 units at tile 3652. The staffed control had no spills. Both saves reopened with all 105 guests. In the Showcase cleanup measurement a 3.0-unit pile fell to 1.8 and then zero. Reloading after the first pass gave the same outcome. High-quality 1280×720 Showcase captures covered Guest Feedback, the finance book and Elena Patel's guest panel.

The paired enclosure started in holding at 3.15. A short path raised the mark to 6.9, a longer path to 7.8, two rows of trees lowered it to 6.07756 and the tower raised it to 6.47756. In both games, ten adult Edmontosaurus contributed 9.9366875 attraction in one group and 10.2 after a fence separated them into groups of five. Scores, draw, weakest component and observed viewing all agreed to 0.0001.

At 1280×720 and 960×600 the history hovers gave $16,178 profit and $48,078 cash on day one, −$3,742 profit and $44,336 cash on day two. The guest peaks were 105 and 61. In the longer run the stand at 58,26 ended day eight with 55 customers, $1,572 in sales and 12 refusals. All seven selected bars agreed with the ledger. Day three included the price marker and a loss of $240.

The matched day statement included fifteen workers, twelve beds and three daily commutes. Receipts, rent, repairs, payroll, the marketing spend and upkeep produced $1,242 of operating income and $3,330 in costs. Both engines reported a loss of $2,088 and a net cash gain of $3,012 after a refund and reward. Zig closed identically after reloading a tick beforehand.

The weather check sampled 128 seeds over a year. In wet months Godot produced 167 showers, 114 storms, 38 severe events and 1,798 cloudy samples. Zig produced 189, 110, 34 and 1,821. Dry months yielded 89, 85, 0 and 1,310 versus 63, 78, 0 and 1,245. The probes checked seasonal notices and matching growth at five calendar dates. The Zig severe fixture resumed from warning, impact and recovery saves and finished all six fence repairs once. Ordinary showers now appear in history without an alert.

The reference sampled 2,368 people across fourteen group layouts. Zig verified names, speech and appearance and repeated the check through leader changes and saves. At 960×600 the inspector now keeps the medical countdown, needs and rating components clear of the sidebar and either map size. All four tastes received an exit verdict and a kill reaction. A thirteen-sample animal sighting sequence caught a false pleasant sighting when the last nuisance left.

## Choices made

The current game retains normal park borrowing. The scored exercises have separate restrictions. Visitor, sale and bus data extend the older records conditionally. The tests exercise the preceding record layouts and an old save without the extra parts. Six observed bus waits were 20, 60, 100, 40, 67.5 and 112.5 seconds. The observed lap was 45 seconds in both games.

## Workarounds

Godot and Zig use independent random draws and island generators. The scripted reference probe checks controlled inputs, including eight demographic samples of 4,096 parties each. The real Godot family trace uses the original Showcase. The paid park replay checks restart identity in Zig. The two family visits give examples of the same activities, with different queues, accommodation and departure times. Reported agreement for an individual price does not imply matching randomly drawn itineraries.

## Tests

Run from the repository root. `REF` is the imported 0.3.1 checkout with its native extension. The profile and user directories below are temporary.

```sh
OUT=$(mktemp -d)
export PARK_PROFILE="$OUT/profile"
mkdir -p "$OUT"/{data,config,cache}
python3 tools/comparison/reference.py "$REF" --probe tools/comparison/open_operate.gd \
    --marker 'OPEN OPERATE PROBE PASS' >"$OUT/reference.log"
python3 tools/comparison/reference.py "$REF" --probe tools/comparison/open_operate_exhibits.gd \
    --marker 'EXHIBIT ROUTE PASS' --timeout 40 -- --brushtest --cells=128 --speed=0 --nodraw
python3 tools/comparison/reference.py "$REF" --probe tools/comparison/open_operate_year.gd \
    --marker 'YEAR ROUTE PASS' --timeout 40 -- --brushtest --cells=128 --speed=0 --nodraw
python3 tools/comparison/reference.py "$REF" --probe tools/comparison/open_operate_visitors.gd \
    --marker 'VISITOR ROUTE PASS' --timeout 40 -- --brushtest --cells=128 --speed=0 --nodraw
XDG_DATA_HOME="$OUT/data" XDG_CONFIG_HOME="$OUT/config" XDG_CACHE_HOME="$OUT/cache" \
    godot --headless --fixed-fps 60 --path "$REF" -- --showcase --deterministic --nodraw \
    --guesttrace=2896,2897,2898 >"$OUT/romano.log"
zig build-exe -j3 -ODebug --dep content --dep park -Mroot=src/main.zig \
    -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -femit-bin="$OUT/park"
python3 tools/comparison/open_operate.py "$OUT/park" --godot-log "$OUT/reference.log" \
    --guest-trace "$OUT/romano.log" --trace
zig test -j3 --test-filter 'game.visitors.' --test-filter 'game.economy.' \
    --test-filter 'game.vehicles.bus' --test-filter open-operate --test-filter 'guests.' \
    --test-filter safari --test-filter balloon --test-filter litter --test-filter storm \
    --dep content --dep park --dep sdl src/ui/clay/layout.c -Mroot=src/unit.zig \
    -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -Msdl=src/web/sdl.zig
export PARK_EXE="$OUT/park"
for suite in economy park visitors operations year
do
    "tests/$suite.sh"
done
```

For the crowd comparison, the source files stay in the repository while a temporary module root gives the probe access to the same simulation.

```sh
ln -s "$PWD/src" "$OUT/src"
cp tools/comparison/open_operate_crowd.zig "$OUT/crowd.zig"
zig build-exe -j3 -ODebug --dep content --dep park -Mroot="$OUT/crowd.zig" \
    -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -femit-bin="$OUT/crowd"
"$OUT/park" new 12345 128 --mode sandbox --save "$OUT/start"
cp data/examples/operations.json "$OUT/staffed.json"
python3 -c 'import json
plan = json.load(open("data/examples/operations.json"))
print(json.dumps([r for r in plan if r["action"].get("build", {}).get("type") != "cleaning_hut"]))' >"$OUT/no-hut.json"
for version in staffed no-hut
do
    "$OUT/park" commands "$OUT/start" "$OUT/$version.json" 1100 --threads 1 --save "$OUT/$version"
    "$OUT/crowd" "$OUT/$version" "$OUT/$version.park" 105
    "$OUT/park" verify "$OUT/$version.park"
done
```

For the history hovers, continue the staffed park to the desk as described in [Research, advisers and story](research-story.md). The day-nine copy also stages the guest conversation.

```sh
cat >"$OUT/prices.json" <<'JSON'
[
 {"tick":14400,"action":{"price":{"key":"food_stand","value":60}}},
 {"tick":14402,"action":{"price":{"key":"entrance","value":280}}},
 {"tick":36000,"action":{"price":{"key":"entrance","value":315}}}
]
JSON
"$OUT/park" commands "$OUT/history.park" "$OUT/prices.json" 43210 --threads 1 --save "$OUT/books.park"
"$OUT/park" verify "$OUT/books.park"
python3 tools/comparison/probe.py tools/comparison/open_operate_books.zig "$OUT/readbooks" -O Debug
"$OUT/readbooks" "$OUT/books.park" 6
```

## Left

The partial rows list the outstanding variations, including paired indoor movement, exact party routes and live hover checks. Extra testing can reuse the receipt trace, fixture helpers and recorded comparison conditions.
