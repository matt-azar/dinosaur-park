# Storm Shelter interior

Status: open

Matt, 2026-12-20: "The weather shelter needs an interior." item-201.

## Done

- `assets/standalone/rooms/room_shelter.glb`, written by `tools/environment/shelter_room.py` (run it again after editing; no fal, no Blender). A 6.4 x 5.6 m room, 3 m high, in the exterior's colors: cream plaster walls over a green dado, concrete floor, the teal door on the +Z wall with a hazard band above it, two windows a side showing a gray storm sky, wooden benches along both side walls, steel shelving on the back wall with water jugs, blankets, a first aid box, a radio, ration boxes and lanterns, rain ponchos and a fire extinguisher by the door, a glazed cupola well and two pendant lamps. About 1,900 triangles, one draw.
- `data/rooms.zig` `shelter` layout: collision blocks for the benches, shelving, crates and door-side kit, two supply crates and an island map as fixtures, two lights, 10 bench seats and 4 standing spots as `.shelter` places, a "sit down for a while" use on the west bench, no staff. `find("shelter")` turns the owner's "Take shelter" prompt into "Enter Storm Shelter", as for every other room.
- `assets/standalone/embedded.json` lists `room_shelter`, and `data/rooms.dpz` is rebuilt (`python3 data/models.py rebuild`).
- Guests (`src/game/visitors/visitor_service.zig`): a party sent to a Storm Shelter now queues, goes inside for 10 s (hidden outside, shown on the benches when the owner is in the room) and comes out with the same +0.15 energy, free. Before, it stood visible at the door for 10 s. The same path the hotel lobby already used for `.shelter`. Capacity 14, one per place in the room (the default for a 2 x 2 lot was 8).
- Counts of rooms in `src/game/survival/field_park_test.zig` (24) and `tools/comparison/interiors.zig` (24), and the storm test in `src/game/visitors/visitor_test.zig` follows the new queue and serve steps.

## Choices made (not confirmed by Matt)

- No attendant: the shelter is unstaffed, as before.
- Capacity 14. A full shelter makes later parties queue in the rain and they may give up after 30 s like any queue.
- The 0.3.1 reference had no shelter room (guests stood by it). This is a new feature, recorded in `docs/engine-changes.md`.

## Tests

- `zig build test`
- `tests/run_all.sh -q`
- Picture: `tools/godot.sh --showcase --rebuild --xvfb --size 1280x720 --shots DIR --views views.json` with a view `{"name": "shelter", "room": "shelter"}`.

## Left

- Matt's look in game.
