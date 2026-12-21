# Play as any animal (item-165)

Status: done

Matt (2026-12-19): "Allow the player to take over and play as any animal in park or reserve mode. Give it the same HUD and similar mechanics as the missions where the player plays as a t-rex / pig do."

Overlap: item-142 (Grok Build) claims all of `src/game/`, `src/presentation/`, `src/ui/` and `src/view.zig`. This item edited files there under rule 13 (Matt's direct ask), keeping to the animal-control, mission, inspector and HUD code.

## Done

- `8cd83bf8`: one role for the player in an animal's body, `src/game/player/played_animal.zig`. The rex and pig missions' steering, eat, drink, bite, view toggle and input decay moved there from `src/game/missions/mission.zig`, which now calls it. Missions keep their state in `scenario.State` (layout unchanged) and still submit `.scenario` commands, so their replays and saves are byte for byte as before.
- Park and reserve takeovers: command `.animal` (`take`, `release`, `input`, `view`, `interact`, `feed`, `drink`), state in `owner.State.animal`, saved after the owner's fields as an `ANML` tag (older saves read unchanged). The owner stays off the map (owner and survival commands get `LeaveTheAnimalFirst`).
- `animal_control.zig` and `behavior.zig` no longer require a reserve, so a controlled dinosaur, goat or pig steps, eats, drinks and bites in parks too, with the reserve's hunger and thirst for played animals.
- UI: Play on the dinosaur inspector (beside Follow in a reserve, at the end of the sale row in a park) and on the goat/pig inspector. The mission's animal plate (name or species, Health, Food, Water, crosshair) with "Tab: leave the animal", the mission camera (third person, V for first), the same keys (G bite, X eat, F/T drink, Ctrl run). Tab hands the animal back and the camera returns above it. If it dies, is darted, sold or carried off, the player is handed back with a message.
- `b04a6890`: the played body is hidden in first person outside missions, and the park's advice cards are hidden while playing.
- Review fixes (independent review of the two commits): a darted, sold or slung played animal no longer stops the viewer (steer errors are caught, `played.step` releases any animal that is no longer controllable, a sleeping controlled dinosaur stays asleep), a save made while paused after such a loss opens in the park view, and a failed take keeps the current animal.

- 2026-12-21, Matt: "the dinosaur will often instantaneously pivot its body to drink." `animal_control.approach` now stops the animal, turns it with `behavior.turnTo` (the walker's `turnCap` and `steerRate`, at the run pace) and lowers its head and starts the drink timer once it faces within 0.35 rad. Eating a carcass uses the same path. Goats and pigs turn at 3.2 rad/s. `forage.waterHeading` picks the fresh water nearest the current heading instead of the first cell in map order. Moving cancels the turn. A fence in the way lets it drink from where it stands. AI animals still snap on arrival at water, feeders and trees (`Routine.face` in `behavior.zig`), left alone because it changes the simulation for every animal. Tests: `zig build test`, "herd control: a played animal turns round to the water at its own pace before it drinks".

## Choices made (not confirmed by Matt)

- Play is offered for any living dinosaur that is awake and on the ground, and any living goat or pig, in parks (sandbox and normal) and reserves. Not in missions or exercises other than through their own rules.
- The walk key (Tab) leaves the animal. Taking over needs the owner in the park view.
- Matt (2026-12-20): with a dinosaur selected (the camera following it) or a goat or pig tracked, the walk key (Tab) takes it over, the same action as its Play button, instead of starting walk mode. With nothing selected Tab places the owner as before (`Scene.selectedAnimal` in `src/view.zig`, test "herd UI: the walk key takes over the selected dinosaur").
- A played animal in a park can leave its exhibit only where the AI could (same walkable ground and fence checks).
- The plate shows a named dinosaur's name, otherwise its species. Livestock shows Goat, Pig (park) or Feral pig (reserve).
- The park's top bar stays on screen while playing, as in walk mode.

## Measured

Pictures (Godot frontend, llvmpipe, 1280x720, T. rex Ember in the Showcase): `/mnt/project-files/agent-shots/2026-12-19-play-animal/third_person.png`, `first_person.png`.

## Tests

- `zig test --dep content --dep park -Mroot=src/main.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig --test-filter "played animal" --cache-dir .zig-cache` (`src/game/player/played_animal_test.zig`: park and reserve take, walk, hunger, view, switch animal, release; save and reload while playing; death, dart and sale hand back).
- `zig build test` (uidiff records the new Play buttons in `tests/fixtures/uidiff/accepted.tsv`), `tests/run_all.sh -q`.
- Godot pictures: save with `park commands SAVE take.json 30 --save OUT` where take.json is `[{"tick":T,"action":{"animal":{"take":{"dinosaur":{"kind":"dinosaur","index":13,"generation":1}}}}}]`, then the host's `--shots` with a views entry that has no `camera` key (`[{"name":"third_person","frames":8}]`) and `--hud`.

- Follow-ups of 2026-12-20 (dcdfe65a): played dinosaurs wade and swim on the AI's wet ground (`aim`/`walk` use `dino_wet`, a played swimmer keeps its region); top run is `run * PLAYED_RUN` (1.15, `src/kernels/animals.zig`), also in the rex/pig missions; the aim point is 10 m ahead so braking never caps the run; Play is a solid ochre `Canvas.featured` button; the crosshair hides in third person unless green.

- 2026-12-20 (Matt): a taken animal starts running (`Scene.playAnimal` sets `walk.run = true`), and the first run toggle (Ctrl/Caps Lock) puts it back to walking.

- 2026-12-21, Matt: "Make sure the player's animal can eat eggs if his species can do so." The eat key raids a nest in reach when no carcass is (`animal_control.feed`, one egg per 3 s action). Which species qualify, the reach and what an egg feeds are shared with the AI's raid in `herd.zig` (`eatsEggs`, `nestGap`, `swallowEgg`), so the AI's raids did not change. Choices, not confirmed by Matt: Deinonychus, Quetzalcoatlus and Allosaurus qualify at any age (the AI raids only from half grown, and a full-grown Allosaurus no longer bothers), never its own species' eggs, also in parks where the AI does not raid. Goats, pigs, herbivores and the larger carnivores still cannot. Inspecting such a nest (E) says "Good to eat" (`played_sense.nest`).

## Left

- The inspector's Play button was not captured in a picture (shot mode takes no clicks).
- Not played by hand on a GPU.
