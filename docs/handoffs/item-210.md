# Head-on vehicles on a narrow path: one backs up

Status: done

Claude@cloud-standoff, December 21, 2026. Item-210. Matt said "Yes add" to this fix on December 21.

## Done

- `7d336a2`, `81022e7`, `7d1b47f`:
  - **`src/game/vehicles/vehicle_yield.zig`** (new) holds the logic.
  - **Hooks:**
    - `vehicle_travel.zig` `drive` starts a standoff and runs the reverse.
    - `vehicle_motion.zig` exports `canStep`.
    - `dispatch.zig` `route` clears a reverse when dispatch plans a new leg.
  - **Saved record:** `operation_records.zig` holds the optional per-crew record `yield` (OPS1 detail tag `BACK`), which `Actor.stop` clears. `operation_validation.zig` checks it.
- **How it works:**
  - **Trigger.** A crew held for 2 s, then once each whole second up to 11 s, looks for another crew vehicle that:
    - is stopped bumper to bumper in front of it (centers within the two half-lengths plus 1.5 m, laterally within the two half-widths plus 0.3 m);
    - faces it (headings dot below -0.5);
    - is in a driving phase;
    - has nobody standing in the gap between the two bumpers. A crowd in the gap is left to the existing creep rule.
  - **Way back.** For each of the pair, a breadth-first search runs from its cell:
    - straight back for the first two cells, then any side branch;
    - at most 24 cells (48 m);
    - it skips cells where a third vehicle stands.
    - It stops at the first cell whose center is at least half our length, plus the other's half width, plus 0.6 m from the other's remaining route, and where the body fits facing the way it came.
  - **Who backs up.**
    - The shorter way back reverses.
    - On a tie, the lower vehicle number reverses.
    - Buses and owner-driven vehicles never back up. If they are one of the pair, the other one backs up if it can.
  - **The reverse.**
    - Up to 2 m/s, at 0.6 m/s while the nose swings round a corner (1.5 rad/s).
    - Every step is swept against walls and gates, and it uses the road driver's traffic scan behind the vehicle. Pedestrians are asked to make way.
  - **Waiting.** The reverser waits at its spot until it is behind the other vehicle and clear of its body, or until the other has stopped driving. Then it plans its route again from where it stands.
  - **Giving up.** A reverse with no progress for 8 s, or a wait of 20 s, hands back the first wait, so the crew gives up through the old 12 s rule. The vehicle that was let through only has its give-up timer paused while the reverse makes progress.

## Measured

`0.5.0-dev`, cloud VM, Debug test build, acceptance scenario (two maintenance trucks on a 23-cell one-lane causeway, a 5-cell dead-end spur 3 cells from the eastbound truck's start):

| | Before | After |
|---|---|---|
| Outcome | both stop nose to nose, both give up after 12 s, crews walk | eastbound truck reverses 11 m and turns 6 m into the spur, westbound passes, both arrive |
| Time to both arrived | never | 318 ticks (21 s), reverse starts 2 s after they stop |
| Jammed case (a truck breaks down behind the reverser) | both give up at 12 s | one cycle of reverse, then give-up at tick 227 (15 s), no repeat |

## Choices made

These are my own choices. Matt has not confirmed them.

- **Spot rule.** A pull-aside spot is any cell off the other's route (spur, junction, side street), not a roadside parking spot. A two-lane stretch counts only if it is far enough from the other's line. On a road that never happens because the existing passing already handles it.
- **Buses never reverse.** A bus never reverses, however short its way back. It is 8 m long and the handoff worried about it backing far.
- **Corners.** The reverse moves in straight lines between cell centers while the nose turns at 1.5 rad/s, so a corner looks a little crab-like.
- **Resuming.** After waiting, the crew's motor is reset, as on any existing replan. The first driving tick aims the nose along the new route.
- **Wait timing.** The trigger waits 2 s, before the existing 3 to 4 s detour, because backing up a few meters beats a long detour.

## Tests

- **Vehicle tests:** 115 of 115 pass. The new ones are in `src/game/vehicles/traffic_test.zig`:
  - "drive parity opposing maintenance calls meet head on and one backs up": no overlap, both arrive, and a save and reload halfway back resumes the reverse unchanged.
  - "drive parity a reverse blocked from behind ends the standoff as before".
  - The vehicle tests are not reached by `zig build test`. To run them, temporarily add `_ = @import("game/vehicles/vehicle_route.zig"); _ = @import("game/vehicles/traffic_test.zig"); _ = @import("game/vehicles/vehicle_motion.zig");` to the test block in `src/unit.zig`, plus a `test-veh` step in `build.zig` with `.filters = &.{"vehicles"}`. Then run `zig build test-veh`. See [vehicle-long-detours](vehicle-long-detours.md).
- **Quick tier:** `tests/run_all.sh -q` gave ENGINE PASS at `7d336a2` and at `81022e7`. `7d1b47f` only narrows the bystander test in `between()`.
- **Independent reviews** (Claude subagents, read only):
  - **First review, `7d336a2`: changes needed.** It reproduced a livelock in which a reverse blocked from behind repeated forever. It also found:
    - a dispatch replan left a stale reverse;
    - buses were treated as not driving;
    - the wait ended late;
    - validation had gaps;
    - a crowd between two carts could start a reverse;
    - the search was quadratic.
    - All of these are fixed in `81022e7`.
  - **Second review, `81022e7`: ok with notes.** It confirmed all seven fixes, found no livelock in a further probe, found the replay and reload positions bit-identical in the first review's run, and found no determinism issue. `7d1b47f` applies its note about bystanders beside the cab.

## Left

- **A failed reverse never lets the other vehicle try.** If one side's way back is blocked, the pair gives up as before even when the other side could have backed up. The fix would be one more resolve with the failed side excluded.
- **A `.blocked` from a failed replan skips some bookkeeping.** When the replan after waiting fails, that `.blocked` returns without `drive`'s `trip_blocked` event and `stats.blocked`. Dispatch still interrupts the job.
- **Not exercised in a test:**
  - buses, rangers, medics, security or owner-driven vehicles in a standoff;
  - a reverse through a gate;
  - worker counts other than the default.
- **Not seen yet:**
  - the reverse has not been watched in the Godot frontend;
  - Matt has not seen it in game.
