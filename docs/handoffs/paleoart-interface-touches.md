# Fast-forward icons and title menu (codex-23)
Status: open

## Done

- 32faadb claimed the HUD icons, title screen and art notes.
- Inspected the masks and button theme. Both speed symbols use open strokes throughout. Continue and Showcase park have their own description labels in dark ink.

## Measured

Compare before and after on dellpc in `~/.cache/dinopark-agents/shots/codex-23/`. The title scales to the window. Only the HUD follows the four interface sizes.

## Choices made

- Budget zero extra draws, triangles or per-frame work. Keep the cached 18 px masks and the title's existing buttons.
- Keep the dock arrows open and change only the two fast-forward symbols. Limit the green to the top-level title entries. The island picker and Esc menu retain their own styles.

## Tests

- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.

## Left

- Compare pictures, framecost, rendercount and TICKS. Run import, quick, menu, hover and full tests on the changes.
