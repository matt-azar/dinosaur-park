# Storm Shelter interior

Status: done

Matt, 2026-12-20: "The weather shelter needs an interior." item-201.

## Done

- `assets/standalone/rooms/room_shelter.glb`, written by `tools/environment/shelter_room.py` (run it again after editing; no fal, no Blender). A 6.4 x 5.6 m room, 3 m high, in the exterior's colors: cream plaster walls over a green dado, concrete floor, the teal door on the +Z wall with a hazard band above it, two windows a side showing a gray storm sky, wooden benches along both side walls, steel shelving on the back wall with water jugs, blankets, a first aid box, a radio, ration boxes and lanterns, rain ponchos and a fire extinguisher by the door, a glazed cupola well and two pendant lamps. About 1,900 triangles, one draw.
- `data/rooms.zig` `shelter` layout: collision blocks for the benches, shelving, crates and door-side kit, two supply crates and an island map as fixtures, two lights, 10 bench seats and 4 standing spots as `.shelter` places, a "sit down for a while" use on the west bench, no staff. `find("shelter")` turns the owner's "Take shelter" prompt into "Enter Storm Shelter", as for every other room.
- `assets/standalone/embedded.json` lists `room_shelter`, and `data/rooms.dpz` is rebuilt (`python3 data/models.py rebuild`).
- Guests (`src/game/visitors/visitor_service.zig`): a party sent to a Storm Shelter now queues, goes inside for 10 s (hidden outside, shown on the benches when the owner is in the room) and comes out with the same +0.15 energy, free. Before, it stood visible at the door for 10 s. The same path the hotel lobby already used for `.shelter`. Capacity 14, one per place in the room (the default for a 2 x 2 lot was 8).
- Counts of rooms in `src/game/survival/field_park_test.zig` (24) and `tools/comparison/interiors.zig` (24), and the storm test in `src/game/visitors/visitor_test.zig` follows the new queue and serve steps.

## Choices made (not confirmed by Matt)

- No attendant: the shelter is unstaffed, as before.
- Capacity 14. A line for shelter waits up to 300 s (other lines give up after 30 s): it stands within the shelter's 22 m cover, and `refuge()` would only send a party that gave up back to the same door (review finding).
- The 0.3.1 reference had no shelter room (guests stood by it). This is a new feature, recorded in `docs/engine-changes.md`.

## Review

Independent read-only review by a Claude subagent at 8f1a6edd: no blockers. Medium: a full shelter's 30 s line timeout made parties loop back (fixed with the 300 s wait). Low, left: a shelter line timeout would show the shared "queue" complaint text, and the inspector shows the shelter as busy while guests are inside. Saves, determinism, free price and the room's walkable places checked fine.

## Tests

- `zig build test`
- `tests/run_all.sh -q`
- Ran: `zig build test` and `tests/run_all.sh -q` (ENGINE PASS) at 8f1a6edd, `zig build test` again after the wait fix.
- Picture (project files `agent-shots/2026-12-20-shelter-interior/inside.png`): `tools/godot.sh --showcase --rebuild --xvfb --size 1280x720 --shots DIR --views views.json` with a view `{"name": "shelter", "room": "shelter"}`.

## Left

- Matt's look in game.
