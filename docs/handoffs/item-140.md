# Consistent interface typography

Status: open

## Done

- 30795ff5 gives standard controls one label size across the park, menus and office. HUD labels, report columns, names, headings and editor fields keep their role's size even when space runs short.

## Measured

- On Zig 0.17.1 for Dinosaur Park 0.4.0-beta.1, 142 focused tests passed, including glyph geometry, hover text, editable UTF-8, staff cards, office controls and narrow layouts.
- Checked the HUD and five settings screens through a temporary software rendering of the UI triangles at 900 × 622. The local machine lacks SDL3, so these checks cover layout and glyphs without the live GPU viewer.

## Choices made

- Use an 11-unit capital height for standard button labels. Keep the player's overall interface scaling and separate styles for headings, captions and body text.
- Allocate space for longer labels, split text at words where possible, scroll edits to the caret and show an ellipsis with hover text for longer names.

## Workarounds

- The temporary rendering harness lives outside the checkout. It uses the baked atlas and projects the same triangles as the viewer.

## Tests

- Run the Debug unit tests with the modules in the build graph and filters for UI, menus, controls, labels, buttons, HUD, narrow layouts and the covered medical incidents fixture.
- Check the browser build with `zig build-exe` for `wasm32-wasi` and `-fno-emit-bin`.
- Run `zig fmt --check` on the changed files and `git diff --check`.

## Left

Complete the integrated test run and independent graphics review.
