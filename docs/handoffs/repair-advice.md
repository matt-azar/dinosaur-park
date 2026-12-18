# Dave’s contractor recommendations in Dinosaur Park 0.4.0-beta.1
Status: done

## Done
`920b4f4f` shares repair eligibility across Dave’s recommendations, direct answers and live message cards. Keep his rounds intact. Stale clicks recheck the active repair list.

## Measured
On the same Showcase Park starter Dave previously offered four $600 repairs for buildings within reach of maintenance. The updated list offers none. On the Last Breach checkpoint seven unnecessary offers dropped to zero.

## Choices made
The 0.3.1 manager reserved contractor prompts for parks without a workshop. In the standalone game, use the same coverage decision as breakdown notifications. A maintenance order or accessible staffed workshop suppresses the proposal. A player can still arrange immediate service through the building or Staff controls for unreserved work.

## Tests
- Ran 45 focused checks and all 710 ReleaseSafe application tests using `zig test` on `src/unit.zig`. The new tests reproduced the stale hovered prompt and an unnecessary contractor offer before the fix. Covered completed work, quote changes, bulk orders, uncovered buildings and Dave's rounds.
- Compared `park advice` on the same Showcase starter in 714f84fb and 920b4f4f. Used `park commands` to ask Dave “What is broken?” at tick 90226. At the Resort Hotel, lot 27, he confirmed the existing repair order. At the Souvenir Shop he said the mechanics would handle it. Neither reply offered a paid action.
- A 1,200-tick Showcase run matched a four-worker run resumed at 600 ticks, including a byte comparison and `park verify`.
- The Linux viewer passed all 52 steps of `--ui-test` on Showcase Park at 1280×720 High. Checked the Park Manager screen.

## Left
No outstanding issue from these checks. Windows and browser playback were not tested for this fix.
