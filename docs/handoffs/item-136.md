# Roadside service

Status: done

## Done

- 8fbe1983 routes building service calls to a curb, walks the employee to work and back, and saves both legs. The staff panel, Walk interactions and in-world poses track the employee.
- 19c59962 validates saved returns, checks a changed entrance before charging for work and keeps drivers aboard during traffic stops in active lanes.
- Related Walk changes include names and voice matching in 99889af0, productivity feedback in 31a6935b and switching from a moving bus to the map in 9d3ca5e5.

## Measured

The operations scenario completed all five dispatched jobs, seven tours and 259 boardings. One-thread and eight-thread runs produced identical logs and final checkpoints. A focused test saves on both walking legs, checks the truck remains stationary and verifies the same final digest and one repair bill.

## Choices made

- Rank curb cells by distance to the door, checking road connectivity, vehicle clearance, other parked vehicles and a walkable route. Bound the search at 4,096 driving states and 16 candidate stops.
- Employees can leave from a pedestrian-only post. A medic in that situation treats the patient at the scene. A road-based medic can escort a critical patient back to the buggy.
- Keep vehicle and order handles stable. The optional WALK record uses the existing operations detail format. A crew on foot owns the saved staff path until it returns.
- Animal recovery and fence work can still require off-road travel. A field vehicle can cross a pedestrian path.

## Workarounds

The operations fixture moves its clinic to the road to retain coverage of boarding and saving a patient in transit. A separate test uses the original path-only clinic.

## Tests

- `zig build test --summary all -j3` passed all nine steps, including 721 tests in the main suite.
- `zig build -j2` and `PARK_EXE="$PWD/zig-out/bin/park" tests/operations.sh` passed.
- The web target compiled with `-fno-emit-bin`. The graphical viewer was not run.

## Left

No outstanding automatic dispatch changes. The final review confirmed all three reported issues were fixed. Check queued edits on manual handback with the aircraft controls.
