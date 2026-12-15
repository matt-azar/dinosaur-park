# Path furnishings (codex-31)
Status: done

## Done

- 7939ab8 claimed the path models, bake tools, art notes and comparison driver.
- 673ece3 rebuilt the three meshes and their textures, refreshed the bollard icon and updated the bake tools and art notes.

## Measured

Budget on both presets is no additional surfaces, calls, triangles or work per frame. The original meshes had 2,064 / 256 triangles near / far for the lamp, 4,238 / 358 for the bin and 500 per bollard. The lamp and bin together occupied one surface in the test building.

The new lamp uses 526 / 122 triangles and the bin 702 / 132. Their combined test mesh still has one surface. Each bollard uses 484 triangles, still two posts per cell on one MultiMesh. Godot 4.7 on dellpc, GTX 1660 Ti, isolated XDG folders, GPU lock. Files under `~/.cache/dinopark-agents/shots/codex-31/`, 0 Low and 1 Medium.

- `props0.jpg` and `props1.jpg` show before over after, from left at eye height, bin rim, post pair, lantern from below, strategy view and golden hour. `wide0.jpg` and `wide1.jpg` show the five showcase cameras at opening and golden hour, before in rows 1–2 and after in rows 3–4. The close views show the fittings best.
- For the staged views use the local driver in this folder (`path.gd` and `path.tscn` in the clone’s ignored `.godot/`) and `OUT=existing-directory ./play --fixed-fps 60 res://.godot/path.tscn -- --demo --bollards --nohud --preset=1 --frames=145`. For the wide views use `--showcase --nohud --shots=FILE` with the saved JSON and a new output directory.

Measurements on 7939ab8 before pulling the separate fence movement change. Fixed 60 Hz for each run.

- `--demo --bollards --ticks=600` gave identical complete TICKS lines in all four runs (habits 2449229189, money 252300, pos 1477.8).
- `--showcase --crowd=1000 --framecost=1000`, vsync off and suite lock held. Mean / median ms Low 9.08 / 8.14 to 9.11 / 8.08, Medium 10.00 / 8.92 to 9.94 / 9.02. COST drawing Low 0.09 both, Medium 0.28 to 0.27. Bollards 0.01 throughout. One run each, too small a difference to infer a speed change.
- `--rendercount --nohud --rckinds=building,nothing` held total draws in all six views on both presets. Walk Low 108 draws, 555,569 to 554,975 triangles. Medium 208 draws, 1,280,448 to 1,279,262. Low saved 594–3,670 triangles per view. Medium saved up to 10,548 on the low camera. Horizon rose by 1,716 overall while its merged buildings dropped 402 and the other building counts held. Counts drifted during some removal passes. The mesh figures above isolate the change.

## Choices made

- Use turned profiles with painted strips for the ironwork, brass, stone, timber and glass. Match the existing unit meshes for the building props and keep the bollard at 0.95 m before placement scaling. No fal spend.
- Compare on the real demo spur at cell (125, 8) with the lamp and bin staged on either side. `Building._bin` currently has no callers. Leave it that way to preserve placement.
- Keep the painted glass opaque with the current world lighting. After the trial, lighten its strokes, add amber centers and bin studs, and close the lantern socket. Use the atlas colors directly without the bin’s green tint or the original post’s darkening. Use the shipped bollard resource for both the menu and the park, removing the substitute cylinder.

## Tests

- Before editing, `tools/test/run_all.sh -q -j 4` passed 17/17.
- After pulling 8e09483, `tools/setup.sh` rebuilt the native library. Clean `godot --headless --path . --import`, quick tier 17/17 and `tools/test/run_all.sh -j 4 -k 'bollardtest|scenerytest|walktest|icontest'` 4/4.
- Checked winding, normal lengths and UV ranges on the generated profiles, including distant triangles. A second bake matched all three JSON files and both textures byte for byte. Compared the decoded furniture atlas with 7939ab8, all pixels outside the two slots identical.
- At 673ece3, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 120/120 in 8 min 57 s.

## Left

- Rendercount reported one resource still in use on exit before and after on each preset. It wrote all six views in each CSV.
