# Prices and the rating

Status: done

Grok Build@dellpc. Item-47. Matt, 2026-12-16: raise the ticket to bring fewer guests, without destroying the rating.

## Done

- Claim `de5adfc2`.
- Formula `a3e6816a`. The ticket still throttles arrivals in `ParkSim.report`'s `price_f`. That curve is unchanged. The before numbers on the refit showcase are `cece142a`.
- Fee card `7adc7474`. `Manager._fee_verdict` uses `Game.ticket_value`. The rating bullet in `docs/concepts/park.md` says the ticket only nicks the score.
- A guest who already paid is scored by `Game.ticket_value`. A good visit keeps its value against a fair ticket when the price rises. Only a price above 1.5 times what the visit felt worth takes anything off, and at most 0.0625 (about a third of a star). Shops, rides and the hotel still refuse a price he will not pay. Each kind of complaint costs 0.01, at most 0.03 together.
- Dave, Park & Tickets and the Feedback window say the ticket sets how many come, and that a poor-value price only nicks the rating.
- `--demo --tickettest` pins the arrival drop and the value caps.

## Measured

The nine runs in the first table, and the scratch run, loaded the showcase from before `5dfdd921` (four-cell roads and the entrance overpass). They show the old hammer. The deciding pair is the current showcase: old formula in the second table, new formula in the third.

Showcase is `assets/parks/showcase.json`, already on day 13. `--fee` applies at frame 5, so day 13 is partial. A `DAY N` line is the dawn of day N: `profit` is day N−1, and guests that day are the rise in `visitors_total` to the next dawn. `FIN N` is that day's ticket income. The last `DAY` line is the `--ticks` snapshot, still on that day. Rating is the live `Game.rating`. Thoughts are the share of recent leavers. Old formula, `--speed=4 --simtest=1 --ticks=21600 --fin --feedback`, three seeds.

Arrivals on full days 14 and 15, then the partial day 16. Ratings are dawn of day 15, dawn of day 16, and the end snapshot.

| Seed | Fee | Day 14 guests | Day 15 guests | Day 16 so far | Rating | Tickets day 14 | Tickets day 15 | "Too expensive" at end | Value part at end |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 11 | 300 | 350 | 278 | 252 | 4.29 / 4.32 / 4.54 | 88200 | 69975 | 11% | +0.080 |
| 11 | 600 | 175 | 170 | 132 | 3.09 / 4.07 / 3.68 | 86850 | 87750 | 72% | −0.070 |
| 11 | 900 | 54 | 56 | 43 | 3.86 / 3.88 / 3.59 | 40500 | 42975 | 65% | −0.147 |
| 22 | 300 | 363 | 321 | 231 | 4.34 / 4.65 / 4.53 | 91275 | 78900 | 13% | +0.082 |
| 22 | 600 | 179 | 163 | 144 | 3.18 / 3.83 / 4.17 | 89250 | 78450 | 69% | −0.065 |
| 22 | 900 | 52 | 47 | 40 | 3.45 / 3.13 / 3.31 | 39150 | 36450 | 81% | −0.187 |
| 33 | 300 | 351 | 298 | 262 | 4.15 / 4.29 / 4.49 | 86700 | 74400 | 4% | +0.091 |
| 33 | 600 | 172 | 172 | 134 | 3.03 / 4.17 / 3.70 | 88200 | 85350 | 70% | −0.065 |
| 33 | 900 | 54 | 53 | 39 | 3.67 / 3.86 / 3.55 | 38925 | 41175 | 70% | −0.158 |

Twice the ticket brought about half the guests and cut the rating by roughly 0.4 to 1.2 stars. Three times brought about a sixth of the guests and cut the rating by about 1 star. "The ticket was too expensive" went from around 10% to 65–80%. That is the mark this item removes. Ticket income at twice the price stayed near the default. At three times it fell to about half.

Current showcase (after `5dfdd921`), same commands, old formula. This is the before side of the deciding pair.

| Seed | Fee | Day 14 guests | Day 15 guests | Day 16 so far | Rating | Tickets day 14 | Tickets day 15 | "Too expensive" at end | Value part at end |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 11 | 300 | 354 | 287 | 286 | 4.55 / 4.50 / 4.38 | 90225 | 71850 | 9% | +0.069 |
| 11 | 600 | 176 | 174 | 154 | 3.51 / 3.86 / 4.07 | 85950 | 85800 | 68% | −0.057 |
| 11 | 900 | 55 | 53 | 44 | 3.82 / 3.59 / 3.89 | 41625 | 40950 | 72% | −0.171 |
| 22 | 300 | 350 | 292 | 248 | 4.75 / 4.63 / 4.56 | 87000 | 71625 | 9% | +0.084 |
| 22 | 600 | 173 | 173 | 132 | 2.88 / 3.59 / 3.77 | 86250 | 84600 | 69% | −0.076 |
| 22 | 900 | 52 | 50 | 38 | 3.57 / 3.29 / 3.42 | 39375 | 36900 | 91% | −0.204 |
| 33 | 300 | 343 | 312 | 231 | 4.69 / 4.02 / 4.35 | 86025 | 78450 | 8% | +0.080 |
| 33 | 600 | 152 | 172 | 136 | 3.02 / 3.25 / 3.94 | 76650 | 86100 | 73% | −0.086 |
| 33 | 900 | 54 | 49 | 44 | 3.62 / 3.68 / 3.44 | 40725 | 36900 | 80% | −0.178 |

On this park, twice the ticket still about halves the crowd and drops the dawn-of-day-15 rating by 1.0 to 1.9 stars. Three times leaves about a sixth of the crowd and ends about 0.5 to 1.1 stars down. The end rating sometimes climbs back as the window turns over. The value part goes from about +0.08 to about −0.06 at twice the ticket and about −0.18 at three times.

Same park, new formula (`a3e6816a`).

| Seed | Fee | Day 14 guests | Day 15 guests | Day 16 so far | Rating | Tickets day 14 | Tickets day 15 | "Too expensive" at end | Value part at end |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 11 | 300 | 361 | 289 | 221 | 4.79 / 4.57 / 4.53 | 90075 | 71400 | 2% | +0.089 |
| 11 | 600 | 179 | 190 | 154 | 3.75 / 4.41 / 4.46 | 88500 | 94800 | 4% | +0.090 |
| 11 | 900 | 54 | 58 | 50 | 3.97 / 4.64 / 4.44 | 40500 | 45450 | 63% | +0.050 |
| 22 | 300 | 335 | 286 | 244 | 4.41 / 4.43 / 4.32 | 83700 | 72675 | 4% | +0.090 |
| 22 | 600 | 177 | 188 | 160 | 3.75 / 4.21 / 4.54 | 89250 | 92100 | 7% | +0.092 |
| 22 | 900 | 54 | 54 | 45 | 3.89 / 3.72 / 4.07 | 40050 | 39600 | 61% | +0.033 |
| 33 | 300 | 339 | 293 | 199 | 4.66 / 4.49 / 4.54 | 83850 | 73650 | 1% | +0.089 |
| 33 | 600 | 172 | 190 | 158 | 3.87 / 4.43 / 4.59 | 84900 | 95100 | 8% | +0.088 |
| 33 | 900 | 55 | 56 | 49 | 3.81 / 4.49 / 4.51 | 40950 | 41625 | 46% | +0.041 |

Guests are still clearly fewer: about half at twice the ticket, about a sixth at three times. Ticket income at twice the price stays near the default or higher. At three times it is about half.

The settled rating (end of the run, and usually the dawn of day 16) stays within a few tenths of that seed's default-price rating. The worst end gap is seed 22 at three times, 4.07 against 4.32. Twice the ticket ends level with the default, or a tenth either way. The value part stays positive: about +0.09 at the default and at twice the ticket, and +0.03 to +0.05 at three times. It used to go to about −0.06 and −0.18.

The dawn of day 15 can still sit 0.6 to 1.0 stars under the default. The value part that morning is about +0.05 at every price, so the dip is not the ticket score. Few of the new guests have left yet (the day-15 report on seed 11 at $600 had 14 leavers since the previous print, averaging 4.10, while the rating is the last 50). By the next morning the window has turned over and the rating is back. At three times, "The ticket was too expensive" is still said by about half to two thirds of recent leavers: the visit often was not worth $900, and the thought says so. The score only nicks.

`--showcase --ticks=600` on this showcase is identical before and after, including `money=960940`. 600 ticks is 40 game-seconds, and the ticket score waits until a guest has been in the park 45 seconds, so this short line cannot move. The 21600-tick line does. Seed 11 at the default ticket, before then after:

```
TICKS 21600 browsed=14 dead=0 died=0 habits=3115636405 staff=4,2,1,2,10,10,2,6,1,1 grass=2159.46 gardens=19 manager=Dave/0 park=3174691483 weather=1453777507 marketing=386043096 story=2274098946 security=2980474096 venues=3031675540 lab=3031861175 fish=1091070095 litter=4177974562 pack=806550401 livestock=3018295103 animals=3384200795 advice=907088038 money=1334255 day=16 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10661.0 needs=499.43 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=22
TICKS 21600 browsed=15 dead=0 died=0 habits=2616775705 staff=4,2,1,2,10,10,2,6,1,1 grass=2160.06 gardens=19 manager=Dave/0 park=3174691483 weather=1280451870 marketing=3877679269 story=2274098946 security=2529442882 venues=3242862900 lab=3031861175 fish=1644878672 litter=4177974562 pack=806550401 livestock=2598108570 animals=2600826769 advice=1081531137 money=1301343 day=16 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10684.4 needs=497.02 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=20
```

Money, habits, animals, weather and advice move because a guest's score changes what he spends and, through the rating, who arrives later. That is the change, not a drift.

`--showcase --ticks=600` on this showcase, old formula (roads 2040, the refit):

```
TICKS 600 browsed=15 dead=0 died=0 habits=3037223523 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 park=1931960820 weather=2279947738 marketing=2414218042 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1854064834 litter=4177974562 pack=806550401 livestock=1375318629 animals=4059697592 advice=2510579916 money=960940 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10743.7 needs=410.23 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=27
```

`price_f` at the default age mix, measured by tickettest on the new code: 0.961 at $300, 0.321 at $600, 0.100 at $900. The new value scores on that same run: a thrilled guest 0.100 at $300 and at $600, 0.038 at $900. A dull visit at $900 is −0.062. Five overpriced purchases are −0.030.

Starter park, old formula, `--scratch --speed=4 --simtest=1 --ticks=50400 --fin`. Profit is the completed day. Money is the dawn of the next day.

| Day | Profit | Money at next dawn | Tickets |
| --- | --- | --- | --- |
| 1 | −1798 | 164877 | 2400 |
| 2 | −1112 | 118265 | 4800 |
| 3 | −3834 | 110431 | 2550 |
| 4 | −2246 | 123185 | 4050 |
| 5 | −4510 | 112675 | 2250 |
| 6 | −3269 | 109406 | 3375 |
| 7 | −875 | 108531 | 5325 |

Rating from day 3 on sat between 4.80 and 4.98. This does not meet the older Testing: Economy line (in profit from day 1, about $14.5k on day 2, paid back early on day 4). `docs/concepts/guests.md` already records that the 2026-12-11 guest-rate cut left the starter park about $1k a day short, and that a re-tuning pass comes later. This run lost about $0.9k to $4.5k a day. The after run, same command on the new formula, printed the same day lines and the same `TICKS 50400` line. The starter park was not made worse. The older profit figures remain a later re-tuning pass.

`--showcase --ticks=600`, no `--rng` (seed 12345), no `--fee`, old formula, previous showcase (roads 1994). Money differs from the refit line above because the save changed, not because of this item:

```
TICKS 600 browsed=15 dead=0 died=0 habits=3037223523 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 park=1931960820 weather=2279947738 marketing=2414218042 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1854064834 litter=4177974562 pack=806550401 livestock=1375318629 animals=1700418966 advice=2510579916 money=961141 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618704 pos=10743.7 needs=410.23 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1994 stock=27
```

600 ticks is 40 game-seconds. The ticket term waits until a guest has been in the park 45 seconds, so this checksum may not move. The 21600-tick money and feedback counts should. The after line goes here once it has been run.

Logs: `~/.cache/dinopark-agents/price-rating/`.

## Choices made

- Felt worth stays the old curve: 0.4 of `FEE_ANCHOR` on a dull day, plus 1.4 when he was thrilled, plus 0.24 for a safari (`WORTH_DULL`, `WORTH_SPAN`, `WORTH_TOUR`).
- The bargain is judged against the fair ticket, not the price he paid, and it still caps at `VALUE_HAPPINESS` (0.1). Raising the price does not take that part away. A child or senior discount does not add a further bump to the score. The "Great value" thought still fires when he paid less than the visit felt worth (`(worth − ticket) / (FEE_ANCHOR * 2.4) >= 0.08` and excitement over 0.5), so a discounted ticket can still be said out loud.
- Poor value starts at `VALUE_OVER` 1.5 times felt worth. The penalty caps at `VALUE_POOR` 0.0625, a quarter of the old −0.25 floor. The gap is scaled by `VALUE_SCALE` 2.4, the same divisor as before.
- Purchase complaints are `VALUE_GRIPE` 0.01 each, capped at `VALUE_GRIPE_CAP` 0.03, a quarter of the old 0.04 and 0.12. Whether he buys is unchanged (`price_limit`, the 1.3× fair gripe). The hotel's booking chance is unchanged. Paying the rate he chose does not mark the park down. A refusal well over fair is the same mild mark as a shop.
- The "expensive" thought is set only while the ticket is past the poor-value line, and cleared otherwise, so a leaving guest is not stuck with it. Spoken sentences in `Game.THOUGHTS` are unchanged.
- If the after runs put the 2× or 3× rating more than a few tenths below the new 1× rating, raise `VALUE_OVER` or shrink `VALUE_POOR`. Do not change `VALUE_HAPPINESS`. If the starter park then loses guests because children's scores no longer fill the bargain cap, judge the bargain against `min(ticket, FEE_ANCHOR)` instead.

## Tests

Passed on this tree, 2026-12-16, `TMPDIR=~/.cache/dinopark-agents/tmp/grok-price`:

```
godot --headless --path . --import
flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -q -j 4
flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -k 'tickettest|guesttest|crowdtest|tastetest|partytest|managertest|asktest' -j 4
```

Import exited 0 with no script errors. On the formula commit: quick tier 18 of 18 in 1 min 28 s, and those seven named tests in 22 s. After `Manager._fee_verdict` moved onto `ticket_value`: import clean, quick tier 18 of 18 in 1 min 39 s, and `tickettest`, `managertest` and `asktest` in 14 s. Full suite, after that commit, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4`: 127 of 127 passed in 9 min 24 s. Logs: `~/.cache/dinopark-agents/tmp/grok-price/dinopark-tests/run.CdlZJN`.

## Left

- No new spoken clip. The existing "The ticket was too expensive" line stays, and it now means the visit was not worth the price.
- Starter-park income is still short of the older Testing: Economy figures. That predates this item and this change did not move it. A later re-tuning pass owns it.
