# Bring the Zig interface to 0.3.1 (item-157)

Status: open

Fix the interface discrepancies that [item-153](ui-diff.md) cataloged in `tests/fixtures/uidiff/known.tsv` so the shared Zig interface matches the frozen Godot `0.3.1` reference (`0ac406c5`, tag `v0.3.1`) in every frontend.

## Direction

- 2026-12-18, Matt: revert all `0.4.0` interface deviations to `0.3.1`. That includes tabbed Finances, the dark-green Esc menu frame, sentence-case headers, reworded menu and help text, inspector and alert placement and the larger 11 px text cap. Features that `0.3.1` lacks stay (guest list filter and rating breakdown, rating trend graph, terrain shapes and price strip and similar).
- 2026-12-18, Matt: edit `src/ui/` alongside item-142 and coordinate through the shared records. The claim tool rejects overlapping paths, so item-157 claims only the fixtures and this handoff. Edits in `src/ui/` stay limited to look, layout and wording. They do not change behavior item-142 is restoring. Item-142 should rebase over these commits and preserve them. Conflicts are resolved by keeping both edits.

## Done

Nothing yet.

## Measured

Start: `zig build test-uidiff` → `38 views: diff=0 known=13282 accepted=80 fixed=0 stale=0 unstable=67` at `e1be5000`.

## Choices made

## Workarounds

## Tests

## Left

Everything above.
