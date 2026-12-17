# Survival on foot in the standalone engine · items 81 and 88
Status: done

## What to try

Enter the reserve or survival mode and walk to a stream or fruit tree. With the default controls, use **F** at the prompt to drink and refill the canteen or collect food. **T** drinks from the canteen, **X** eats cooked food first and raw food if needed, and **H** uses a bandage. **L** lights the torch and **B** starts and ends rest.

**1** equips the rifle and **2** the axe. **R** reloads from the pack. Open the pack with **E** or **I**. Craft a spear with two wood and one fiber, then select it with **3**. Right-click throws it. **F** retrieves it. The wheel cycles the equipment and **Q** switches back. The six building projects are on the inventory's bottom row. Click one or use **3–8** while the inventory is open, then right-click to place it. In Bring Home the Stray, **4** outside the inventory selects Jessica's darts without using one.

**Ctrl** or **Caps Lock** toggles running, including in missions. Press either key while crouching or prone to stand up and run. **C** toggles crouching, **Z** toggles prone, and **Shift** crouches temporarily from standing. **Space** stands up from a low stance and jumps from standing. These controls use the bindings in Settings.

Put a fire by the cabin, cook food before it spoils and leave supplies in the cabin locker. At the cabin threshold **F** enters the cabin. If the fire is close enough for cooking or refueling, the prompt offers that first. The cabin becomes a home marker and a place to recover after death. The fallen pack remains in the world. Without a cabin the player can return to the map. A mission ends on player death and has its own outcome.

## The abandoned research station

Start a fresh reserve or survival island to find the ruins. Follow the relay marker up the hill to read the wall card. Use **F** at a door to open a crate, then search the ruin. Labs, bunkhouses, sheds and wrecks can hold a battery, handset, tuning coil or antenna lead. A search reaches 2.2 m. The shipping stations, note order and rescue timings are the baseline. Each crate holds four to nine rounds. Carry up to 40 spare rounds. A partially emptied crate keeps its remainder.

Use **J** to page through papers in discovery order, then close the last one. A paper also closes after 40 simulated seconds or once you walk over 4 m away. The Journal saves each first discovery with its time. The 16 regular pages from `assets/outpost/notes.json` fill searchable sites from nearest to farthest from the original landing. Smaller islands have fewer sites and therefore a shorter story. The mechanic’s note on the workbench and the relay wall card are the two site-specific entries. `survival_notes.zig` holds all 18 original entries, including Lund’s full supply list.

At the garage, walk through the open bay. Search the workbench, the boxes by the back wall and the crate by the door. Approach within 3.2 m of the truck, press **F** to fit the three parts and press **F** again to drive. Use **WASD**, come to a stop and press **F** to get out. The saved truck uses a normal vehicle handle without a driver on payroll. Its collision checks allow passage through its own open bay and keep the side and rear walls solid. The first-person view hides the opaque truck body around the driver.

Take the four radio parts to the relay. After the call, allow 120 simulated seconds for the coast station and 31 for the helicopter approach. The helicopter waits four minutes. Walk within 7 m of it and press **F** to board. A missed pickup leaves the parts in place for another call. Boarding returns you to the map, records the rescue time and resets the supplies, radio search and truck for the next attempt. The Journal and your camp stay on the island.

## Implementation

* `survival.zig` owns life and camp state. A separate CMP1 save section carries unfinished harvests, food ages, locker contents, the dropped pack and lifetime records. The owner module handles walking, swimming, building interiors, transport and the camera.
* `survival_health.zig` follows the shipping survival rules for hunger, thirst, exertion, sleeping, illness, bleeding, sprains, cold, wetness and recovery. `hunting_owner.zig` shares one moving player target with the existing predators. A player can be bitten in a managed park too.
* `forage.zig` resolves the prompt and action against the same source, including finite fruit and edible remains shared with wildlife. `camp_supplies.zig` uses the shipping carrying limits of 40 timber, 20 fiber, 10 meat and four drinks. Food transferred between containers keeps its age.
* `camp.zig` uses ordinary map edits and construction for fence edges, gates, cabins and lookouts. Thermal and gathering sites use sparse camp records. `viewer/survival.zig`, `viewer/camp_inventory.zig` and `viewer/camp_world.zig` implement the on-foot bars, minimap, direction markers, tools, pack, locker, placement guides, camp models and torch. The survival notes and shipping survival and camp probes were the baseline.
* `island.start` runs `survival_sites.zig` before founding herds on new reserve and survival maps. Existing islands and authored missions skip generation. The relay goes on high ground in the landing region, with a nearby level pad or the walkable rim on a narrow summit. A seeded pass targets 4 to 12 main ruins, optional neighboring tanks, sheds and wrecks, and a garage with a clear apron where it fits. Trees overgrow the sites while leaving entrances and the landing pad clear. One part goes in each quarter of the searchable sites ordered by distance. A single map draft commits only if all four parts fit.
* `survival_outpost.zig` and `survival_truck.zig` use the optional POST extension of CMP1. Reload checks the linked lots, garage vehicle, journal order and flight timers. The viewer’s `survival_outpost.zig` supplies the paper, compass and map markers, radio feedback, crates and approaching aircraft.
* The original supply crate is in `engine/data/outpost.dpz` with SHA-256 `eef2beaefd6012c1c4a9107706a89739ca43d5359d6369b3e67b93aa0c2f25a8`. Repeat the three [original art conversion steps](engine-wildlife.md#original-art-conversion) with `assets/environment/supply_crate.res` as the only source and `outpost` as both staging subdirectory and pack name. The uncompressed pack is 542,920 bytes. The prefixed compressed pack is 497,320 bytes.

## Quick checks

```sh
park new 1002 128 --mode reserve --stock empty --save reserve.save
park survival reserve.save
park verify reserve.save
```

On this seed the garage entrance is cell (56, 40), world (113, 81). Walk through the bay, recover all three parts and take the truck out. Save and reload while moving, then stop and exit. From the fresh save, visit the six searchable ruins, then the relay at cell (100, 103). Save after calling, reload, wait for the pickup at (90, 115) and board. Check for seven retained journal entries, one rescue and zero radio parts. The command trial used separate save branches for those two routes, moving the owner between search sites via the map.

To check the missed flight and retry quickly, run this from `engine/`.

```sh
zig test -fno-llvm --dep park -Mroot=wildlife.zig -Mpark=../native/src/standalone.zig --test-filter 'survival reserve'
```

Fresh islands of sizes 128, 192, 256 and 384 survived checkpoint verification. The full 256 map (seed 1002) still had 1,104 dinosaurs and 396 livestock at tick 900. Views of the garage, cabin prompts, relay, helicopter and truck camera are under `~/.cache/dinopark-agents/shots/item-92/` as `garage1.png`, `nova1.png`, `relay1.png`, `radio1.png` and `truckmotion3.png`.

## Other checks and limits

Focused checks covered tree depletion and material credits, shared gate edges, cabin construction, food preparation and storage, sleep, a predator encounter, thirst, checkpoint recovery and retrieving a dropped pack. A separate command run harvested ten trees, built a cabin and a fire, saved and reloaded. HUD and inventory captures at 932 by 1005 and 930 by 600 are in `~/.cache/dinopark-agents/shots/item-81/`, alongside the shipping reference. The short layout uses six columns and hides the home direction while the pack is open.

The equipment check threw and recovered a crafted spear, reloaded a checkpoint during its flight and a partial rifle reload, and verified that a wild goat became a harvestable carcass. The station check filled a pack to its limit and collected only the balance after restoring the checkpoint. The focus is game state, including the current and previous life and personal best. See `fd3f5a8`, `8c04c0c`, `cdd84b2` and `ff6e4f8`.

Rifle rounds and darts now fly through the simulation. Launch and impact are separate events. A thrown spear also travels through the simulation and its position persists. `engine/data/camp.dpz` contains the project’s own equipment and snare art and opens in `engine/data/models.py`. No change to native RNG, Zig, module imports or dependencies.

An isolated viewer run exercised the walking toggles, crouch, standing before a jump, pack-only building shortcuts, mouse buttons, fractional wheel input and tool swapping. See `keyshort.png` at 930 by 600 and `keyproject.png` at 1280 by 720 in `~/.cache/dinopark-agents/shots/item-92/`.
## Camp safety and tracks

A camp gate can go on a bare edge or replace a fence for three wood. The pack and placement view explain shortages and blocked sites. The command refuses a second gate, leaving the pack unchanged.

At night a Deinonychus pack that notices the owner will circle a nearby lit fire. Each animal joins from its side and checks neighboring destinations for a route to the 13 m ring. The warning changes as the fire runs out. Ordinary hunters stay off the owner under fire protection. Very hungry animals can still approach. In the park, a guard within 12 m protects the owner, as in `Guard.SHIELD`.

Tracks appear on dry ground in parks, reserves and human missions. The nearest print within 1.8 m identifies its species, freshness and heading. In a reserve, injuries during natural animal combat can also leave a visual trail. Tracks have no effect on damage or future animal decisions. They fade over 360 simulated seconds and disappear on reload, matching the temporary marks in `scripts/world/tracks.gd`. The engine samples nearby animals every five fixed ticks and retains at most 900 marks. Two triangles per mark carry the shape, opacity and local coordinates for `viewer/shaders/tracks.glsl`.

The focused camp check verifies the fence conversion and duplicate gate refusal. The night check covers a circling raptor, a legible track, pursuit when the fire expires and cleanup of old tracks. `~/.cache/dinopark-agents/shots/item-92/trackring3.png` shows two of the five raptors circling a camp in a test reserve at tick 7,294.

### Equipment presentation

The rifle uses the supplied `camp/rifle_iron` model. Its brass bead and rear notch line up as the owner raises it to the eye. Recoil, bolt travel, reload tilt and the jolt for each round follow `scripts/entities/rifle.gd`. The first-person camera uses the same sway as the simulation. The held model narrows the view to 1.35× over about 0.22 seconds. The helicopter and handheld kit share the white contact mark, larger red kill mark and head-shot emphasis from `scripts/ui/hit_marker.gd`. Directional bites, dust and splashes are temporary visual effects.

A focused audio check exercised a rejected second shot, the 38-tick dart chamber, delayed contact sounds and bolt and reload cues. A temporary viewer check on reserve seed 12345 used the supplied models and captured ready, aim, launch, cycling and reload states. A separate synthetic head-shot event tested the larger red confirmation. Drawing through the raised sights left the simulation digest unchanged.

## Motion and contact

`9004433` separates launch, flight and impact. The simulation stores a round and a dart independently, including their positions, velocity and remaining range. The owner can change equipment while one is moving. Selecting darts starts a 38-tick chamber cycle. The simulation rejects a second shot during the cycle. Wounds, leg injuries, defense of young and the response to campfires use the same wildlife state in every mode. See [wildlife](engine-wildlife.md) and the [complete mission runs](engine-scenarios.md).

`6f9542f` uses the triangles and weights from the original twelve GLBs and the Quetzalcoatlus flight mesh. Rebuild the collision pack with `python3 engine/data/targets.py` and compare it with `--check`. It needs Python’s standard library, the model sources and the standalone wing pack. Both programs embed the result and use the existing rig and pose functions without a GPU dependency in the simulator.

The contact check uses the current skin, including gaps between parts of the model. The game keeps a 15 Hz animation clock for up to 24 animals near the owner or the sight line. That set and its motion survive a checkpoint. For other animals the simulation samples the current activity from a settled pose. A distant edge can therefore differ slightly from an interpolated picture. The earlier version used coarse volumes and an immediate hit. The shipping version uses fitted slices of the model and a ball for airborne animals. This is the deliberate difference recorded in [engine changes](../engine-changes.md).

## Cabin inventory and survival records

Inside a cabin press **E** to see the locker beside the pack. At narrow widths use the **Cabin locker** tab. Right-click a wood or meat stack in the pack to store exactly that stack. Clicking a quantity in the locker moves up to ten wood or five meat, subject to carrying limits. The single-item buttons also handle fiber and bandages.

**Store all** and **Take all** move wood, raw meat and cooked meat in that order. Raw and cooked portions share ten spaces. These shortcuts use the same validated stash and take commands as one-item transfers. Mixing portions preserves the weighted average age. The stack sizes and order follow `scripts/ui/hud.gd` and `scripts/entities/camp.gd`.

The inventory shows dropped wood and meat and the longest successful shot across lives. As in `Survival.note_kill`, direct kills measure the distance between the owner and animal at contact. The optional `SHOT` record follows `GEAR` and precedes `POSE` in the camp section. A missing record means zero. The wheel leaves the held tool alone while using the iron sights.

The focused camp and equipment checks covered a full pack, partial withdrawals, food age, a successful hunt, and saves with and without a distance record. A temporary cabin run stored the last three wood from a pack of 33, moved the rest in bulk, withdrew stacks of ten wood and five cooked meat, then took the remainder and recovered the original pack exactly.
