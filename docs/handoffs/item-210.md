# Head-on vehicles on a narrow path: one backs up

Status: open

Claude@cloud-p0912t, December 21, 2026. Matt said "Yes add" to this fix. Nothing is built yet. This note is a starting point for whoever claims item-210.

## The gap

When two vehicles meet head-on on a narrow path with no shoulder (a one-lane bridge, a shared footpath with no verge) and there is no other street, neither one reverses. Both stand still. After 3 to 4 seconds each tries `vehicle_route.detour`, which finds nothing. After 12 seconds both give up:

- Rangers, mechanics, medics and security get out and walk (`dispatch.interrupted`).
- A bus ends its run (`bus_driver.cancel`).

The fix Matt approved: the vehicle with the shorter way back reverses to the nearest spot where it can pull aside, waits there, and both go on.

## Where things are

- `src/game/vehicles/vehicle_motion.zig`: `Traffic.scan` (queueing and speed), `overtake` and `queue` (passing a parked vehicle on a two-lane road), `twoWay`, and passing on a shared path by the shoulder. Tests to copy from: "a shared path with no safe shoulder keeps a real obstruction" (a one-lane bridge fixture) and "maintenance drivers pass on a shared path and rejoin their routes".
- `src/game/vehicles/vehicle_travel.zig` `drive`: tracks `blocked_since`, re-plans once, calls `detour` after 3 to 4 seconds and gives up after 12 seconds.
- Garages already reverse a vehicle (`vehicle_garage.zig`, `vehicle_dock.zig`). Look there before writing a new reverse maneuver.
- Pull-aside spots: a cell where `roadside` allows a stop (`roadside.zig`), a two-lane stretch (`twoWay`), or a junction.

## Open questions for the implementer

- **Who reverses:** compare how far each one has to back up to its nearest pull-aside spot along its own path behind it. On a tie, use a stable rule such as the lower entity index, so replays stay the same.
- **Buses:** a bus may be too long to back up far. If its way back is long, let the other vehicle back up even when it has farther to go.
- **Saves:** if the backing state lasts across ticks, it has to be saved in the duty, with validation and restart covered.

This is a simulation change. Claim it with `--risk simulation` and get an independent review.

## Tests

None yet. Accept: a test where two vehicles meet on a one-lane bridge or path. One of them backs up to a pull-aside spot, both reach their goals, and they never overlap. The existing traffic tests still pass. The vehicle tests are not reached by `zig build test`; see [vehicle-long-detours](vehicle-long-detours.md) for how to run them.
