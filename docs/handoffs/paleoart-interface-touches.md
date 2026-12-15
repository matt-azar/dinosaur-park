# Fast-forward icons and title menu (codex-23)
Status: done

## Done
- 32faadb claimed the HUD icons, title screen and art notes.
- 550ad9b recorded the baseline and budget. Inspected the masks and button theme. Both speed symbols use open strokes throughout. Continue and Showcase park have their own description labels in dark ink in the original theme.
- 763f449 closed and filled each fast-forward triangle in the existing SVG masks. Gave the title entries a local PlateAction theme and lightened their descriptions. Updated the art guide.

## Measured

Compare before and after on dellpc in `~/.cache/dinopark-agents/shots/codex-23/`. The title scales to the window. Only the HUD follows the four interface sizes.

With the Codex XDG folders in assignments, set `D=~/.cache/dinopark-agents/shots/codex-23`. Run `flock ~/.cache/dinopark-agents/suite.lock bash "$D/check" before` at 550ad9b, repeat with `after` on the revision and run `bash "$D/sheets"`. The capture script uses its own XDG data, pick_gpu and the GPU lock. All pictures were 932 × 1005 on the GTX 1660 Ti.
- `speed.png` pairs originals on the left with revisions on the right at 85%, 100%, 115% and 130%, with 2× selected. The last row selects 4× at 100%. Even at Small, the tips and the next triangle stay separate.
- `title.png` follows the same four settings. The menu stays the same size as expected. Showcase park's description fits in two lines. The hover on Quit shows the ochre rule. The isolated folder had no Continue save.
- Medium `--showcase --crowd=1000 --framecost=1000`, uncapped, one run per revision. COST ui stayed at 0.80 ms including HUD at 0.53 ms. Mean frame 8.19 → 8.31 ms, median 7.52 → 7.48 ms.
- Medium `--rendercount --rcquick` with HUD, fixed 60. Draws and reported triangles matched across all six shots. In shot order, draws were 286, 362, 367, 414, 327 and 284. Triangles in thousands were 959, 1893, 1776, 1563, 918 and 1324.

## Choices made
- Budget zero extra draws, triangles or per-frame work. Keep the cached 18 px masks and the title's existing buttons.
- Keep the dock arrows open and change only the two fast-forward symbols. Limit the green to the top-level title entries. The island picker and Esc menu retain their own styles.
- Chose forest green `#285638` between moss and teal, hover `#356947` with an ochre border and the usual deep teal on press. Paper labels have 6.9 to 1 contrast at rest. Both descriptions use cream plaster. No UiKit change.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.
- Clean `godot --headless --path . --import`. The full TICKS lines from `godot --headless --path . --fixed-fps 60 -- --demo --ticks=600` matched byte for byte (habits=2449229189, money=252300).
- Revised quick tier passed 17/17. `tools/test/run_all.sh -j 4 -k 'titletest|titleweb|menutest|scrolltest'` passed 4/4, including `--hovertest`.

- Rebuilt with `tools/setup.sh` after rebasing over 3b167aa. On 763f449, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 117/117 in 8 min 40 s.

## Left
- Rendercount reported one resource still in use at exit on both revisions.
