# Maintenance truck routing on mjapc
Status: open

## Done
Claim 36de2d46. Item-142 landed the clearance filter, exit cache, turn table and turn memo in 0b54e3e4 while we were investigating the same hot path. Test that implementation on dev at d54316e0 (Dinosaur Park v0.4.0-beta.1). Leave vehicle and kernel files with their owners. Added tools/standalone/pacing/trucks.py to generate an isolated comparison build.

## Measured
The first four one-thread replays of the Stage 5 Showcase save all dispatched at 90,330 and 91,200 and returned at 90,681 and 91,231. All route hashes, parking choices, expansion counts and the simulation digest at 91,678 matched. Timing runs pending.

## Choices made
Switch only maintenance searches between the previous algorithm from 5b851230, the integrated solver, and two coarser sweeps of that solver. Keep the driver and other callers at the original collision sampling interval in every run.

## Workarounds
Use git archive for each experiment. This isolates timing and artificial changes from shared gameplay files.

## Tests
Ran python3 tools/standalone/pacing/trucks.py "$scratch" --revision d54316e0 and built src/measure.zig with Zig 0.17.1 ReleaseFast -fno-llvm. Replayed with --threads 1 --warmup 2 --ticks 1450 for TRUCK_MODE old, exact, double and triple. These are smoke checks only.

## Left
Check more wall positions, compare LLVM headless and live timings and document the collision tradeoff. Obtain an independent review of the evidence.
