# Emergency dispatch in Dinosaur Park 0.4.0-beta.1
Status: open

## Done
Reproduced the Showcase Park incident, traced each order, restored interrupted repairs and separated active rescues from unanswered calls.

## Measured
At tick 154226 the earlier run had closed 20 of 64 gaps. Ten rescue and five repair orders were recorded as expired. Four of the rescue targets had died and six were under guard.

## Choices made
Keep the response deadline running while waiting for a crew or traveling to a call. Restore 0.3.1's off-road repair fallback when an outbound trip is interrupted. Protect residents at the actual edit. Exclude an empty safari jeep parked at its station using the same check as other parked vehicles.

## Tests
Focused Zig tests passed. Comparing complete replays and a checkpoint during the emergency.

## Left
Complete independent review and verify the extended run.
