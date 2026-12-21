# F uses, E drives every vehicle (item-192)

Status: done

Matt (2026-12-20): "Why is almost every action in park mode activated with the F key now? Shouldn't it be a mix of F and E? Also make sure that all vehicles are using the same key to start driving. There shouldn't be a separate key for entering the helicopter versus the bus."

## Done
- Audit: the bindings (`src/ui/bindings.zig`) and the key routing (`view.zig` `ownerKey`) already followed Matt's split of 2026-12-12 and 0.3.1: F (`use`) talks, enters, sits, orders and gets out; E (`drive`) takes the controls and, at the wheel, does the vehicle's job. E took every vehicle kind in a probe of the operations park.
- What the player saw: (1) a vehicle parked at its post had the building's door nearer, so the prompt read only "F Enter Ranger Station" and never named E; (2) a bus or safari jeep waiting for passengers read "F Ride along", so F got into the bus while E got into the helicopter.
- Fix in `src/game/player/interaction.zig`: the vehicle target is always `.drive` or `.fly` (the `.ride` target kind is gone): F talks to the crew, E takes it. `Target.wheel` names a vehicle in reach when F points at something else, and `promptKeys` adds "E Drive ..." / "E Fly ...". Passengers board at the bus stop or safari station with F, as in 0.3.1.

## Tests
- `zig build test` runs `src/game/player/key_split_test.zig` (reached through `drive_test.zig`): beside each of the seven vehicle kinds in the operations park, a bus waiting for passengers among them, the prompt starts with F and names "E Drive" or "E Fly", and E takes the controls. On this change: 1,352 of 1,354 passed; the other failure is `zig build test-inputdiff`, whose 15 differences are all Shift crouching in walk states (present before this change).
- `zig build test-inputdiff` reports wording differences only for the prompts changed here.

## Left
- 0.3.1's food stand had "E: go inside" beside "F: order". The engine has no food-stand interior, so that E action is absent.
