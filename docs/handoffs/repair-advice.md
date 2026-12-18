# Dave’s contractor recommendations in Dinosaur Park 0.4.0-beta.1
Status: open

## Done
Share repair eligibility across Dave’s recommendations, direct answers and live message cards. Keep his rounds intact. Stale clicks recheck the active repair list.

## Measured
On the same Showcase Park starter Dave previously offered four $600 repairs for buildings within reach of maintenance. The updated list offers none. On the Last Breach checkpoint seven unnecessary offers dropped to zero.

## Choices made
The 0.3.1 manager reserved contractor prompts for parks without a workshop. In the standalone game, use the same coverage decision as breakdown notifications. A maintenance order or accessible staffed workshop suppresses the proposal. A player can still arrange immediate service through the building or Staff controls for unreserved work.

## Tests
45 focused Zig tests passed. A 1,200-tick Showcase run matched a four-worker run resumed at 600 ticks.

## Left
Complete application tests and the desktop UI check.
