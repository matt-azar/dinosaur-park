# Every key in every player state against 0.3.1 (item-150)

Status: open

Matt (2026-12-18): basic control regressions, like Tab in a vehicle refusing to
go back to the park view, kept slipping past the parity work. This item
presses every key in every player state in Godot 0.3.1 and in the engine and
compares. Every difference is a bug unless Matt approved it. How the check
works and how to record again: [tools/inputdiff/README.md](../../tools/inputdiff/README.md).

## Why the parity ledger missed these

`docs/engine-parity.md` and `tools/comparison/` were built by reading code and
docs into a list of features, then pairing logs case by case. A key that
reaches the wrong handler is not a missing feature, so it never shows up in a
list, and the hand-paired cases only cover what someone thought to stage
(camera-switch says Tab from a flying helicopter "was not in that viewer
pass"). This check enumerates states x keys mechanically and needs no one to
think of the case.

## Done

- Recorder, runner and engine test (`tools/inputdiff/`,
  `tests/fixtures/inputdiff/`, `src/integration/input_diff_test.zig`,
  `zig build test-inputdiff`). Park mode: 23 states x 59 keys = 1,380 cases,
  recorded twice. It runs in `zig build test`. States include a jeep moving on
  the road and riding the tour jeep out on its track (both match 0.3.1).
- Tab from a vehicle or a flying helicopter: already fixed on dev by item-142
  (b06c1ed5, 18:36 UTC). The diff confirms both.
- Batch 1 fixes: speed (1-3), minimap (M) and Dave's window (N) work at the
  wheel and in the helicopter as in 0.3.1 (`Scene.bound`). Crouch and prone do
  nothing in a room, as in 0.3.1 (`walk.zig` press).
- 211 differences at the start, 0 unexplained now: 97 lines in `known.tsv`
  (bugs), 44 in `accepted.tsv`: the item-109 shortcuts and the three behaviors
  Matt kept on 2026-12-18 (Esc closes a window first, no keys behind the Esc
  menu, hints where 0.3.1 was silent), logged in `docs/engine-changes.md`.

- M6 (2026-12-19): `tests/fixtures/inputdiff/godot-0.3.1.tsv` holds 3,000
  rows (50 states x 59 keys + SETUP, recorded twice against `0ac406c5`,
  0 UNSTABLE, 0 FAILED; 22778c4b, by Gemini). 8545b28d replays every row:
  the states are entered in `src/integration/inputdiff_states.zig`, shared
  by the engine test and the Godot host's `--inputdiff` gate (G2a), so the
  two tables match line for line. All 50 SETUP lines match 0.3.1 exactly.
  - Park adds `desk` (in the headquarters office and seated at the computer,
    as the host's `enterRoom(sit_office)`) and `deck` (on a viewing
    platform with `deck_dist = way.total`, the top of the stairs).
  - `reserve` (9): a new empty reserve, seed 12345, 128 cells.
  - `survival` (7): a survival island. The owner puts up a `camp_cabin`
    (0.3.1's hut) and a fire 12 cells inland of the landing, then stands
    beside the lit fire with 14 wood, 3 raw and 2 cooked meat, the axe and
    0.3.1's needs (hunger 0.38, thirst 0.22, health 0.92, energy 0.64). The
    pack starts at `wood_max` (40) to build: 0.3.1's 60 is refused on reload
    (`OverloadedPack`).
  - `mission.summit` (6) and `mission.rex` (3, view `animal`): begun from
    the briefing, as Begin does.
  - 181 new differences logged in `known.tsv` (57 start "Ask Matt").

## Measured (2026-12-19, 8545b28d)

`zig build test-inputdiff`: `INPUTDIFF 3000 cases, 0 unexplained differences,
91 wording differences`. New `known.tsv` lines by mode: park 6 (desk 4, deck
2), reserve 61, survival 51, mission.summit 54, mission.rex 9. The original
1,380 park rows still give 0 unexplained. `known.tsv` now has 278 lines,
`accepted.tsv` is unchanged (44).

G2a: the host's `--inputdiff` run wrote 3,000 lines, identical to
`.zig-cache/inputdiff/zig.tsv` (`diff` empty), run headless with a 256 MB
stack. With the default 8 MB stack (`ulimit -s 8192`, the cloud container)
the host overflows the stack in `Simulation.init` under
`inputdiff.begin` before any case runs. That happens on the commit before
8545b28d too, so `tests/godot_host.sh --g2a-only` fails there until the
host gives the inputdiff world a bigger stack or keeps the simulation off
the stack (not changed here: `src/godot.zig` is not in this item).

## Left

1. Windows and build tools, now item-151 (96 `known.tsv` lines). In
   0.3.1 a dock window (Finances, Staff, Dinosaurs, Paleontology, Manager)
   stayed open while a tool key picked a tool, and opening a window kept the
   tool. The engine treats them as exclusive (`overviewMode` closes both), and
   Finances, Staff and the inspector send every key to the legacy `Scene.key`
   layer, where F, G and J switch windows. Fix: let windows and the editor
   coexist, route tool keys, Tab, F1 and N past those windows.
2. Quick save behind the Esc menu (1 line): 0.3.1 ignored F5 and F9 there. The
   save round trip test presses F5 with the menu open, so change both.
3. Reserve, camp and missions (181 `known.tsv` lines, 8545b28d). Ranked by
   how much play they break:
   1. Pack open swallows keys (40 lines, every mode with a pack): 1-5, Q
      and B close the pack, and C, Z, V, F1, F3, M and Tab do nothing. In
      0.3.1 the pack stayed open and the keys still worked. In the summit
      B also shows the raw error `MissionRestricted`.
   2. Survival keys missing (38): L never lights the torch (17), T never
      drinks from the canteen (16), X never eats cooked meat (5).
   3. The camp fire (5): F beside a lit fire neither adds wood nor cooks.
   4. Sleep (8): B in the open lies down but there is no rest view and the
      speed stays 1 (prone: nothing). In the summit B is silent where 0.3.1
      said "Not tired enough to sleep."
   5. Missions (10): M does not toggle the minimap, Tab is silent where 0.3.1
      said "No park view in a mission. Reach the flag."
   6. The Reserve window (12): tool keys, I and Y close it (item-151, as the
      park's windows).
   7. Desk and deck (5): F1, F3 and V do nothing at the desk. F steps off a
      deck and E there says "Stand beside a vehicle".
   8. Speed 2 and 3 do nothing inside the camp cabin (2).
   9. F5 behind the Esc menu (4): quick save in the reserve and camp (as
      item 2), "Mission runs restart from the beginning." in missions.
   10. Ask Matt (57): approved park changes reaching the new modes. Keys
       behind the Esc menu in the reserve, camp and summit (24), hints where
       0.3.1 was silent (F, R, and the animal's F, T and X: 27), Esc closing
       the pack, the Reserve window and the desk first (5), Next animal (Y)
       in the reserve view (1). Each needs Matt's yes before it can move to
       `accepted.tsv` with an `engine-changes.md` line, or a fix.
   Still not recorded: the bus and balloon (not stageable in either park),
   conversations and the inspector.
4. Mouse buttons and held keys (camera, movement) are not compared yet.
5. Simulation comparisons (money, guests, animals over game-days) come next,
   same pattern: a 0.3.1 recorder writing a fixture and an engine test reading
   it, comparing ranges.

## Choices made (unconfirmed by Matt)

- A message counts by whether one was shown. Wording is reported, not failed.
- Spending counts only 0.3.1's Construction ledger. Staff jobs bill on the
  park's clock.
- The engine test lives in `src/integration/` because item-142 claims
  `src/tests/`.

## Tests

`zig build test-inputdiff` (about 3 minutes for 3,000 cases), `tests/run_all.sh -q`,
`tests/godot_host.sh --g2a-only` (G2a, see Measured for the stack size).
