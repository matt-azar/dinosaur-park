# Balloon field at walking distance (codex-37)
Status: done

## Done

- 6b85d4a claimed the balloon field builder and art note.
- 40a08d2 rebuilt the field mesh, compared both presets and updated the exterior audit.

## Measured

- Baseline close mesh including kiosk and furniture has 6,702 triangles on three surfaces. Budget for the cached mesh is up to 1,400 more triangles with the same surfaces and no new work per frame.
- Pictures and logs in `~/.cache/dinopark-agents/shots/codex-37/` on dellpc. The first camera run followed the distant balloon for building detail selection, so removing the near mesh saved zero draws. The results below use the rig over the field at `--cam=139,10,0,0.7,10`.
- With the parked and flying balloons in `--demo --balloons`, the field stayed inside its 8 m square. RenderCount removal of the open field from 6 m away measured Low 3 draws both times (6,702 to 8,002 triangles), Medium 9 both times including shadow passes (20,106 to 24,006). All additions share the existing plain surface.
- To repeat on the GTX 1660 Ti, put the cached field37.gd and field37.tscn in the clone’s ignored .godot folder. With isolated XDG folders, GPU lock and OUT set to an existing image folder, run `./play --disable-vsync --fixed-fps 60 res://.godot/field37.tscn -- --demo --balloons --cam=139,10,0,0.7,10 --nohud --frames=250 --speed=0 --preset=1` and again at preset 0. In field0.jpg and field1.jpg each pair has before on the left. Read across for approach, step, basket sight line, side, fan, windsock, empty pad and strategy view.
- Godot 4.7, `godot --headless --path . --fixed-fps 60 -- --demo --balloons --ticks=600` gave byte-identical TICKS lines (habits 1206365444, pos 1520.3, needs 13.26). See before.ticks and after.ticks.
- `./play --disable-vsync -- --demo --balloons --framecost=1000` with each preset (5 dinosaurs, 0 guests). Mean / median ms for Low 3.92 / 3.30 to 3.92 / 3.33, Medium 4.93 / 4.25 to 4.80 / 4.19. One pair per preset, no clear change.
- `--rendercount --nohud --rckinds=buildings,nothing` on the showcase. Merged buildings in overview kept 9 draws on Low (247,269 to 248,569 triangles) and 11 on Medium (336,041 to 338,751). GPU runs held both GPU and suite locks. See count.csv and cost under before0, after0, before1 and after1. For the five Medium cameras at 0.30 and 0.79 see showcase.jpg, made with `--showcase --nohud --shots=` and the cached art.json files.

## Choices made

- Keep the gate open from the path to the basket and use the viewing decks’ timber and fittings. The rubber mat fills the 4 cm below the basket. Four gathered bags replace seven blocks. The apron is visual only. The bench, lamp, kiosk, rider positions and flight code are unchanged.
- The guard obscured the blades on Low in the first trial. Offset its spokes and use pale limestone paint for the rotor. Keep the fan and striped windsock static. No new assets or fal spend.

## Tests

- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.
- Changed build passed `godot --headless --path . --import` without script errors, `tools/test/run_all.sh -q -j 4` (17/17) and `tools/test/run_all.sh -j 4 -k 'viewtest|walktest|interiortest|balloontest'` (4/4).
- At 40a08d2, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122/122 in 8 min 59 s.

## Left
- RenderCount logged three leaked objects and a resource still in use on exit after all six views on both builds. Some removal counts drifted, including Medium horizon (14 to 15 merged draws). Use the isolated approach for the field.
- The shadow of the docked envelope still darkens the wood on Medium. Small brass heads fade at strategy distance.
