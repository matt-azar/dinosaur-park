# Item 110 · Exercise and mission editor
Status: done

Codex@dellpc · December 17, 2026

## Done

- `ab242594` applies edited goals, initial cash, fees, storms, research and genomes. `d1d8d854` reads the shipping set of layout commands. `0c443d2a` validates and round-trips nested sections before applying edits.
- `3af9b745` supports mission herds, equipment and pickups. `5fb75a12` applies edited missions to copies of a saved island, including zero darts.
- `1d3c3547` adds section editing to Developer tools. `5ff92937` displays the active conditions throughout play. `381d5df7` supports a blank layout and long mission messages.
- `ca47607c` preserves multiline sections in the browser. See the [browser trial](engine-browser.md#exercise-editor).

## Using the editor

Choose **Developer tools** at the title, then **Details** on any of the six exercises or five missions. **Briefing** edits the public text. **Rules** adjusts numbers such as starting money, admission, day limits, flag radius and the ranger wait. **Data** shows the actual nested definitions as JSON. **Notes** keeps private author comments.

Click a line in Data to edit it. Arrows, Home, End, Page Up, Page Down and the wheel move within the section. Enter inserts a newline. Ctrl+A selects the section, Ctrl+C copies it, Ctrl+V pastes and Ctrl+Enter checks it. On a Mac use Command for the shortcuts. **Apply** updates the draft. Escape abandons the current field. **Reset** restores that section's template values. Rules controlled by a custom condition list link back to Data.

**Save as new** makes an independent practice copy. **Save** updates this practice. The original exercise or mission and its records remain available. **Edit island** opens the frozen landscape and **Save and play** runs it. A saved island normally takes precedence over the map recipe. Changing the seed, dimensions, exercise guests or layout in Data selects **Build from data**. The toggle can still return to **Use saved island**. The file is retained until explicitly replaced or reverted.

**Open folder** on desktop opens the current profile's `designs/` directory using SDL. On the web, **Copy design** copies the JSON document. **Copy text** copies just the active section on either platform. The browser edition can play up to 192 cells. Desktop also supports 256 and 384.

## Files and rules

The base template selects the challenge type. For example, `turnaround.1.json` is a Red Ink practice. A design includes its base, numeric variant, title, brief, goal, lesson, notes, quick rules and optional data sections. The adjacent `.island` file is a standalone editor checkpoint. Neither the title nor user-entered JSON can select a filesystem path. Text stays in owned buffers and a played exercise retains its definition in the save.

| Data section | Fields and behavior |
|---|---|
| Island | `cells`, `seed` and exercise `guests`. Parties arrive whole, so the count may pass the target by part of a group. An island without a working entrance starts empty. |
| Opening | `prices` by building or shop item, `unlock` with project IDs or `["all"]`, and `genome` by species. A decoded genome supplies the species' embryology study. |
| Layout | Ordered arrays using `kit`, `flat`, `entrance`, `path`, `road`, `fence`, `gap`, `pond`, `b` and `dino`. X is relative to the center column. Z is absolute. Dinosaur groups can specify count, growth and hunger. An empty array starts with bare terrain. |
| Goals | `win`, `lose` and `hold`. Every win condition must hold together. One loss ends play. The briefing and Objective panels show each test with current progress. |
| Storms | Each entry supplies day, fraction of that day, intensity and seconds. |
| Mission | `start_cell` and, for flags and strays, `goal_cell`. An empty array selects automatic placement. Summit terrain can be `summit` or `generated`. The authored map uses 192 cells. Generated summits use `summit_least`. Other settings include `stock`, `stray`, `name`, `stray_from`, `stray_to`, `darts`, `spare_rounds`, `animal` and `hunger` where applicable. The Tables Turn uses a dinosaur species ID. A Day in the Reeds accepts pig or goat. |
| Herd | Species counts for Last Patrol, The Tables Turn and A Day in the Reeds. On a saved island, changing the roster replaces the starting herd in the working copy. Text and supply changes preserve placed animals. |

The [conditions](../../engine/src/game/missions/scenarios/criteria.zig) cover profit, money, rating, containment, whole fences, distinct bus riders, day, a secure species, debt, guest deaths, time loose and a particular species escaping. The [mission settings](../../engine/src/game/missions/scenarios/expedition.zig) and [application code](../../engine/src/game/missions/mission_layout.zig) use the normal live animal and player systems. The reference definitions are in [Exercises](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/exercises.gd), [Missions](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/missions.gd), [DevEdits](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/dev_edits.gd) and the [shipping form](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/ui/dev_tools.gd).

## Choices made

Limits chosen for local authoring include 48 additional copies, 128 KiB per JSON document, 32 KiB per edited section, 16 KiB for the compact layout, 512 steps, 2 KiB for compact opening data, 16 storms, 16 goals and 16 losses. Goals support 128 distinct riders and 100 recent reviews. Initial guests and mission herd size are each bounded at 1,500. Available space, enclosure rules and usable building sites still apply. A stray's name allows 24 characters. The editor accepts 0–32 darts, 0–255 spare rounds and a 0–240 second ranger wait. Zero darts removes the tool. Authors can deliberately make an unwinnable practice.

## Measured

The focused suite passed 35 checks. A saved Red Ink practice presented six objectives and three risks across two pages, and the Objective screen still displayed the conditions after starting. In Chromium a 151-line layout survived pasting, copying, applying, saving and reopening.

## Tests

Use the checks in the [standalone build guide](../standalone-build.md) for the CPU suite. For a manual check, edit **Red Ink → Details → Data → Goals**, save a new copy, start it and check the objective and loss conditions. On the desktop, use the viewer's `--challenge-test` with a disposable profile.

- The CPU checks round-tripped all six layouts, all eleven templates and a maximum unsigned 64-bit seed. They rejected invalid types, non-finite numbers, unsupported sizes, oversized files, out-of-range coordinates and malformed JSON without overwriting the good draft.
- Tested real starts with 33 Deinonychus and zero spare rounds, a goat, a player-controlled Allosaurus, a named Edmontosaurus with 11 darts and a generated peak. Reopening a copied island changed its hero, start and herd while the original kept its markers and residents.
- A custom exercise placed a road, pond and young Triceratops, saved its island and met two simultaneous goals. A separate empty layout opened for construction.
- The isolated Linux Vulkan `--challenge-test` passed the six exercises and five missions, including Summit Run editing, applying a changed mission value in Data, copying, reopening and deleting the copy. A scratch viewer check used the same controls to create a Red Ink practice, display six live objectives and three risks across two pages, start it and reopen Objective.
- The SDK-free filtered Zig test build and a ReleaseSmall wasm32-wasi build passed. URI tests covered spaces, accents and reserved characters in POSIX and Windows folder paths. The desktop file manager itself was not launched. See the [browser handoff](engine-browser.md) for browser testing.

## Left

Check native clipboard and **Open folder** during Windows and Mac acceptance. The regular launcher and browser tests cover editing and playing a copy.
