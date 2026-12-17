# Standalone exercises and missions · item 82
Status: done

Codex@dellpc working under the shared standalone engine claim.

## Done

`8c58e61` ported the six exercise layouts and five mission definitions in title order from [the shipping game](../concepts/game-modes.md). The shared scenario controller runs clocks, conditions, result events, editor starts and restrictions. The title, viewer, profile, CLI and save sections use this controller. Exercise weather, finances, visitor admission, distinct bus riders, animal movement and containment use the existing park systems.

`4fb31d7` added the mission cameras, HUD, controls and Summit Run. The source island is [the authored park](../../assets/parks/mission_summit.json). Its standalone terrain and resident roster are checked in under [engine/scenarios](../../engine/scenarios/). Check the optional authoring conversion with `python engine/scenarios/bake_summit.py`, or add `--write` to refresh it after a source edit. The build and the game read only the extracted assets. The exact heights and 2,133 trees, 100 dinosaurs, 33 goats and pigs, start and flag are preserved.

`0490fc8` added the developer bar, frozen authoring state, actor protections and playtest controls. The follow-up completes the owner pursuit, initial breach report, checkpoint checks and focused objectives.

`cdd84b2` restored the shipping rifle and reloads, Jessica’s four darts, the Last Patrol ammunition allowance and the hunter’s equipment in The Tables Turn. Human missions now use the reserve equipment controls and hit checks. The playable tyrannosaur uses its live bite animation and impact timing. `7b991cb` starts human missions in first person and loads mission rules before checking ammunition. `61ad577` permits removal of nonessential dinosaurs in the mission editor.

`f064324` connected the live challenge counts, key names and unit preferences to the briefings and HUD. `6f604ad` restored [the terrain movement rules](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/entities/player.gd) for the park, reserve and missions. The [hunter](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/mission_owner.gd) also uses them, keeps a chosen escape direction for six ticks unless blocked and checks for rocks before taking cover. The controller uses its existing next-update tick. The walking obstacle cache is derived from scenery placements and rebuilt on demand after a load or terrain edit. No new save fields were added.

## Measured

Each of the eleven challenges opens at tick zero and blocks the clock before Begin. Summit Run starts 278.6 meters from the flag, at a goal elevation of 58.44 meters. Fence Down opens with four loose animals and eight broken edges. Repairing all eight immediately and maintaining containment for 300 ticks cleared the exercise. After a successful dart, Jessica took 90 ticks to settle and her pickup took 1,800 more ticks at 15 ticks per second. Travel, aiming and the wait after a missed shot are outside this interval.

A separate Summit Run traversal used a disposable script to select 109 dry waypoints and steer from the authored starting point with normal owner commands. The full herd and survival simulation remained active. An initial direct run without using the kit ended after 68.93 meters when predators caught the owner. The successful run used the 15 starting rounds and covered 295.83 meters in 1,077 ticks (71.8 game seconds). At the finish the owner was 3.80 meters from the flag and had reached 58.43 meters of elevation. The route slowed below 5.49 m/s for 611 ticks, down to 1.65 m/s on the steepest climb. The uninterrupted run and another restored at tick 480 ended with matching digests on `6f604ad`. Repeating both with the projectile flight changes in `9004433` gave the same finish time and a new matching digest, `1dea058fd23907a87710706599863bc6679a393e3ace7e0b9c6f83252be1c3c1`. A human completion time remains unmeasured.

## Official exercise playthroughs

After the bank-turn fix in `f18294b`, six disposable scripts each started a fresh official challenge, selected Begin and submitted ordinary park commands with the viewer's price steps, loan sizes and terrain tools. All six reached `scenario_won` with `practice=false`. The final runs had no rejected commands or deaths. Each winning save passed `park verify`. The scripts used the headless game and advanced every tick, so the figures measure simulation time. The scripts did not edit conditions, set end states, add grants or submit scores.

| Exercise | Winning tick | Player actions and result |
| --- | ---: | --- |
| Red Ink | 7,200 | Sold the restaurant, idle labs, hatcheries, stations and workshop. Lowered the ticket to $360, food to $27, drinks to $15 and the three overpriced souvenirs to $65, $60 and $120. Added a feeder, restrooms, stands, a picnic area and two platforms. All eight animals survived. First-day income of $10,289 less $4,480 operating expenses gave $5,809 profit. The $40,000 demolition refunds and $10,500 construction bill affected cash only. |
| Fence Down | 315 | Closed the eight missing sections at tick 15 and held the enclosure for 20 seconds. In a second run, waiting until tick 150 let two animals get out. A gate at tick 170 let the jeeps bring both back and the exercise finished at tick 1,740. |
| The Long Walk | 5,070 | Laid one service road, linked the two guest areas to it with two short paths and built a depot and two stops. The 40 distinct riders accounted for 58 boardings. |
| Storm Season | 14,400 | Borrowed two $10,000 installments, upgraded both perimeters and added a workshop, two shelters, a drinks stand, a cleaning hut and a feeder. Four storms hit, the mechanics mended 29 sections and day three opened with 52 reviews averaging 4.99 stars and the herd contained. |
| Critics' Week | 11,145 | Cut the ticket to $250 and added Guest Services, two drinks stands, a restroom, a picnic area, two platforms and a statue. The first 30 reviews averaged five stars. |
| Apex Exhibit | 1,350 | Built a separate 16 × 20 cell high-security pen. Used six pond strokes, placed a livestock feeder, paid $34,000 to incubate and released the hatchling on tick 460. The goal held for 60 one-second evaluations. |

The early Red Ink runs exposed two animals unable to leave a pond near a fence. The first stayed at the bank until dying of thirst on tick 4,103. Correcting the turn and exit behavior kept the same layouts, starting roster and economy. The delayed Fence Down run also showed why a whole fence alone can leave the jeeps guarding sleeping animals outside. Objective now calls out the gate when the breach is closed but a dinosaur remains loose.

A temporary 900 × 580 HUD check read the rendered text of each exercise briefing and Objective panel. It checked day, cash, guest deaths and loss limits against the official definitions. The paused Fence Down display changed from eight gaps to zero immediately after a fence command, before any new dispatch cycle. The running timer then reported five of the required 20 seconds. The same check exercised the gate hint, two successful ranger returns and the final win.

## Choices made

Each exercise records its starting capital in its own catalog. The books balance without a startup receipt. Prebuilt lots are ready at tick zero. Initial parties arrive together without adding ticket sales to the new day's books. Apex Exhibit sponsors only the Tyrannosaurus embryo study, keeping the other genomes at their normal starting values.

In The Long Walk the original northern cross path went from −10 to +10 through both enclosures. Both the shipping fence check and the standalone terrain editor prohibit closing a fence across that path. The cross path ends at the public edges, −2 to +1, and the souvenir shop stands on the guest side. This keeps the pens intact while leaving long-distance shopping and sightseeing destinations for the bus challenge.

Last Patrol starts with 12 carnivores and a rifle holding five rounds with 55 spare. The tracker points to the nearest surviving carnivore. In The Tables Turn the hunter hides beside trees, shoots when the animal is in sight and runs when approached. The stray’s distant collar fix updates every six seconds. Settling takes six seconds, then the rangers take two minutes by default. The player’s pig and tyrannosaur use the living reserve rows for movement, food, water, health and nearby encounters.

## Viewer

The exercise briefing lists the conditions that can end a run. Objective adds the current numbers, including progress toward any required hold and the time an animal has been loose. The cash floor refers to the bank balance. An outstanding loan does not count toward this limit.

The title and opening briefing use the player’s current dart key. Edited islands count the live carnivores for Last Patrol and A Day in the Reeds. Timed pickup instructions follow the practice rules. The compass and clock convert distances to meters, yards or feet before rounding. A distant collar signal reports to the nearest 50 of the chosen unit, a close one to the nearest five.

The play HUD follows SurvivalHud and the editor follows DevBar. The scene host routes movement, mouse look, V, pause and title actions. With a controlled animal, G or primary click interacts. Stop and press X to eat or hold X for another mouthful. F and T both drink. On foot, F uses a nearby resource, T drinks, X eats, H bandages and L changes the light. V switches perspective.

With inventory closed, 1 selects the rifle, 2 the axe, 3 a carried spear and 4 selects dart ammunition for the rifle in Bring Home the Stray. Switching to darts takes 38 ticks. A lethal shot at Jessica ends the mission. The mouse wheel cycles tools and Q recalls the previous one. Hold secondary click to aim, use primary click to fire and press R to reload a partly empty rifle. E or I opens inventory, where 3 through 8 choose construction items. The camera, visibility tests, clock, personal best, compass and map all use fixed-step state. The profile holds the best time separately.

The editor freezes the simulation at tick zero. It uses the normal terrain, reserve and park placement tools. Start and goal buttons use open ground near the view center. The editor shows start and target coordinates. Jessica’s release flag is only visible while editing. Removing or clearing animals preserves the required subject. With no custom herd, playtest adds the mission's default population. Save and play stores the island before the playtest command resets the exercise budget, unlocks and prices. Practice status stays on the run. The scene host owns files, return to title and score submission.

## Authoring a practice

`447c36d` and `071567d` added the standalone [rules](../../engine/src/game/missions/scenarios/custom.zig), [profile files](../../engine/src/ui/management/designs.zig) and [form](../../engine/src/ui/management/designs_form.zig). The controls follow [Developer tools](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/ui/dev_tools.gd) and [DevEdits](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/dev_edits.gd). From Developer tools choose Details on an exercise or mission. Briefing edits the title, objective, description and lesson. Rules exposes the relevant conditions, ticket price, opening balance and limits for that challenge. A goal generated from the rules updates as its numbers change. An author's own goal keeps its wording until they choose Use goal from rules. Notes are private to the design.

Select a field to replace it, or use the arrows to edit in place. Tab advances, Enter accepts and Escape cancels. Ctrl+A and Ctrl+V also work, as do Command+A and Command+V. Save returns to the list. Save as new gives the draft its own number and copies its island, if any. Revert restores the original brief and layout. Deleting a copy leaves the other designs alone. Both ask for confirmation. Play edit and Edit island use the chosen version. Exercises and Missions list practice cards after the official cards. Practice awards and best times stay disabled across retries and exercise reloads.

The profile's `designs/` folder holds `<id>.json` and an optional `<id>.island`. Copies add a number, for example `summit.1.json` and `summit.1.island`. Only an enum and a number can select the path. The JSON contains the base challenge, variant number, text, notes and validated rules. A copy's edited terrain and residents are independent. On a later playtest, new money and ticket values take effect even on an island made with an earlier brief. The exercise save carries its playing rules and text, excluding author notes. The editor supports 48 additional copies alongside the eleven base edits.

## Tests

From `engine`, run `zig test -fno-llvm -OReleaseSafe --dep park -Mroot=scenario_test.zig -Mpark=../native/src/standalone.zig --test-filter "scenario "` for the controller and fixed-step checks.

The focused `scenario_test.zig` run passed all 27 entries, including every challenge start and goal. The checks use real park layouts and actors with selected end states set directly to avoid playing several complete years. They cover all four scheduled storms, distinct bus rider lifetimes over restart, four sides of high-security fencing, the eight-edge breach, a single failure notification and continued exercise play. The initial briefing blocks gameplay and time. Completed missions stop the clock.

After `cdd84b2`, the focused objective, collar, turning and editor checks passed. Summit Run places the player on the flag. Last Patrol puts each live target in view in turn and fires through the regular command path. It advances the gear clocks between shots with wildlife movement paused, checks all twelve kills and rejects the former instant interaction. The stray check removes incidental predators, misses once, verifies that an immediate second shot is rejected, advances the 38-tick equipment cooldown, then positions the player near Jessica. It lands the second dart and runs all 1,890 settling and pickup ticks across a checkpoint. The tyrannosaur check starts two meters from the runner, reloads on tick five and catches on tick six. Turning away before contact leaves the runner free. The pig check uses a movement command and advances the clock to the last tick of the day. These are controlled objective checks, so the measured times exclude a player’s search and travel.

Separate viewer checks exercised camera swaps, visibility, HUD geometry and input for all five missions. Editor checks exercised the bar, Save and play, start relocation, Begin and checkpoint reload on all eleven islands. The first run with the restored equipment exposed a Last Patrol load failure. The loader checked the ordinary reserve limit before reading the mission’s 55-round allowance. All eleven reloaded after the change in `7b991cb`.

A disposable 900 × 580 viewer check read the actual glyphs emitted to the HUD mesh. It verified that changing slot 4 to K updates the title and Begin dialog, including the best-time line. With inventory open that key selected a gate. With it closed the key selected darts, and a second immediate shot was rejected. The check fired and reloaded a partly empty rifle in all three human missions. It removed one animal in each of two practice islands, then read 11 and 31 carnivores in the respective briefings. A separate pass moved Jessica’s release point, checked the pennant mesh at the new cell and confirmed it vanished on play. The four missions with distance cues emitted both yard and foot labels after switching units. These checks cover UI geometry and commands independently of the full-window title test.

After `9004433`, a 900 × 580 HUD check read 38 m of visibility while standing and 89 ft when moving in a crouch. All six active warnings appeared together, including both bandage prompts after switching the key to K. Aiming on level ground limited diagonal movement to 1.1 m/s at the normal standing eye height of 1.65 m. A lethal impact on Jessica in tick one recorded one tick of elapsed time and the correct loss reason through a save and reload.

On the regular operations fixture a separate movement check entered 21 interiors, walked two ticks and exited to the recorded position without using the outdoor obstacle cache. On a flat test plot it checked a planted tree at 0.4 meters and a standing stone at 1.122 meters, then cleared the rock and verified that the next step passed freely. The owner driver, occupied shuttle, passenger wait and safari checks also passed.

The title's `--challenge-test` entered every level at 1280 × 720 and checked retry, saved Summit Run, renamed a copy, played it and deleted that copy without affecting the base edit. A separate check covered the 900 × 580 list, briefing and rule controls. The focused file tests exercised a 65-rider practice with a $12,345 opening balance and $540 ticket after cloning a Transit island, deleting the base edit and reloading a park save. A Summit practice with a one-second deadline expired without altering the original. The form tests cover invalid numbers, changing a generated objective, editing UTF-8 text, canceling and confirming deletion.

## Scope

The standalone editor uses the eleven existing challenge types, typed rules and live map tools. It does not interpret legacy scripts or import legacy parks. The title offers local edits and practice copies. A new type of victory condition still belongs in the shared scenario controller.

## Playing both animal missions from the briefing

Temporary drivers started both unedited seed 8 islands and used ordinary movement, feeding and interaction commands. Each run advanced one simulation tick at a time at 15 ticks per game second. No grants, teleports or clock changes were used.

- **A Day in the Reeds.** The pig grazed once and ran and swam about 51 meters northeast to open water near (152, 5). It survived an attack, recovered, reloaded at tick 3,600 and won at 7,200. Staying at the start led to death at tick 539.
- **The Tables Turn.** The tyrannosaur approached via (159, 133) or (112, 85), steered around obstacles, anticipated the moving ring and bit once when the crosshair confirmed reach. The hunter fired all 15 rounds and landed nine or seven hits respectively. Reloading during the first shot and again at tick 1,800 preserved both wins at ticks 3,855 and 4,311. A direct charge lost at tick 170.

A separate viewer check supplied the pig with 0.9 hunger at the start. Pressing T on dry ground gave a water prompt. After 31 simulation ticks of held eating, hunger was 0.8856 and the second mouthful had 1.933 seconds left. Starting to walk canceled it and the held key did not start another. The failure delay uses simulation ticks, so a held key over bare ground cannot generate a refusal on every frame.

## Completing the armed missions

These were controller-driven playthroughs on the regular layouts using the restored equipment and the posed skins in `6f9542f`. The controllers could see the live geometry and aim precisely. Their times show that the objectives are attainable with the actual supplies, movement, animals and timers. They are not estimates of player difficulty.

- In **Bring Home the Stray**, Jessica’s first collar fix was about 200 m away. The owner covered 219.4 m, drank once and fired at tick 450. The dart hit at 456. Jessica was down at 545 and the rescue finished at 2,345. All 95 animals were active. The first run had three darts left. A second spent three darts on misses before the fourth landed. A third reloaded the rifle from four loaded and ten spare to five and nine. The same commands replayed from a fresh briefing. A ReleaseSafe run saved at tick 453 while the fourth dart was in flight. The result after switching from one worker to four matched the uninterrupted run byte for byte. This is a simulator checkpoint. The viewer still disables mission saving. At 10 m the warning names Jessica. Waiting in place during sedation lost at tick 576. Backing away led to a win at tick 2,413.
- In **Last Patrol**, the twelve carnivores started free and the AI ran throughout. The controller followed the nearest marker, moved 343.34 m including swimming, used the steady control, fired 14 times and scored 12 hits. Two automatic reloads left one loaded and 45 spare. The mission finished at tick 1,688 with 49% health.

The short checks in `scenario_test.zig` isolate the timers, collisions and save boundary. They position the camera and isolate the waiting period. Those fixtures are separate from the playthroughs above.
