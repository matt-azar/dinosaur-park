# Old truck at walking distance (codex-34)
Status: done

## Done

- 8b4c0d4 claimed the old truck asset, fitting tool, comparisons and notes. 5e8b24e added the tool scene so it can read the wheel fit with Godot’s autoloads available.
- 36a20f8 fitted four panes, windshield wipers and pressed steel rims to the assembled reserve truck. Rebuild from the original packed shell as described in `tools/environment/README.md`. No game script, animation, seat or driving changes.

## Measured

Budget set before the bake for this one reserve vehicle was 1,500 extra triangles up close, zero additional draws, zero per-frame logic and no change at distance. The shell went from 9,566 to 11,046 triangles on one surface. The packed resource grew from 241,783 to 261,506 bytes. The original positions, UVs, indices, bounds, 2,600 distant triangles and switch threshold matched exactly. Repacking the normals changed their direction by at most 0.008 degrees.

Evidence on dellpc in `~/.cache/dinopark-agents/shots/codex-34/`, Godot 4.7, GTX 1660 Ti, isolated Codex XDG folders and GPU lock. The Low and Medium sheets `truck0.jpg` and `truck1.jpg` pair original on the left with new on the right. Each shows the garage exit from both sides, the front and rear wheels, windshield and side window. Copy the cached `truck34.gd` and `truck34.tscn` into the clone’s ignored `.godot/`. With OUT set to an existing directory, run `./play --disable-vsync --fixed-fps 60 res://.godot/truck34.tscn -- --stock --reserve --ruins=garage,drive --nohud --frames=220 --speed=0 --preset=1`, then repeat at preset 0.

- In that scene the driver uses RenderCount to remove the truck body with its wheels, then the wheel set alone. Compare `clean{0,1}/log` and `after{0,1}/log`. Low stayed at 2 draws, 10,574 to 12,054 triangles. Medium stayed at 3 draws including the sun’s shadow, 20,140 to 23,100 triangles. The animated wheels alone held at 1 draw and 1,008 triangles on both.
- The showcase has no old truck. As a control, `--rendercount --nohud --rckinds=vehicle,nothing` matched every Vehicle row in the six views per preset (`orig{0,1}/count.csv` and `after{0,1}/count.csv`). Wheel subtraction drifted on Low walk and Medium overview and exhibit, including negative counts on overview. Use the settled truck comparison above for the actual cost.
- With the GPU and suite locks, `./play --disable-vsync -- --reserve --stock --ruins=garage,drive --framecost=1000` at each preset, 94 dinosaurs and 36 livestock. Low mean / median ms 6.11 / 5.42 to 5.52 / 4.99, Medium 6.61 / 6.01 to 6.33 / 5.84. COST vehicles 0.10 to 0.09 ms on both. One pair per preset, insufficient to claim a speedup.
- Headless fixed 60 Hz `--reserve --stock --ruins=garage,drive --ticks=600` matched byte for byte (`orig.ticks` and `after.ticks`, habits 1792667603, pos 48536.1, needs 890.82).

## Choices made

- The rolling face’s rubber disk hides its steel ring and spokes. Leave the moving cap and shoulder exposed. Fit only circular steel sections to the shell so there are no stationary bolts or spokes. Read axle positions from `WheelSet.FIT` at bake time.
- Keep the original opaque cab. Use a dark reveal and blue-green vertex washes on the existing paint, with two pale diagonal strokes across each pane. The first pass cut through the wipers, so bring the windshield forward at the sill and continue both arms over the glass. No fal spend.

## Tests

- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Final `godot --headless --path . --import` clean.
- After the bake, quick passed 17/17 and `tools/test/run_all.sh -j 4 -k 'outposttest|drivetest|walktest'` passed 3/3.
- After rebasing onto 1b1dd6d, ran `tools/setup.sh` for the native changes. At 36a20f8, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 120/120 in 9 minutes.

## Left

- The painted glass has no view through the cab. A transparent interior would need a separate pass and a fitted cab. The old hood and fenders still show the original angular dents.
- Showcase rendercount logged one resource still in use at exit before and after. One interrupted run was repeated and both presets wrote all six views.
