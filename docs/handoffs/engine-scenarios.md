# Standalone exercises and missions · item 82
Status: done

Codex@dellpc working under the shared standalone engine claim.

## Done

`8c58e61` ported the six exercise layouts and five mission definitions in title order from [the shipping game](../concepts/game-modes.md). The shared scenario controller runs clocks, conditions, result events, editor starts and restrictions. The title, viewer, profile, CLI and save sections use this controller. Exercise weather, finances, visitor admission, distinct bus riders, animal movement and containment use the existing park systems.

`4fb31d7` added the mission cameras, HUD, controls and Summit Run. The source island is [the authored park](../../assets/parks/mission_summit.json). Its standalone terrain and resident roster are checked in under [engine/scenarios](../../engine/scenarios/). Check the optional authoring conversion with `python engine/scenarios/bake_summit.py`, or add `--write` to refresh it after a source edit. The build and the game read only the extracted assets. The exact heights and 2,133 trees, 100 dinosaurs, 33 goats and pigs, start and flag are preserved.

`0490fc8` added the developer bar, frozen authoring state, actor protections and playtest controls. The follow-up completes the owner pursuit, initial breach report, checkpoint checks and focused objectives.

## Measured

Each of the eleven challenges opens at tick zero and blocks the clock before Begin. Summit Run starts 278.6 meters from the flag, at a goal elevation of 58.44 meters. Fence Down opens with four loose animals and eight broken edges. Repairing all eight immediately and maintaining containment for 300 ticks cleared the exercise. Jessica's rescue took 1,890 ticks at 15 ticks per second.

## Choices made

Each exercise records its starting capital in its own catalog. The books balance without a startup receipt. Prebuilt lots are ready at tick zero. Initial parties arrive together without adding ticket sales to the new day's books. Apex Exhibit sponsors only the Tyrannosaurus embryo study, keeping the other genomes at their normal starting values.

In The Long Walk the original northern cross path went from −10 to +10 through both enclosures. Both the shipping fence check and the standalone terrain editor prohibit closing a fence across that path. The cross path ends at the public edges, −2 to +1, and the souvenir shop stands on the guest side. This keeps the pens intact while leaving long-distance shopping and sightseeing destinations for the bus challenge.

The mission owner can order a rescue or relocation. The owner in The Tables Turn hides beside trees, runs when approached and can reduce the animal's health while in sight. These are abstract game actions. The stray's distant collar fix updates every six seconds. Settling takes six seconds, then the rangers take two minutes. The player's pig and tyrannosaur use the living reserve rows for movement, food, water, health and nearby encounters.

## Viewer

The play HUD follows SurvivalHud and the editor follows DevBar. The scene host routes movement, mouse look, V, pause and title actions. It passes G or the primary click, X, F and other mission actions to `viewer/mission.key`. X eats and F drinks for a controlled animal. On foot, F uses the nearby resource, T drinks, X eats, H bandages and L changes the light. G interacts with the objective. R relocates a predator and 4 requests Jessica's rescue. The camera, visibility tests, clock, personal best, compass and map all use the fixed-step state. The profile holds the best time separately.

The editor freezes the simulation at tick zero. It uses the normal terrain, reserve and park placement tools. Start and goal buttons use open ground near the view center. Removing or clearing animals preserves the required subject. With no custom herd, playtest adds the mission's default population. Save and play stores the island before the playtest command resets the exercise budget, unlocks and prices. Practice status stays on the run. The scene host owns files, return to title and score submission.

## Authoring a practice

`447c36d` and `071567d` added the standalone [rules](../../engine/scenarios/custom.zig), [profile files](../../engine/viewer/designs.zig) and [form](../../engine/viewer/designs_form.zig). The controls follow [Developer tools](../../scripts/ui/dev_tools.gd) and [DevEdits](../../scripts/dev_edits.gd). From Developer tools choose Details on an exercise or mission. Briefing edits the title, objective, description and lesson. Rules exposes the relevant conditions, ticket price, opening balance and limits for that challenge. A goal generated from the rules updates as its numbers change. An author's own goal keeps its wording until they choose Use goal from rules. Notes are private to the design.

Select a field to replace it, or use the arrows to edit in place. Tab advances, Enter accepts and Escape cancels. Ctrl+A and Ctrl+V also work, as do Command+A and Command+V. Save returns to the list. Save as new gives the draft its own number and copies its island, if any. Revert restores the original brief and layout. Deleting a copy leaves the other designs alone. Both ask for confirmation. Play edit and Edit island use the chosen version. Exercises and Missions list practice cards after the official cards. Practice awards and best times stay disabled across retries and exercise reloads.

The profile's `designs/` folder holds `<id>.json` and an optional `<id>.island`. Copies add a number, for example `summit.1.json` and `summit.1.island`. Only an enum and a number can select the path. The JSON contains the base challenge, variant number, text, notes and validated rules. A copy's edited terrain and residents are independent. On a later playtest, new money and ticket values take effect even on an island made with an earlier brief. The exercise save carries its playing rules and text, excluding author notes. The editor supports 48 additional copies alongside the eleven base edits.

## Tests

From `engine`, run `zig test -fno-llvm -OReleaseSafe --dep park -Mroot=scenario_test.zig -Mpark=../native/src/standalone.zig --test-filter "scenario "` for the controller and fixed-step checks.

The focused `scenario_test.zig` run passed all 27 entries, including every challenge start and goal. The checks use real park layouts and actors with selected end states set directly to avoid playing several complete years. They cover all four scheduled storms, distinct bus rider lifetimes over restart, four sides of high-security fencing, the eight-edge breach, a single failure notification and continued exercise play. The stray check clears incidental predators and runs all 1,890 ticks with a checkpoint while awaiting rescue. The initial briefing blocks gameplay and time. Completed missions stop the clock.

Separate viewer checks exercised camera swaps, visibility, HUD geometry and input for all five missions. Editor checks exercised the bar, Save and play, start relocation, Begin and checkpoint reload on all eleven islands.

The title's `--challenge-test` entered every level at 1280 × 720 and checked retry, saved Summit Run, renamed a copy, played it and deleted that copy without affecting the base edit. A separate check covered the 900 × 580 list, briefing and rule controls. The focused file tests exercised a 65-rider practice with a $12,345 opening balance and $540 ticket after cloning a Transit island, deleting the base edit and reloading a park save. A Summit practice with a one-second deadline expired without altering the original. The form tests cover invalid numbers, changing a generated objective, editing UTF-8 text, canceling and confirming deletion.

## Scope

The standalone editor uses the eleven existing challenge types, typed rules and live map tools. It does not interpret legacy scripts or import legacy parks. The title offers local edits and practice copies. A new type of victory condition still belongs in the shared scenario controller.
