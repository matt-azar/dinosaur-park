# Play as an egg (item-178)

Status: done

Matt (2026-12-20): "Generate a better model for a nest and eggs. Also, let the player play as an egg. And WASD or left clicking makes the egg wobble a little bit. When it's time for the egg to hatch, the player can either press WASD or left click to hatch, and then he can play as the hatched dinosaur."

## Done

- `5792fc1b`: the egg role and the models.
  - `played_animal.Target.egg` (the nest id). `State.kind` gains `.egg` and keeps the id in `stock`, so the `ANML` save layout is unchanged (older saves read as before).
  - `src/game/player/played_egg.zig`: body (the nest center), title ("Deinosuchus egg"), `push`. Before the clutch is due, WASD (`.animal.input`) and a click (`.animal.interact`) only rock the egg, which is drawn by the view. Once due the same input hatches the whole clutch through `breeding.hatchClutch` (the one hatching path, also used by `incubate`) and the player takes the first hatchling, keeping the first or third person view.
  - `breeding.incubate` holds the played clutch at 0 days until the player breaks out. Nothing changes for clutches nobody plays. A saved nest at 0 days is valid (`ecology.read`).
  - Nests window: a Play button on each clutch. Plate: "Hatching in N days", then "Ready to hatch" and the move keys. Key card role `.egg`. Messages: "You hatched!", or why the egg was lost.
  - Nest and eggs are fal models (`camp/dino_nest`, `camp/dino_egg` in `data/camp.dpz`), placed per clutch as instanced scenery with shadows (`presentation/animal_world.zig`). The code-built clutch is the fallback without models. The player's egg is the clutch's first: it rocks toward the view for about a third of a second per push (more for a click), and is hidden in first person.
  - `tools/environment/to_glb.py`: a prop fitted by `office_props.py` to an embedded GLB and PNG. Nature prompts (`NATURE`, `NATURALS`) in `generate.py`.
- `a7bf0384`: fixes from the independent review (below).
- This push: the egg's camera starts looking down at the nest from further back.

## Measured

- fal: two references and two meshes, about $0.91 (logged in `living-paleoart.md`, running estimate $25.65 of $50).
- Models: nest 1,732 triangles (unit width, drawn 2.1 x the species' nest size), egg 500 triangles (unit height, drawn 0.43 to 0.5 x nest size).
- Pictures (Godot frontend, llvmpipe, 1280x720, a 128-cell reserve at 06:04): `/mnt/project-files/agent-shots/2026-12-20-play-egg/` (`nest_models.png`, `egg_third_person.png`, the two fal references).

## Choices made (not confirmed by Matt)

- The whole clutch waits for the player and hatches together when the player breaks out (real clutches hatch close together). The player is the clutch's first egg. A raider eats the other eggs first.
- No time limit on breaking out. Leaving the egg (Tab) lets the clutch hatch on the next incubation step.
- Play is offered from the Nests window (clicking a nest opens it). Parks and reserves, not missions.
- The rock is drawing only (no simulation state), 0.2 rad at 13 rad/s, toward where the player looks.
- In a park, a clutch with no room hatches to the hatchery and the player is handed back with a message. In a reserve the egg "failed to hatch".

## Review

Independent review of `5792fc1b` (subagent): nothing blocking; non-egg incubation byte-identical. Fixed in `a7bf0384`: stale input left in an empty role after a hatch that gave no hatchling (save and reload differed), the egg's push handed to the hatchling, a nest sold in the same frame raising `MissingNest` into the view, reserve message naming a hatchery. Left: a hatch error after the nest left the list loses that clutch (the same exposure `incubate` already had), and the model path draws full models at every distance (nests are few).

## Tests

- `zig test --dep content --dep park -Mroot=src/main.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig --test-filter "played" --cache-dir .zig-cache` (59 pass, `played_egg_test.zig`: reserve take, rock, hold, hatch into the first hatchling with the view kept; park save and reload as an egg, owner commands refused, nest gone hands back).
- `tests/run_all.sh -q`: 1341 of 1342. The one failure is `ui_diff_test` on the notices, manager, building inspector and finances windows, which item-173 also reported before this change. None of its findings name nests or eggs.
- Pictures: `park new 7 128 --mode reserve --stock full`, `park run ... 21600`, `park wildlife` lists nests, then `park commands SAVE take.json 30 --save OUT` with `[{"tick":21605,"action":{"animal":{"take":{"egg":2}}}}]`, then `tools/godot.sh --xvfb --save OUT -- --shots DIR --views views.json --hud`.

## Left

- Not played by hand on a GPU. A mother lying on her clutch hides the egg in third person (`egg_third_person.png`): the camera only avoids the ground. Matt may want the camera to pass through animals or fade them.
- Hatching itself was not pictured (shot mode takes no input).
