# Drinks Stand sightlines (codex-24)
Status: open

## Done
- 41fe97e claimed the stand, counter position and art notes.
- Measured the striped awning and the counter. The front edge drops to about 1.5 m at almost 1 m from the employee, below the owner's 1.65 m eye.

## Measured
- On dellpc, GTX 1660 Ti, Medium showcase with 1,000 guests, uncapped `--framecost=1000` gave 8.11 ms mean and 7.40 ms median. World 0.28 ms. `--rendercount --rcquick` found nine stands with one surface and 4,200 triangles each. Distant mesh has 1,396 triangles.
- Logs and camera recipes in `~/.cache/dinopark-agents/shots/codex-24/`.

## Choices made
- Budget zero added frame work, draws or triangles. Refit the existing canopy and preserve both index lists, the counter and the path.
- Check the default 48° strategy pitch from 8, 14, 30 and 70 m and the path from a standing eye on Low and Medium.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Demo at 600 ticks, habits=2449229189 and money=252300.

## Left
- Check the refit against the original, bake its menu picture and run the remaining checks.
- Baseline rendercount reports one resource still in use on exit.
