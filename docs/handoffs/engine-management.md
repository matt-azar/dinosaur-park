# Island tools and park management · item-88
Status: open

## Done
Codex@dellpc · December 16, 2026. Claimed in e39d14d and extended the icon bake claim in d35fc9b.

- 188438b connected all 27 existing landscape edits, sized brushes, drags, previews, a season and weather clock, sky, rain, drying foliage, the park report and three finance sheets.
- f0c80ce brought the shipping left strip, construction categories, input gestures, icons, compass and minimap shading back into the viewer. Added the ruler, map zoom, dinosaur list, guest rating distribution and shortcuts to opening requirements. 1527417 records the differences.
- fca7c79 joined adjacent bridge strips, kept the railings outside, followed the movement surface at each half cell and added eight treads per stair cell over roads. Shared model posts over water stand on piers. The no-model fence fallback raises the rails to the waterline.

## Measured
On dellpc the generated park on seed 12345, 128 cells, reaches tick 3320 with 7 dinosaurs, 24 staff, 9 guests, $42,302 cash and $210,000 debt. The Continue and Load digests matched the save, beginning c19df659e4ace817. The first dry day starts at tick 86400.

The [starter balance question](../concepts/park.md#ticket-price-and-the-rating) is still for Matt. Compare the same island and [operations plan](../../engine/examples/operations.json) to tick 86400. In a temporary copy only change the entrance price at tick 495 from 350 to 450. No other interventions. The ordinary plan at tick 3320 reproduced the preview checkpoint byte for byte.

| Price at opening | Day 3 operating profit | Day 7 cash | Day 12 cash | Admissions | Current rating at day 13 start |
| --- | ---: | ---: | ---: | ---: | ---: |
| $350 | −$2,352 | $18,303 | $17,736 | 487 | 0.8790 |
| $450 | $7,028 | $34,598 | $62,442 | 461 | 0.8444 |

Both owe $210,000. Operating profit excludes the $2,100 daily interest. A separate change to $450 **after** the player takes over at tick 3320 ended with $69,927. This is one deterministic scenario. The results don't establish an optimal fee. No defaults changed. Both opening-price outcomes are portable saves in the dellpc Zig Preview folder.

To repeat from the project root with the standalone CLI on PATH, use a new temporary folder. The command duration is relative to the initial tick.

```sh
work=$(mktemp -d)
park new 12345 128 --save "$work/seed"
for fee in 350 450; do
    sed "s/\"key\":\"entrance\",\"value\":350/\"key\":\"entrance\",\"value\":$fee/" engine/examples/operations.json > "$work/$fee.json"
    park commands "$work/seed" "$work/$fee.json" 86400 --save "$work/$fee.save" > "$work/$fee.log"
    park finance "$work/$fee.save"
    park visitors "$work/$fee.save" | sed -n '1,2p'
done
```

## Choices made
Matt clarified on December 16 that the shipping game is the baseline. Compare the same workflow in Godot first and document the benefit of a deliberate difference. A substantial improvement is welcome when supported. The UI still falls short of the shipping game and Matt deferred further UI work. See [engine changes](../engine-changes.md). Keep these gaps visible in the [inventory](../engine-parity.md).

Generated parks derive weather and rain from separate calls to park.rng.at. The GPU uploader references the existing park.map.Map type. The same park module still comes from native/src/standalone.zig. No changes to native/src/rng.zig, the module wiring, Zig 0.17.1, Godot or save data. No Geonomos migration or shared-code removal.

## Tests
Used focused Zig checks per Matt. 37 selected viewer, weather and transport checks passed, along with the guest route closure case. The SDL release build passed --title-test with the model pack and --ui-test on the first dry morning at 1280 × 720. The debug build also passed the 53 steps at 900 × 580. --edit-test on the seed changed the graph and terrain. Screenshots on dellpc are in ~/.cache/dinopark-agents/shots/item-88, including shipping-park, shipping-build, final-before, finalui-history and season-{bridge,storm,dry}. The weather pictures use the same camera at ticks 30600 and 133200.

## Left
Item 88 remains open. Continue with the unported mechanics in the map, buildings, decks and park rows. Compare bridge auto-planning in scripts/build_tool.gd, bulldozing and refund rules, gate motion, viewing decks, secondary building services, Welcome Center behavior and storm and illness effects against the shipping game. The viewer still requires separate tools for bridges and removals. Seasons are visual only. Current weather has no effect on demand, illness, plant growth or damage. Preserve the starter economy until Matt chooses a direction.

Leave further interface work for later. The journal and notifications still share session events. Detailed guest feedback, map overlays and several management windows are missing. Disabled icons show work still to port. Do not count the reference layout or an icon as a finished feature.
