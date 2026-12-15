# Close foliage in walk mode (codex-30)
Status: done

## Done

- 415cdc4 claimed the near-tree shaders and art note.
- 75c6893 shared the leaf cutout between merged trees and individual meshes, including giants and chunks waiting to merge. Left the distant tree atlas, simulation, camera and movement alone.

## Measured

Budget of zero new draws, triangles, texture samples or CPU work per tree. Godot 4.7 on dellpc, GTX 1660 Ti, isolated XDG folders and GPU lock. Files in `~/.cache/dinopark-agents/shots/codex-30/`, 0 Low and 1 Medium.

- `walk0.jpg` and `walk1.jpg` show before above after. From left, run to the obstructed view, stand inside the same leaves, look back over the owner's shoulder farther along the clearing, run under the fruiting branch and stand behind wood. `wide0.jpg` and `wide1.jpg` show the five showcase views at opening and golden hour, before in the first two rows and after in the last two.
- For the walk shots use `./play --fixed-fps 60 -- --reserve --stock --preset=1 --walk=first --cam=128,33,3.141593,0.85,48 --frames=65 '--inputbot=0.4:W+;0.667:W-' --screenshot=PATH`. For the second use z cell 34 without input. Third person uses `--walk=third` at 36, 53 and 54, with `--frames=75 '--inputbot=0.4:W+;0.867:W-'` only at 53 for the approach.

- Both presets now show the clearing and forked trunk in the first two columns and the owner under the fruiting branch in the fourth. The distant canopy looks unchanged.
- Fixed 60 Hz, vsync off, suite and GPU locks, `--showcase --crowd=1000 --framecost=1000` mean / median ms before to after. Low 8.90 / 7.91 to 9.25 / 8.27, Medium 9.80 / 8.94 to 10.00 / 9.00. COST drawing Low 0.09 both, Medium 0.27 to 0.28. One sample each, insufficient to attribute small differences. Headless 1200-frame means Low 5.47 to 5.65, Medium 6.25 to 6.02.
- Fixed 60 Hz `--rendercount --nohud --rckinds=trees,nothing` held all six draw totals on each preset. Low walk 108 draws and 595,497 triangles both. Medium walk 208 draws and 1,320,410 to 1,318,840 triangles, trees unchanged at 28 draws and 276,416 triangles across near, merged and far. Whole-scene triangle deltas ranged from −2,406 to +2,486 on Medium and zero on Low. No geometry edits.
- `--reserve --stock --ticks=600` at fixed 60 Hz, repeated with `--deterministic`. Complete TICKS lines matched before and after for each preset in both runs.

## Choices made

- Use the existing green test for browsable foliage, before any seasonal discoloration. Keep bark, fruit and non-green portions solid. Apply by distance from the lens for any perspective that reaches inside foliage. No mode flags or new materials.
- Use a fixed screen pattern (interleaved gradient noise) for the one-meter transition so overlapping leaves open the same gaps. The depth cutout still works without sorting transparent surfaces. Fade by squared distance in view space, so the sun's view is independent of the player's.
- Clear through 2.25 m and restore full cover at 3.25 m. The first trial cleared through 1.25 m and restored at 2.25 m. That fixed the first-person view but still hid the owner's head on the approach near z 110. See `tune.jpg` in order from original to short fade to final.

## Tests

- Baseline quick tier passed 17/17. After changes, clean `godot --headless --path . --import`, `tools/test/run_all.sh -q -j 4` passed 17/17 and `tools/test/run_all.sh -j 4 -k 'treetest|walktest|scenerytest'` passed 3/3.
- At 75c6893, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 119/119 in 8 min 44 s.

## Left

- Rendercount wrote all six shots but reported one resource still in use on exit before and after on both presets.

- A solid trunk can still block the camera at cell (128, 54). Moving the camera or the player around it is outside this change. Olive or gray leaves the browsing test misses can also remain visible.
- Before edits, the stocked reserve at 600 ticks differed between presets even with `--deterministic`. For coordinator review, compare `before/locked0.log` and `before/locked1.log`. The Low habits value was 2107766005 and Medium 2752150877. No investigation of simulation changes in this task.
