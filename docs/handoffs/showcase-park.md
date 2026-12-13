# Handoff: the showcase park redesign (2026-12-13)

## Where it stands
- Matt (2026-12-13 20:09 UTC) asked for a well thought out, good-looking showcase on a Medium island that shows every feature, to become THE showcase (old one deleted). He then pulls dev, edits it in game, saves, and a thread copies his save over `assets/parks/showcase.json` and finalizes it for the browser zip.
- First version pushed on dev as 77cd54b. Matt rejected the design (21:27 UTC), word for word:
  > Your park is hideous and nonsensically designed. Buildings are facing away from paths and roads, paths and roads aren't connected in loops, the HQ and several other staff buildings with no reason for guests to see were littered throughout the park, there are way too many exhibits (each species doesnt need its own exhibit), and it generally does not look like any thought was put into it.
  >
  > Take inspiration from parks like Epcot and Animal kingdom at Disney world. Make it so that buildings that need to be attached to roads are required to be placed in the correct orientation.
- The orientation rule for placement is another thread's work ("Require buildings to face their path"). Pull dev and build on it once it lands: the builder must place every building through the same check the player gets (`BuildTool.site_problem`), never `spawn_building` alone.
- Matt also said: don't do several rebuild runs chasing a clean simulation run. "All that matters is the state of the park at save."

## Keep from 77cd54b (infrastructure, not the layout)
- One showcase file for desktop and browser: `assets/parks/showcase.json`. `showcase_small.json` and `SaveSystem.SHOWCASE_SMALL` are gone, the web preset no longer excludes the showcase, `slotweb` always tests a Large save.
- `scripts/showcase_builder.gd`, run by `--makeshowcase[=PATH] --nodraw` (about 4 minutes headless): reloads once onto the right island (seed 3, 192 cells), builds, runs to the morning of day 8, checks there is no story progress (journal empty, `Game.stories` empty, no giant, nothing loose) and writes the save with the head line. `--survey=PNG` builds, paints the layout and quits (fast, use it to plan). `--picture=PNG` paints at the save. Helpers worth reusing: `_b` (places through `site_problem`, levels the ground when it says "Can't build there"), `_garage`, `_path`, `_wide`, `_road`, `_fence`, `_level`, `_pond` (a smooth bank that only lowers ground; the terrain "flatten" brush leaves crater rings), `_clump`, `_giant`, `_rocks`, `paint`.
- `scripts/native_test.gd` (`nativeshow`): `_site(w, h, gentle)` falls back to any open 40 x 34 block when the showcase has no gentle one. Keep a 40 x 34 open block or keep the fallback.
- Docs: `docs/main-menu.md` ("The showcase since 2026-12-13" describes the rejected layout: rewrite it), `docs/testing-flags.md` (`--makeshowcase`).

## Matt's design rules for the redesign
- Themed lands around a central hub, joined by path loops (Epcot, Animal Kingdom). No dead ends.
- Every building faces and touches its path or road. Roads form loops too.
- Backstage: HQ, lodges, garages (ranger station, workshop), labs, helipad, bus depot, cleaning huts, landscaping sheds, security posts sit behind the lands on a service road guests never see. Use bollards or fences to keep guests off it.
- Far fewer exhibits. Mix compatible species: herbivores share. Check how the game judges mixed exhibits (rivals, carnivores together, prey with hunters) before choosing; herbivores and carnivores never share.
- Plan first: a survey picture of the plan, judged against each complaint above, shown to Matt before the long build. Then screenshots from guest height, checked the same way.
- No story progress in the save. Skip exercises.

## What the first build taught
- Exhibits need gates (`map.place_gate`, 2 edges wide) or rangers cannot drive in and sick dinosaurs die (run 1 lost 7).
- `Research.projects_done` must be at least 1 or the "tech1" objective sticks. `unlock_all()` covers TECH and PALEO.
- Landscaping sheds within reach of every lawn, food and drink in every land, or Dave's advice fills the save.
- Grand Garden (9 x 9) lays its own paths with arms at the middle of each side: a good hub.
- Quetzalcoatlus needs exhibit water with fish. Deinosuchus needs 48+ water cells (best 120). Brachiosaurus, Spinosaurus and Tyrannosaurus need high fences.
- Money: labs and constant dig teams finish most genomes by day 8. Income about $130k a day, so about $1.1M at save. Everything was placed free on day 1.

## Seed 3, 192 cells (cell coordinates)
- Landing (96, 7) on the south coast, north is +Z, east is -X.
- Lakes: LA x52-75 z82-102, LB x73-104 z98-140, LC x47-64 z104-117, P2 x117-128 z130-144, small pond P1 x78-91 z34-41.
- Mountains at x > 140, z 65-155. Hills in the southwest, x25-55 z148-172. Ground is mostly 1-8 m.
- If the redesign suits another seed better, change `SEED` (the builder reloads onto it).

## Testing
- Quick tier `tools/test/run_all.sh -q`, plus `-k "^(titletest|titleweb|slotweb|nativeshow|threadguests|menutest) "` (extended regex).
- `--asweb --showcase --speed=4 --simtest=8000` should print `LEDGER PASS` and no deaths.
- Screenshots: `env -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --display-driver x11 --rendering-driver opengl3 --resolution 1600x900 -- --showcase --nohud --frames=130 --screenshot=PATH --cam=x,z,yaw,pitch,dist` (yaw PI looks north, about a minute each, one at a time).
- Old pictures of the rejected park: project files `showcase/`.
