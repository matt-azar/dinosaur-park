# Save and return comparison

The [34 case records](../../../tests/fixtures/comparison/save-return.psv) compare the original 0.3.1 game at `0ac406c5` with the standalone engine on item-142. Ten cases needed fixes, 20 matched and four differences were deliberate. The main route used disposable park files, fresh browser storage and the production save readers.

## Two parks and a restart

1. In the original engine, save a demo named Fern Bay at $123,456. Start another at $234,567 and choose the same name with different case. Keep both. The second manual save and its quick save identify fern bay 2 with five dinosaurs. End the day. Expenses leave $216,777. Continue returns to this second park on day 2.
2. Export the autosave and import it as another park. The list contains both manual saves, the quick save, the autosave and fern bay 2 2. Make the newest disposable quick save unreadable by giving it a future version. On the next real scene load, Continue recovers the autosave and the same $216,777, day and park.
3. The Zig test `save parity two parks from first Save As through Continue, export, import and damage recovery` starts seeded parks 1202 and 1743 just before the day boundary. It uses the same opening balances. Cross midnight at 4× in the unnamed first park. Then name it, press F5 and leave. In the second park, cancel an overwrite and try the stale confirmation before requesting a numbered copy. Press F5 before midnight, run past midnight and quit through the menu. All eight manual, quick, automatic and last-visit files remain. The second quick save is from day 1. The autosave and last visit are from day 2.
4. Destroy the native scene and map between launches. Continue, export the current visit and reimport. The ninth row gets its own park ID. Change only the final byte of that disposable import. A subsequent Continue reports the earlier generation and restores park 1743, its selected manual file, cash, population, tick, summary and complete simulation digest. A direct read of the damaged file still fails.

The fixtures have different populations and daily expenses. The tests compare each game to its own uninterrupted state. The original game shares quick and automatic slots. Zig keeps recovery entries for each park. Save As also lets the player explicitly replace another manual park.

## What changed

- Continue previously advertised a damaged generation and opened a different park. It now checks saved data in recency order. The 15-entry test counted one payload read for a healthy newest file and two for a damaged newest file. Metadata browsing requires no simulation load.
- Manual names retain case, spacing and punctuation. The export name alone uses a safe stem. An imported file must have the portable save extension, and the delete prompt explains what happens to the backup. A failed exit write leaves the intact current and backup files available.
- A reserve card used the park accounting day. At tick 7200, a reserve is still on day 1. Dawn and autosaves now agree with the card at ticks 10800 and 21600. Conversion of a day 4 reserve at 04:00 previously landed on tick 28799 in daylight. It now produces tick 42300, night, and a day 4 card.
- The title handles seed editing, progress messages, and an unavailable model pack. At 1280×720, a direct launch from fern-bay.save returned to the title twice with a populated Continue row and no residual HUD. The island picker survived resizing to 930×547 and back. Two clicks on each of the ten tabs left both rows in place. The packaged credits reader opened all 12 sections, scrolled the Apache text across a resize and copied the 553-byte first section with the Riff music credit.
- On desktop and in Chromium, ordinary Showcase and Shift-click Staffed both allowed F5 and left the distributed files intact. The browser writes recorded 215 guests and 30 dinosaurs in Showcase, 11 guests and seven dinosaurs in Staffed. The browser showed why 512 and 768 m were disabled and rejected a large save at the import boundary.

## Persistence in motion

`save_snapshot.zig` starts the staffed park and assigns a repair. It moves a released Allosaurus into a public area, leaves a 12.5 kg goat carcass, changes the entrance price to 360, asks Dave about tickets, marks his advice read and starts the owner walking. It compares running through the next day with starting again from a saved copy in a fresh native world.

| Tick | Result on both runs | SHA-256 prefix |
| --- | --- | --- |
| 1441 | $97,900, repair vehicle 7, deadline 8300, owner Z 39.36667, carcass age 20 s | `0c47e949d51f` |
| 1442 | Same assignment, owner Z 39.73333, hunger 0.100222, thirst 0.100267 and carcass age 20.06667 s | `1056860d3bce` |
| 8641 | Day 2, $30,252, four repairs, no orders left, one loose carnivore headline | `9cfb331906fe` |

The original SAVEDROPTEST checked the carcass, duplicate escape reports, remembered advice, owner needs and the first walk after loading. The staff and physiology comparison above goes one full day further in Zig. The separate profile test keeps a headquarters medal dated day 20800 and a Cull record of 1210 through loading an earlier park, starting a sandbox and opening a different park. A fresh profile has neither.

## Reproduction

Run from the standalone checkout. Use a separate imported 0.3.1 checkout for `ref`, an empty scratch folder for `out` and a trusted unpacked web build with both example parks for `site`. See [testing flags](../../testing-flags.md) for desktop setup. The reference helper copies scripts into its own test environment.

```sh
export PARK_PROFILE="$out/profile"
mkdir -p "$PARK_PROFILE"
zig build -j3
zig build importer -j3
zig build test -j3 --summary all
python3 tools/comparison/save_route.py "$ref" --park zig-out/bin/park \
  --helper zig-out/bin/import-park --web "$site" --shots "$out/browser"
python3 tools/comparison/probe.py tools/comparison/save_snapshot.zig "$out/snapshot" -O ReleaseSafe
"$out/snapshot"
for host in '' '--asweb'
do
  python3 tools/comparison/reference.py "$ref" --title --probe tools/comparison/save_title.gd \
    --method _test --marker 'LOBBY PROBE PASS' -- --title --titletest $host
done
for mode in --demo --reserve --exercise=turnaround --mission=cull --devedit=exercise:turnaround --devedit=mission:cull
do
  python3 tools/comparison/reference.py "$ref" --probe tools/comparison/save_modes.gd \
    --method _slot_test --marker 'MODE PROBE PASS' -- --slottest --cells=128 "$mode"
done
```

For desktop pictures, run the viewer with `--title-test` in an empty profile. Use a separate interactive launch with `--title --size 1280x720 --quality high`. Shift-click Showcase or use `--inputbot=0.7:to=280,340;0.9:Shift+;1.1:lmb;1.4:Shift-;2.5:mark;3.2:F5;4:mark;5:quit` as **one quoted argument**. Remove both Shift events for normal Showcase. Run each with an empty profile because Continue adds a row. Use `--models none` to cover the fallback.

The optional browser step uses Chromium in an isolated profile. It downloads 659,895 bytes twice, checks the original hash, drops a duplicate, rejects a renamed text file and an oversized park, clears only the temporary origin, then tests a clean import and offline Continue. The sample quick save reached tick 3323 from 3320. The exact tick can vary with frame delivery.

The offline converter reads copies of the v2 and v10 reference fixtures. It advances neither one. Expected results are tick 18160 with the grown 5×6 entrance, 23 buildings and five dinosaurs, and tick 92147 with 161 buildings, 30 dinosaurs and 25 livestock. Concurrent conversions named Fern Bay both survive, in either order. This interchange resets visitors, staff, financial history, animal routines and survival equipment. Use a native portable save to move a running visit intact.
