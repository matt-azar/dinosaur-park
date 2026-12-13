# Handoff: the showcase park (2026-12-13)

## Where it stands
- Matt (2026-12-13 20:09 UTC) asked for a well thought out, good-looking showcase on a Medium island that shows every feature, to become THE showcase. He pulls dev, edits it in game, saves, and a thread copies his save over `assets/parks/showcase.json` and finalizes it for the browser zip.
- He rejected the first layout (77cd54b) and approved the second's scheme (21:53 UTC, "Layout is approved"; picture in project files `showcase/redesign/plan.png`). The second layout is built and shipped on dev: see "The showcase since 2026-12-13" in `docs/main-menu.md` for the layout, Matt's rules and the figures.
- Matt: "All that matters is the state of the park at save." Don't do extra rebuild runs chasing a clean simulation run.

## What is left
- Done 2026-12-13 23:31 UTC: Matt's edited save "NEW SHOWCASE" (Day 13, $950,167, 30 dinosaurs) is `assets/parks/showcase.json` (05ca7f6 and the commit after it: name "Showcase park", journal's own "A late start" entry cleared). `--makeshowcase` without a PATH would now overwrite his edits.
- The tests that load the showcase (`titletest`, `titleweb`, `slotweb`, `nativeshow`, `threadguests`, `sightest`) have not run on his save (Matt, 22:38 UTC: don't test before pushing to dev). The nightly CI run is the first.
- Rebuild the browser zip only when Matt says his changes have landed (see `docs/web-build.md`).

## Rules to keep
- Every building opens onto its path or road: place through `BuildTool.site_problem` (`_at(type, door, facing)` in the builder), never `spawn_building` alone.
- Staff buildings stay out of guest sight: village outside the perimeter, cleaning huts, security posts and landscaping sheds in pockets behind bollards and trees.
- Paths and roads in loops, no dead ends for guests. Few exhibits, compatible species mixed.
- No story progress in the save. Skip exercises.

## Testing
- Quick tier `tools/test/run_all.sh -q`, plus `-k "^(titletest|titleweb|slotweb|nativeshow|threadguests|menutest) "` (extended regex).
- `--asweb --showcase --speed=4 --simtest=8000` should print `LEDGER PASS` and no deaths.
- Plan picture: `--makeshowcase --nodraw --survey=/tmp/s.png --dumpmap=/tmp/map.json`, then `tools/showcase/plan.py /tmp/map.json /tmp/plan.png`.
- Screenshots: `env -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --display-driver x11 --rendering-driver opengl3 --resolution 1600x900 -- --showcase --nohud --frames=130 --screenshot=PATH --cam=x,z,yaw,pitch,dist` (yaw PI looks north, about a minute each, one at a time).
