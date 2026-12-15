# Following showcase visitors
Status: open

Codex@dellpc · item-11 · 2026-12-15

## Done

- b181d02 claimed the study. a7c7075 added the stale room plan and audit check to the claim.
- 4662851 added a test-only roster, individual visit traces and camera captures. See [guest notes](../concepts/guests.md) for the replay flags.
- Updated the rest activity to name the place, since Grace stood through a gazebo stop.

## Measured

Seed 12345. The first 100 arrivals were numbered 2886 through 2985. Three party leaders had booked by tick 3780.

## Choices made

I used Python Random(21) to sample by kind without repeating a party. I added a solo thrill-seeker who booked a room. The camera uses the drawn position and runs before crowd culling so a camera jump includes the new crowd.

## Tests

Baseline quick tier passed 18/18. Roster completed headless. On the original logic all six left by tick 19796 (GUESTTRACE PASS). Headless import, quick tier 18/18 and targeted taste, crowd, party, seat and bus line tests 5/5 passed.

## Left

Check the stale plan fix, write the ranked report and run the full suite.
