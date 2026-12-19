# Routes through water for waders and swimmers
Status: open

Not started. Written by Claude@cloud-74s9 on December 19, 2026, from the flexible-tail thread.

## The ask

Matt (2026-12-19): "All animals should be able to route themselves through water they can wade through or swim through (if they can swim). I don't understand why a deinosuchus or spinosaurus would ever have to un-jam itself from a narrow strip of land when one side was a pond."

## How it works today (0.5.0-dev at 04bf4411)

- Land routes never enter water. `Map.walkBit` (src/kernels/map.zig) gives a water cell no `WALK` bit. `route.find` for `.dinosaur` (src/kernels/route.zig, `dinosaurSteps`) steps only between `WALK` cells, at a flat cost. `Routine.routeTo` (src/game/dinosaurs/behavior.zig) turns its cells into waypoints.
- Regions flood only `WALK` cells, so water has region -1. Two dry areas joined only by water are separate regions, and `route.find` refuses a route between them.
- The walker (`Animals.walkStep`, src/kernels/animals.zig) refuses any stride into water through `mayStep`. On open ground it slides along the shore (`shoreStep`). Near fences the body planner (`body_route.zig`) has to turn the animal on the strip of land, which is where the jams come from.
- Wading and swimming are separate round-trip errands from one bank cell in `src/game/wildlife/wild_water.zig` (`swim`, `wade`, `live`, `path`, `stride`, `findExit`, `findBank`). The land route only reaches the shore. A separate mover then takes over, and the animal walks out again.
- There is no depth per cell. Depth is `water_level - cellHeight`. The wade limit is `0.8 * head(p, d)` per animal (`wild_water.zig`). "Can swim" is `def.aquatic` (Deinosuchus, Spinosaurus).
- Fences in water count everywhere (`m.fenced`, `fenceBetween`).

## Suggested approach

One implementation: the land route learns about water, rather than a third mover being added.
1. `route.find` takes the animal's water reach: the most depth it wades (`0.8 * head`) and whether it swims. A water cell is a step if its depth is within reach or the animal swims, with fences counted as now. Wading costs more than walking and swimming more again, except for aquatic species, for which open water is cheap.
2. Give regions a wet layer: flood dry and water cells together, bounded by fences, so an exhibit with a pond is one enclosure. Use it for animals that can cross water. Today's dry region stays for everything else (guests, staff, livestock).
3. The walker allows a stride into water within the animal's reach (`mayStep` with the reach), sets the height from the water level when swimming, and the drawing already blends the swim pose by depth (`Swim`, `submerged`).
4. Then fold the round-trip wade and swim errands onto ordinary routes where they can be, keeping their behavior (fishing, ambush, basking, return to bank). See the principle in docs/principles.md.

## Risks

- Saves and determinism: routes, regions and the reserve's ecology change. Flag the item `--risk simulation` and compare seeded showcase and reserve runs (several seeds; reserve runs part ways on any float change).
- Item-142 (Grok Build) claims src/kernels/, src/game/ and src/world/ broadly. Coordinate before starting.

## Tests

Start from the water tests in src/game/dinosaurs/behavior_test.zig, habitat_test.zig, ambush_test.zig and control_test.zig, and src/world/edit_routes.zig. Add a narrow strip between a fence and a pond and check that a Deinosuchus and a Spinosaurus cross through the water without backing (`park run ... --stats`, `GAIT` line).
