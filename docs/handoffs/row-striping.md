# Labels linked to their controls

Status: done

Matt (2026-12-20, with a picture of Esc > Graphics): "There needs to be some sort of visual indicator linking the items on the left to the items on the right on menu interfaces without any visual elements."

## Done

- `kit.pair` (`src/ui/management/kit.zig`): the band behind a label-and-control row. Every other row is shaded (ink at 7%, the first row shaded, as `kit.row` does for tables) and the row under the pointer lights up in ochre from edge to edge (18% when the row acts, 11% when it only shows a value). With an action the whole row is a hit target, registered before the control so the control still wins. `kit.pointing` tells whether the pointer is over a box.
- Esc menu and title settings (`src/ui/management/menu.zig`, `Options.band`): every option row, slider row and the Game tab's save line. The bands cover the 8 px gaps so they meet. Clicking anywhere on an option row opens its list, and pointing at the label also lights the list's box. No hover while a list is open.
- Controls tab: every row is striped (counted from the top of each group) and lit. Clicking anywhere on a key row rebinds it. The band stops short of the scroll bar.
- Park & Tickets (`src/ui/management/report_prices.zig`): the three ticket rows.
- Tables (Finances, Staff, Feedback, prices) were already striped through `kit.row`. Inspectors use stacked caption/value chips, not left-right rows, so they are unchanged.

## Pictures

`/mnt/project-files/agent-shots/2026-12-20-row-links/`: before, after, and after with the pointer on the third row, for Graphics, Sound, Controls and Park & Tickets. Made from the uidiff rasters (`.zig-cache/uidiff/want-shots`); the hover pictures came from a temporary build that lit the third row.

## Tests

- `zig build test-uidiff`: the new bands are accepted rows in `tests/fixtures/uidiff/accepted.tsv` (note "row-links"); one known row (title Back missing) went with the shuffle. `diff=0`.
- `zig build test`: one failure in the first full run, then all 1,317 passed when the same test binary ran again (a flaky test, not this change).

## Left

- A new two-column list elsewhere should call `kit.pair` before drawing its row.
