# Less interface text and no cut-off labels

Status: open

Matt, 2026-12-24: "Significantly cut down on the amount of text cluttering the UI" and "Fix text that is cutoff in the UI" (his examples: the egg nest popup and the Deinosuchus status "Making waves").

## Done

- `Canvas.bounded` sets a label slightly too long for its slot up to 17% smaller before it uses an ellipsis. Buttons keep one size.
- `animal.hatching` words every nest: "Ready to hatch", "Hatches today", "Hatches in N days".
- The played animal's plate leaves room for its longest status (`animal_play.View.longest`).
- The office computer draws the same Dinosaurs, Paleontology and Engineering windows as the park. The older copies are deleted.
- item-280: the office computer opens the park's Guests, Finances, Staff, building, fence and Park & Tickets windows too, and its own copies are deleted (Matt, 2026-12-24: "yes to both"). `inspection.placement` places every inspector. Hover hints on the computer show in full, where they were cut at 128 bytes.
- What only the old office pages had is in the shared windows: Staff tabs, all-time totals, the two other day charts, the money after tonight's bills, and Demolish.
- Explanations, repeated lines and routine notices are removed or moved into "i" hints. Building descriptions and mission briefings are in the hint.
- `advice.routine` keeps calls answered and jobs done out of the notification list. They are still in the log.

## Measured

Words drawn in the 47 recorded interface views: 3,622 before, 3,235 after, with about 28 of each view's words being the top bar and tool names. Windows that scroll now show more rows in the same space, so the count understates the change. The largest cuts are the mission list (195 to 115), fence inspector (83 to 62), building inspector (81 to 60) and marketing (147 to 116).

## Choices made

- A guest shows three thoughts: the strongest, then complaints, then praise. The star rating page has the rest.
- Advice cards name only "Important" and "Urgent". The stripe color shows the others.
- Finished objectives no longer show their reward.
- Finances no longer changes ticket prices from the keyboard: Park & Tickets does that and shows the price. The office pages' map links went, since the minimap's list has them, and so did the Previous and Next party buttons, whose keys still work.
- Ticket, amenity price and loan text is left to item-278, the loading screen to item-277.

## Tests

- `tests/unit.py "text fits"` opens every view, building, animal and player state at three sizes and fails on any cut label. "management windows" opens each window and Staff page in the park and at the desk, and every building at the desk.
- `zig build test-uidiff`: the changed rows are in `accepted.tsv` under item-276.

`tests/run_all.sh -q` passed on 1797e87a and, with item-280, on 8f2fb5ae. The desk windows, nest window and changed park windows were checked in raster shots. The played Deinosuchus was seen in `tools/film.sh` with no status showing. Its status words are covered by the fit test only. Not checked on Windows or Mac.

## Left

- Matt's look at the result.
