# Hunting animations (codex-27)
Status: done

## Done
- 6b6c20b claimed hunting poses, rig checks and the art note.
- ec2bd6b added a drawing-only sequence in DinoModel and six hunter cases to rigtest. Kept the gait table, foot placement, swimming stroke and fence correction. No edits to simulation or assets.

## Measured
- Budget of zero new draws or triangles and under 0.1 ms extra animal work per frame on the Medium showcase. Baseline at 6b6c20b, dellpc GTX 1660 Ti, 1,000 guests, 8.18 ms mean, 7.42 median, 23.5 max, animals 1.32 including draw 1.14.
- On dellpc in `~/.cache/dinopark-agents/shots/codex-27/`, compare `after0.jpg` (Low) and `after1.jpg` (Medium). Each pair shows the old pose above the new pose. In order, Deinonychus, Deinosuchus, Allosaurus, Quetzalcoatlus, Spinosaurus and Tyrannosaurus. Columns sample the stalk, rush, two bite frames, kill and two feeding frames at 60 Hz. These are isolated rigs driven through the same states on flat ground with a tracking camera. The temporary capture script is `photos.gd` in the same cache.
- Before, the stalk looked away when prey was directly ahead, the bite looked like a run coming to a stop and eating looked like grazing. Now the neck dips before the rush, the jaws snap as the neck drives down, then the hunter twists and lifts. Rigtest measured 0.099 to 0.420 radians of peak sideways turn at a kill and 0.225 to 0.778 radians of pitch range while feeding.

- At ec2bd6b, mean 8.21 ms, median 7.46, max 24.1, animals 1.34 including draw 1.17. One run each of `--showcase --crowd=1000 --preset=1 --framecost=1000` with vsync off under the suite and GPU locks, isolated XDG folders and pick_gpu.
- Fixed 60 Hz `--rendercount --rcquick --preset=1` held draws at 292/366/370/416/327/285 for overview, exhibit, sweep, low, horizon and walk. Triangles in thousands went from 964/1899/1778/1561/879/1325 to 964/1899/1778/1564/879/1326. The pose adds no geometry. These are whole-scene counts and the walk had 12 staff drawn together after versus 10 before. The cause of the low shot’s 3k difference is unresolved.
- The complete `--demo --ticks=600` lines matched byte for byte, including habits=2449229189, money=252300 and trees=4217. See the before and after cost, rc and ticks logs beside the contact sheets.

## Choices made
- Read the parent Dinosaur's hunt, route and chase clock from the model. A hunter dealing continuous damage clears its path and resets its chase clock. Animate repeating bites there and allow a started bite to close as prey moves off. Show the kill pull when a rush or bite turns into a trip to meat or a meal. Eating an existing carcass skips that pull.
- Use a short neck strike for the beak and the fastest bite for the pack hunter. Give Deinosuchus the strongest sideways pull and Tyrannosaurus the slowest bite. The wide hinge in the first trial stretched four closed snouts, so keep their motion small. Close the two modeled open mouths farther at contact.
- Use the same poses on both presets. Retain existing drinking, fishing, flying and sleep animations.

## Tests
- Baseline quick tier passed 17/17. Godot import reported no script errors. `godot --headless --path . tools/rigging/check.tscn` passed all 12 species including the six new HUNT lines.
- `godot --headless --path . --import` clean, `tools/test/run_all.sh -j 4 -k "behaviortest|preytest|rigtest"` passed 5/5 including swimpreytest and swimpreyres, `tools/test/run_all.sh -q -j 4` passed 17/17.
- At ec2bd6b, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 117/117 in 8 min 46 s.

## Left
- The four closed mouths cannot show a separate lower jaw without new meshes. Contact is approximate. Simulation deals continuous damage and supplies no exact bite point or strike event.
- Both rendercount runs reported three leaked objects and one resource still in use at exit.
