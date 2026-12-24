# Less interface text and no cut-off labels

Status: open

Matt, 2026-12-24: "Significantly cut down on the amount of text cluttering the UI" and "Fix text that is cutoff in the UI" (his examples: the egg nest popup and the Deinosuchus status "Making waves").

## Done

- `Canvas.bounded` sets a label slightly too long for its slot up to 17% smaller before it uses an ellipsis. Buttons keep one size.
- `animal.hatching` words every nest: "Ready to hatch", "Hatches today", "Hatches in N days".
- The played animal's plate leaves room for its longest status (`animal_play.View.longest`).
- The office computer draws the same Dinosaurs, Paleontology and Engineering windows as the park. The older copies are deleted.
- Explanations, repeated lines and routine notices are removed or moved into "i" hints. Building descriptions and mission briefings are in the hint.
- `advice.routine` keeps calls answered and jobs done out of the notification list. They are still in the log.

## Measured

Words drawn in the 47 recorded interface views: 3,622 before, 3,235 after, with about 28 of each view's words being the top bar and tool names. Windows that scroll now show more rows in the same space, so the count understates the change. The largest cuts are the mission list (195 to 115), fence inspector (83 to 62), building inspector (81 to 60) and marketing (147 to 116).

## Choices made

- A guest shows three thoughts: the strongest, then complaints, then praise. The star rating page has the rest.
- Advice cards name only "Important" and "Urgent". The stripe color shows the others.
- Finished objectives no longer show their reward.
- Ticket, amenity price and loan text is left to item-278, the loading screen to item-277.

## Tests

- `tests/unit.py "text fits"` opens every view, building, animal and player state at three sizes and fails on any cut label. "Plush ..." is exempt until item-278 widens the price list.
- `zig build test-uidiff`: the changed rows are in `accepted.tsv` under item-276.

`tests/run_all.sh -q` passed on 1797e87a. The desk windows, nest window and changed park windows were checked in raster shots. The played Deinosuchus was seen in `tools/film.sh` with no status showing. Its status words are covered by the fit test only. Not checked on Windows or Mac.

## Left

- Matt's look at the result.
- The office computer still has its own Guests, Finances, Staff and building pages. Merging them with the park windows would remove the last duplicates.

Note from item-277: the Facts button landed small edits in files item-280 claims. `ui.dev.facts` is cleared in `view.zig` where a window opens, `Canvas.titleWidth` is new in `hud.zig`, and `ui_fit_test.zig` and `accepted.tsv` have rows for the button and the sheets. Keep them when merging.
