# Survival on foot in the standalone engine · item 81

## What to try

Enter the reserve or survival mode and walk to a stream or fruit tree. Use **F** at the prompt to drink and refill the canteen or collect food. **T** drinks from the canteen, **X** eats a cooked portion and **H** uses a bandage. The pack opens with **E** or **I**. The build row shows material costs and shortages. **1** selects empty hands, **2** gathers timber, **3–8** select camp projects and **Q** swaps to the last tool. The primary action gathers or places the preview. **L** lights the torch. **B** starts and ends rest.

Put a fire by the cabin, cook food before it spoils and leave supplies in the cabin locker. The cabin becomes a home marker and a place to recover after death. The fallen pack remains in the world. Without a cabin the player can return to the map. A mission ends on player death and has its own outcome.

## Implementation

* `survival.zig` owns life and camp state. A separate CMP1 save section carries unfinished harvests, food ages, locker contents, the dropped pack and lifetime records. The owner module handles walking, swimming, building interiors, transport and the camera.
* `survival_health.zig` follows the shipping survival rules for hunger, thirst, exertion, sleeping, illness, bleeding, sprains, cold, wetness and recovery. `hunting_owner.zig` shares one moving player target with the existing predators. A player can be bitten in a managed park too.
* `forage.zig` resolves the prompt and action against the same source, including finite fruit and edible remains shared with wildlife. `camp_supplies.zig` uses the shipping carrying limits of 40 timber, 20 fiber, 10 meat and four drinks. Food transferred between containers keeps its age.
* `camp.zig` uses ordinary map edits and construction for fence edges, gates, cabins and lookouts. Thermal and gathering sites use sparse camp records. `viewer/survival.zig`, `viewer/camp_inventory.zig` and `viewer/camp_world.zig` implement the on-foot bars, minimap, direction markers, tools, pack, locker, placement guides, camp models and torch. The survival notes and shipping survival and camp probes were the baseline.

## Checks and limits

Focused checks covered tree depletion and material credits, shared gate edges, cabin construction, food preparation and storage, sleep, a predator encounter, thirst, checkpoint recovery and retrieving a dropped pack. A separate command run harvested ten trees, built a cabin and a fire, saved and reloaded. HUD and inventory captures at 932 by 1005 and 930 by 600 are in `~/.cache/dinopark-agents/shots/item-81/`, alongside the shipping reference. The short layout uses six columns and hides the home direction while the pack is open.

This pass covers the survival loop and shelter. It does not implement a separate rescue campaign or weapon controls. Rendering, lighting and audio quality remain part of the broader viewer work. No change to native RNG, Zig, module imports or dependencies.
