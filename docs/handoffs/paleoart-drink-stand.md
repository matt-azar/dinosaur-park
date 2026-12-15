# Drinks Stand sightlines (codex-24)
Status: done

## Done
- 41fe97e claimed the stand, counter position and art notes.
- 03c7557 measured the striped awning and the counter. The front edge drops to about 1.5 m at almost 1 m from the employee, below the owner's 1.65 m eye.

- 9d1c6d5 repacked the existing mesh, brought the figure toward the sill, rebaked the menu picture and documented the sightline.

## Measured
- On dellpc, GTX 1660 Ti, Medium showcase with 1,000 guests, uncapped `--framecost=1000` gave 8.11 ms mean and 7.40 ms median. World 0.28 ms. `--rendercount --rcquick` found nine stands with one surface and 4,200 triangles each. Distant mesh has 1,396 triangles.
- Logs and camera recipes in `~/.cache/dinopark-agents/shots/codex-24/`.

The same runs after the refit gave 8.05 ms mean, 7.34 ms median and 0.28 ms world. Max frame went from 22.8 to 26.7 ms. One sample per version. Draw counts across overview, exhibit, sweep, low, horizon and walk went from 286/362/367/414/327/284 to 285/362/367/414/327/284. Triangles in thousands went from 959/1893/1776/1561/877/1324 to 959/1893/1776/1563/880/1325. The nine stands still report one surface each and 38k triangles total. The UVs, both index lists and every vertex up to 0.8 m match exactly.

Set `D=~/.cache/dinopark-agents/shots/codex-24`, use the isolated XDG folders in assignments, then `source tools/desktop/pick_gpu.sh`, `pick_gpu` and `flock ~/.cache/dinopark-agents/suite.lock bash "$D/check" after` (use `before` at 03c7557). Run `bash "$D/sheets"` for `sheet0.jpg` (Low) and `sheet1.jpg` (Medium). Paired crops of the demo building row at (200,145) show the employee's face clear at 2 m and the upper body under the stripes at 8 and 14 m. At 30 and 70 m the person is still visible, with little detail left at 70 m.

## Choices made
- Budget zero added frame work, draws or triangles. Refit the existing canopy and preserve both index lists, the counter and the path.
- Check the default 48° strategy pitch from 8, 14, 30 and 70 m and the path from a standing eye on Low and Medium.

- Raise the roof by 47 cm and fold the awning back to a 2.32 m clearance. In the original mesh, for each vertex take `r = max(z - 0.61, 0)` above 1.3 m and zero elsewhere. Add `0.47 * clamp((y - 0.8) / 0.65, 0, 1) + 0.74 * r` to y and subtract `0.58 * r` from z. Transform normals by the inverse transpose. To rebuild from the original in the cache, `export D`, run `godot --headless --path . -s "$D/fit.gd"`, then `godot --headless --path . -s tools/environment/pack.gd -- "$D/drinks_stand.json"`. Bake with `--demo --bakeicons --only=drinks_stand` under the GPU lock.
- Bring the rendered seller 25 cm forward to clear the edge at oblique angles. Only Building._show_server reads this offset. The stand still takes one cell and the player orders from the same path.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Demo at 600 ticks, habits=2449229189 and money=252300.
- Clean `godot --headless --path . --import`. The full TICKS lines from `godot --headless --path . --fixed-fps 60 -- --demo --ticks=600` matched byte for byte.
- First quick run after the refit stopped with SIGTERM during setup. On retry, `tools/test/run_all.sh -q -j 4` passed 17/17 and `tools/test/run_all.sh -j 4 -k 'interiortest|icontest'` passed 2/2.
- On 9d1c6d5, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 117/117 in 8 min 37 s.

## Left
- Both versions of rendercount report one resource still in use on exit.
