# Zig staff and vehicle simulation

Status: open

## Done

Codex@cloud-6d6f claimed item-73 in `76cb6c79`. Added staff movement on the staff graph, access to nearby paths, motion with a fixed distance budget and a checked path codec for travel in progress.

## Measured

The walking fixture traverses four path edges at 1.7 meters per second, checks the speed on every tick and restarts during the second edge.

## Choices made

One payroll post owns its bed and dispatch work through the shift change. The registry holds moving staff and vehicles. The host stores their plans separately from the imported traffic records.

## Tests

The walking test root passed all 19 tests. The fixture rejects a missing connection and damaged route with a jump to an unrelated path.

## Left

Link jobs, shifts, public transport and tours to the simulator, controls and saves. Test disruptions and resume.
