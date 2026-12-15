# Grand Garden at walking distance (codex-38)
Status: done

## Done

- 1ccfa27 claimed the Grand Garden builder and art note.
- 244d7f3 varied the eight entrance beds and updated the exterior audit. Only the cached drawing mesh changed.

## Measured

- On dellpc, GTX 1660 Ti, Godot 4.7, isolated XDG folders and both GPU and suite locks. Pictures, scripts and logs are in `~/.cache/dinopark-agents/shots/codex-38/`. In garden0.jpg (Low) and garden1.jpg (Medium), each pair has before on the left. Read across for approach, aloe, corner, rosette, opposite corner, sunlit aloe, benches and strategy view. showcase.jpg pairs the five Medium views at 0.30 and 0.79.
- To repeat the close views, copy garden38.gd and garden38.tscn from the cache to the clone's ignored .godot folder. Set OUT to an existing image directory. Run `./play --disable-vsync --fixed-fps 60 res://.godot/garden38.tscn -- --demo --grand --cam=139,10,0,0.7,10 --nohud --frames=250 --speed=0 --preset=1` and repeat at preset 0. The script centers the camera rig on the garden at (163, 42).
- Budget of 1,600 extra triangles on existing surfaces and no new frame work. Removing the near mesh with RenderCount from 6 m gave Low 4 draws both times (26,876 to 28,476 triangles), Medium 12 both times including shadows (80,628 to 85,428). Four surfaces and the same 17.9 m square bounds. Blades reach at most 1.4 m from the center of a 3.9 m bed.

- `./play --disable-vsync -- --demo --grand --cam=163,42,0.3,0.68,21 --framecost=1000` at each preset, 5 dinosaurs and 0 guests. Low mean / median ms went from 3.81 / 3.21 to 3.66 / 2.99, Medium from 4.12 / 3.48 to 4.29 / 3.72. Drawing stayed at 0.05 ms on Low and went from 0.19 to 0.20 ms on Medium. One pair per preset.
- Showcase `--rendercount --nohud --rckinds=buildings,nothing` merged buildings in overview, draws / triangles. Low 9 / 248,569 to 9 / 250,169, Medium 10 / 338,675 to 11 / 340,351. The two intermediate meshes also gave 10 and 11 on Medium with the same surfaces. Use the isolated measurement above for the garden itself. See count.csv and cost under before0, after0, before1 and after1.
- `godot --headless --path . --fixed-fps 60 -- --demo --grand --ticks=600` gave byte-identical TICKS lines in before.ticks and after.ticks (habits 933128002, paths 97, pos 1486.4, needs 13.19).

## Choices made

- Preserve the formal rhythm with a clipped spire in each corner. Each approach has a low rose bed with a wide jade rosette opposite a taller ochre bed with three aloe spikes. Retain the existing planted base under both. The first leaves were too dark on Low. Use two-sided folds with lighter tips and individual hanging florets in place of the trial's stacked cones. No new assets or fal spend.
- Keep all 24 path cells, the loop, fountain, benches, seating and guest access as built.

## Tests

- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.
- `godot --headless --path . --import` passed without script errors.
- Changed build passed `tools/test/run_all.sh -q -j 4` (17/17) and `tools/test/run_all.sh -j 4 -k "scenerytest|walktest"` (2/2).
- At 244d7f3, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122/122 in 9 min 2 s.

## Left

- Small florets merge at strategy distance and the leaves are dark in backlight. The underlying hedge still has a straight clipped edge.
- Showcase RenderCount logged three leaked objects and one resource still in use on exit after all six views on both builds.
