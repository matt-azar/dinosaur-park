# Herds follow the seasons

Status: open

Topic 3 of [what else can be more realistic](reserve-realism.md) (item-265). Matt (2026-12-23): "Do all 5", to a list that had: "They could travel to the lakes that last through the dry season, with hunters gathering there, and spread out when the rain returns."

## Done

- `src/game/dinosaurs/trek.zig`, reserves only. Every 90 to 150 s a herd judges the food and water round its ground. If one of them fails, it looks at 32 places across the island (waters it remembers, other fresh water, anywhere) and sets out if one is clearly better. The state of the land decides, never the date.
- While the lakes are full, water nearby hardly counts, so herds spread out. As they fall, only lakes that last count (`lakes.lasting`).
- The herd walks in legs of about 50 m along a real route. The next leg starts when 6 in 10 have caught up, or after 6 minutes of day. It beds down at night. Members look for food ahead on the way, so they graze as they go.
- It remembers the ground it left and goes back when grass and water there have recovered.
- Hunters that are a little hungry, with nothing to eat within scent of their ground, go and wait at a lake that lasts. The rest follow their prey as before.
- A band with a clutch stays. Swimmers and Quetzalcoatlus are left out, and so are goats and pigs, whose herds move by their own rules (`stock_day.zig`).
- A herd that splits settles where it stands, not where its leader hatched.
- Saves: two more kinds of place in each band's memory, `home` and `bound`. Older saves open with neither.

## Measured

Three reserves of 256 cells, 33 days, nobody playing, one run each, after merging the pond work and before the fixes under Review. No herd left its ground in the first six days of the rains. 66 of the 119 departures fell on days 12 to 17, as the ponds dried. Of 12 returns, 6 came on days 32 and 33, when the lakes had filled again, and 4 after a storm on days 14 and 15. The rains take about a week to refill the lakes, so herds go home late in them. On the one island followed day by day, the average distance of a herbivore to a lake that lasts fell from about 60 m in the late rains to 30 to 50 m in the drought. A journey of about 110 m took about a day. In the runs on two islands followed closely, very hungry herds straggled.

Hunters never had to set out for a lake there: these islands are small and prey was always within scent. That rule was only seen in its unit test. Bigger islands and the frame time on `dellpc` were not tried.

## Review

One independent review of the first commit found no fault in saves, memory or determinism, and three in behavior: a played browser missed the tree beside it, a newcomer could send a settled herd to its old home, and hunters left the lake they had come to. All are fixed, with tests. The fixes were not reviewed again.

## Choices made

Not confirmed by Matt.

- Food fails below 0.3 of full, water below 0.35. Home is good again at 0.5 and 0.45.
- Herds feel the drought fully once the lakes stand 0.5 m below full.
- A home is forgotten after about 40 days.

## Tests

```sh
tests/unit.py trek: memory:
tests/changed.py
```

9,000 ticks of a reserve from day 34 give the same bytes on one thread and on four with a restart halfway.

`tests/run_all.sh -q` passed at c2176e62.

## Left

1. Matt's look.
2. Goats and pigs migrate too since [item-274](livestock-roam.md).
