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
  `zig build test-inputdiff`). Park mode: 21 states x 59 keys = 1,260 cases,
  recorded twice. It runs in `zig build test`.
- Tab from a vehicle or a flying helicopter: already fixed on dev by item-142
  (b06c1ed5, 18:36 UTC). The diff confirms both.
- Batch 1 fixes: speed (1-3), minimap (M) and Dave's window (N) work at the
  wheel and in the helicopter as in 0.3.1 (`Scene.bound`). Crouch and prone do
  nothing in a room, as in 0.3.1 (`walk.zig` press).
- 211 differences at the start, 0 unexplained now: 131 lines in `known.tsv`,
  7 approved extras in `accepted.tsv` (item-109 shortcuts).

## Left

1. Windows and build tools (96 `known.tsv` lines, "Windows and tools"). In
   0.3.1 a dock window (Finances, Staff, Dinosaurs, Paleontology, Manager)
   stayed open while a tool key picked a tool, and opening a window kept the
   tool. The engine treats them as exclusive (`overviewMode` closes both), and
   Finances, Staff and the inspector send every key to the legacy `Scene.key`
   layer, where F, G and J switch windows. Fix: let windows and the editor
   coexist, route tool keys, Tab, F1 and N past those windows.
2. Ask Matt (35 lines): Esc with a window open, keys behind the Esc menu, hint
   messages where 0.3.1 stayed silent. Approved ones go to `accepted.tsv` with
   a line in `docs/engine-changes.md`. Rejected ones get fixed.
3. Quick save behind the Esc menu (1 line): 0.3.1 ignored F5 and F9 there. The
   save round trip test presses F5 with the menu open, so change both.
4. More states: riding the bus, a moving vehicle, the balloon, decks, the desk,
   conversations, the inspector. Then reserve, survival and missions as their
   own runs (`RUNS` in `godot.py`), and playing as an animal.
5. Mouse buttons and held keys (camera, movement) are not compared yet.
6. Simulation comparisons (money, guests, animals over game-days) come next,
   same pattern: a 0.3.1 recorder writing a fixture and an engine test reading
   it, comparing ranges.

## Choices made (unconfirmed by Matt)

- A message counts by whether one was shown. Wording is reported, not failed.
- Spending counts only 0.3.1's Construction ledger. Staff jobs bill on the
  park's clock.
- The engine test lives in `src/integration/` because item-142 claims
  `src/tests/`.

## Tests

`zig build test-inputdiff` (2 min), `tests/run_all.sh -q`.
