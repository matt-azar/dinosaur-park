# Item-34 · Four-cell roads in the showcase park
Status: done

Codex@dellpc · 2026-12-15

## Done

- a17a8e8 claimed the showcase save and its notes.
- 5dfdd92 converted Matt's Day 13 save to version 10. Updated the showcase note in `docs/main-menu.md`. No browser build.

## Measured

- The saved road grew from 1,533 cells (1,994 after automatic widening) to 2,040. A scan of every possible 4×4 square covered all 2,040 cells. No interior fence edges, water, tracks, trees or buildings on the road. Checked the front cell of every stop, depot, ranger station and maintenance workshop in Godot.
- The three strips of the entrance bridge each grew from seven to eight cells. The other footbridge and all 1,529 path cells stayed in place. A flood following bridge direction still reached every path cell. Crossings at x33–34 and z77–78 both span four road cells. The largest corner height difference within a road cell at the mountain bend (x139–142, z136–149) fell from 5.83 m to 0.20 m.
- Compared decoded saves. The header and body version, terrain and four map fields (`road`, `tree`, `deck`, `bridge`) changed. All 161 buildings, 30 dinosaurs, eight gate edges, the park ID, money, date, staff and story data match. Stage zero, empty journal, no staff stories.
- Pictures on dellpc in `~/Videos/dinopark-playtest/Codex@dellpc/showcase-roads/`. Both `before/` (version 9 loaded by current dev) and `after/` use the same views with the HUD hidden, Ultra, GTX 1660 Ti, under `gpu.lock`. Each name below is a PNG.
  - Whole park from above — park.
  - Entrance and coast — approach, main-street, entry, stairs, entrance-stop, west-bend.
  - Predator Ridge and Giant Forest — ridge-bend, ridge-link, ridge-turn, ridge-gate, west-stop, forest-gate, forest-road, forest-bend, northwest.
  - North road and Savanna — north-stop, northeast, savanna, savanna-gate.
  - Staff village and junctions — staff-turn, east-stop, crossing, village-stop, depot, garages, village-crossing, village-turn.
  - Lagoon — lagoon-gate, southeast.

Paired contact sheets are in `~/.cache/dinopark-agents/shots/item-34/pairs-{1,2,3}.jpg`. Each pair is before on the left and after on the right. The first attempt to start the after shots overlapped a rebuild that briefly removes the library. Imported again after it finished and checked the new run on the NVIDIA card.

With private XDG folders, ran `godot --headless --path . --fixed-fps 60 -- --showcase --ticks=600` before and after. The road and tree totals reflect the edits. The animal hash can change with the trees and terrain around the gates and different ranger routes. No simulation code changed. Counts, positions at the printed precision, finances and story match.

```text
TICKS 600 browsed=15 dead=0 died=0 habits=3037223523 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 park=1931960820 weather=2279947738 marketing=2414218042 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1854064834 litter=4177974562 pack=806550401 livestock=1375318629 animals=1700418966 advice=2510579916 money=960940 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618704 pos=10743.7 needs=410.23 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1994 stock=27
TICKS 600 browsed=15 dead=0 died=0 habits=3037223523 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 park=1931960820 weather=2279947738 marketing=2414218042 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1854064834 litter=4177974562 pack=806550401 livestock=1375318629 animals=4059697592 advice=2510579916 money=960940 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10743.7 needs=410.23 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=27
```

## Choices made

- Used a one-off script on the original JSON and Godot's `bridge_plan` and `build_bridge`. Kept the original game state without stepping the simulation. Extended the Main Street stairs to z20. The street connects across z21.
- Widened to x40 beside the staff village to avoid the stop, drinks stand and tree screen at x44. Shifted the short link to z33–36 to leave a verge at z37 along the fence. No changes to the exhibits' boundaries.
- Graded the garage apron and the mountain shoulder where the extra lane crossed steep ground. Moved the giant at (63, 18) one cell to (63, 19). Kept all 31 giants. Cleared 52 ordinary trees from the pavement and gate approaches.

## Tests

- Baseline quick tier passed 18/18.
- Final save passed `tools/test/run_all.sh -q -j 2` (18/18).
- `godot --headless --path . --fixed-fps 60 -- --asweb --showcase --speed=4 --simtest=8000` printed `LEDGER PASS (1 days checked)`. Both Day 14 lines showed `deaths=0` and 30 dinosaurs.
- `tools/test/run_all.sh -j 2 -k "^(titletest|titleweb|slotweb|nativeshow|threadguests|menutest) "` passed 6/6 before the last seven trees were cleared.
- Final save passed `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` (127/127 in 9 min 36 s). This included all six focused checks again and `vehiclebody`.

## Left

None. The browser zip was left unchanged as requested.
