# Island tools and park management · item-88
Status: open

## Done
Codex@dellpc · December 16, 2026. Claimed in e39d14d and extended the icon bake claim in d35fc9b.

- 188438b connected all 27 existing landscape edits, sized brushes, drags, previews, a season and weather clock, sky, rain, drying foliage, the park report and three finance sheets.
- f0c80ce brought the shipping left strip, construction categories, input gestures, icons, compass and minimap shading back into the viewer. Added the ruler, map zoom, dinosaur list, guest rating distribution and shortcuts to opening requirements. 1527417 records the differences.
- fca7c79 joined adjacent bridge strips, kept the railings outside, followed the movement surface at each half cell and added eight treads per stair cell over roads. Shared model posts over water stand on piers. The no-model fence fallback raises the rails to the waterline.
- 941c167 removed all six price overrides from the [staffed park setup](../../engine/examples/operations.json). New park and Staffed park now both inherit the shipping catalog. The title check flags any future override during setup.

- 4b84660 connected the existing drag input to BuildTool-style line planning, including straight spans, ragged banks, stairs, level crossings, width, billing and the tour midline. Added an area bulldozer command and blocked entrance demolition. No layout changes.
- c0f44e2 applied the shipping rain threshold, arrival factors, hurry flag, shelter radius, free lobby visits and weather penalty. A sparse WET1 tail in VIS1 preserves exposure per active slot. Older parks load dry. The Grand Garden now offers its secondary rest service.

## Measured
On dellpc the generated park on seed 12345, 128 cells, reaches tick 3320 with 7 dinosaurs, 25 staff, 9 guests, $41,902 cash and $210,000 debt. The packaged starter, Continue and Load digests matched the generated park, beginning faa1f8009d04c202. The first dry day starts at tick 86400.

The two starting parks have identical `park prices` output. Admission is $300 for adults, $150 for children and $225 for seniors. All 14 other prices match the catalog, including the safari ($50), balloon ride ($60), fossil museum ($30), plush dinosaur ($50) and resort ($250). See [Game](../../scripts/game.gd) and the [catalog export](../../engine/data/export.py). Player price changes belong to the saved park.

## Choices made
Matt clarified on December 16 that the shipping game is the baseline. Compare the same workflow in Godot first and document the benefit of a deliberate difference. A substantial improvement is welcome when supported. The UI still falls short of the shipping game and Matt deferred further UI work. See [engine changes](../engine-changes.md). Keep these gaps visible in the [inventory](../engine-parity.md).

Generated parks derive weather and rain from separate calls to park.rng.at. The GPU uploader references the existing park.map.Map type. The same park module still comes from native/src/standalone.zig. No changes to native/src/rng.zig, the module wiring, Zig 0.17.1, Godot or save data. No Geonomos migration or shared-code removal.

## Tests
Used focused Zig checks per Matt. 37 selected viewer, weather and transport checks passed, along with the guest route closure case. The SDL release build passed --title-test with the model pack and --ui-test on the first dry morning at 1280 × 720. The debug build also passed the 53 steps at 900 × 580. --edit-test on the seed changed the graph and terrain. Screenshots on dellpc are in ~/.cache/dinopark-agents/shots/item-88, including shipping-park, shipping-build, final-before, finalui-history and season-{bridge,storm,dry}. The weather pictures use the same camera at ticks 30600 and 133200.

After the price fix, `python3 engine/data/export.py --check`, 19 focused Zig tests, `engine/operations.sh --viewer`, ReleaseSafe `--title-test` and the 53 steps of `--ui-test` passed. The operations script interrupts the first eligible departure and checks refunds for every party against the fare paid at boarding. The updated 1280 × 720 pictures use the priced and pricedui prefixes.

The map checks cover both directions over a ragged bank for all three widths, elevation over roads, a fallback at a blocked stair, a corner over water, an unaffordable drag, the $5,900 price of a four-lane crossing with approaches, bridge removal, bollard priority, manual gate cleanup and a closed entrance.

## Left
Item 88 remains open. Continue with the unported mechanics in the map, buildings, decks and park rows. Compare gate motion, viewing decks, secondary building services, Welcome Center behavior and storm and illness effects against the shipping game. The viewer still offers the manual bridge and removal tools. The general bulldozer and two-leg line commands are available to scripts. The viewer keeps straight drags until the UI pass. Storm demand, shelter and guest exposure are active. Weather effects on illness, plant growth and damage remain.

Leave further interface work for later. The journal and notifications still share session events. Detailed guest feedback, map overlays and several management windows are missing. Disabled icons show work still to port. Do not count the reference layout or an icon as a finished feature.
