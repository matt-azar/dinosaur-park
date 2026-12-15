# Less intrusive UI panes

Status: done (the look awaits Matt's verdict in the thread "Make the UI panes less intrusive")

Matt, 2026-12-15: "The UI panes in general feel too intrusive", then "rounded corners for the panes would be nice". The lasting notes are in `docs/concepts/advisers-ui.md`, "Less intrusive panes"; this file only says what is left.

## Done
- The dock is a strip of icons; windows open beside it from a fixed top edge and are only as tall as what they hold; panels are slightly see-through with rounded corners; closed advice cards are as wide as their title; the map's header shows only while pointed at; F1 (`hide_ui`) hides the whole interface (b9b7545).
- Matt: "Make the new side dock expandable to the full words dock": a plain arrow at the top of the dock shows or hides the names, saved as `Settings.dock_labels`, also in the Interface tab (11bbde0; then the fix for the dock not shrinking back and the arrow moved to the top, unboxed).

## Measured
Share of a 1600 x 900 picture of the showcase that differs from the `--nohud` picture: at rest 17.9% to 14.7%, Goals window 33.2% to 28.2%, Paleontology window and inspector 38.2% to 33.0%.

## Choices made (not confirmed by Matt)
0.92 paper, 8 px corner radius, the dock starting as icons only, the window's top at 64 px, F1.

## Tests
`tools/test/run_all.sh -k 'scrolltest|keytest|menutest|managertest|maptest|icontest|achievetest|paleo|measuretest'`, the quick tier, and the full suite (117 of 117, 6 min 14 s on 4 cores).

## Left
- `docs/art-direction.md` ("The interface: museum plates", Panels) should say rounded 8 px corners and 92% paper; that file was claimed by Codex (codex-13) at the time, so it was not touched.
- Not done, offered to Matt: the build flyout is the biggest pane while building (two rows of 60 px pictures and a long hint line, about a third of the screen with the dock and map); windows are still 560 px wide.
