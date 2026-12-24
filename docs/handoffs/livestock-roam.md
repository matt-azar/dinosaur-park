# Goats and pigs explore, migrate and share ponds

Status: open

Item-274. Matt (2026-12-24): "You need to apply common sense on this sort of thing. Is there anything else you skipped and needs to be fixed because you interpreted it too literally?" Dinosaurs already did all three. Goats and pigs now follow the same code. Reserves and survival only.

## Done

- **Journeys** ([trek.zig](../../src/game/dinosaurs/trek.zig), moved by [stock_trek.zig](../../src/game/wildlife/stock_trek.zig)). A herd whose food or water fails walks together to a better place it knows, or on to ground it has not seen, and goes home when that has recovered. It sleeps on the way at night and grazes as it goes.
- **Exploring.** A herd with no pressing need goes to look at new ground, as herds of dinosaurs do, and three times as often while it knows fewer than two waters.
- **Room at a pond** ([waterside.zig](../../src/game/dinosaurs/waterside.zig)). Goats and pigs hold a place on the bank against dinosaurs and each other, go farther along it for a free one, wait when that is too far, and give way to an animal 1.3 times as strong.
- The memory of a herd that parts goes with both halves. One that joins a herd takes on that herd's memory.
- The herd's leader on a journey is its oldest by number. An animal the player controls is not counted and goes where the player takes it.
- Those cut off from most of their herd by water become a herd of their own (`Bands.divide`), as dinosaurs do.
- Nothing new is saved. The home and the end of a journey are places in the band memory, which goats and pigs already had.

`Band.livestock` marks a herd of goats or pigs. Its rows are then livestock rows. Livestock keep their ground in `anchor_x` and `anchor_z` where dinosaurs have `patrol_post`.

## Choices made

Not confirmed by Matt.

- No goat or pig scouts alone, as single dinosaurs do. One alone is easy prey, so the whole herd goes.
- A herd does not go exploring while its leader's hunger is over 0.6. Goats and pigs run empty within a day, and herds that went to look round hungry arrived starving.
- A traveler stops to eat above a hunger of 0.6, where there is something to eat (0.25 of full), and grazes down to 0.35. On barer ground it walks on.
- One waiting at a pond stands watch for 4 to 8 s, then tries again.

## Measured

Cloud container, six reserves of 256 cells (seeds 1 to 6), 160,000 ticks, about 15 days, nobody playing, one run each, before merging items 271 to 273. Of 170 journeys 131 had ended by then. Before the hunger rule, the 48 that began on failing ground went on average from food 0.45 to 0.67 and from water 0.72 to 0.83, and the travelers arrived as hungry (0.66) as herds that had stayed (0.65). Goats and pigs alive on day 14 came to 62 an island, against 69 before this work. With one run an island that is no proof of a difference either way.

A real wait at a pond hardly ever happened in these runs. Room ran out about 1,000 times a run, and nearly always there was a free place farther along the bank.

Not watched on screen. Frame time not measured.

## Tests

```sh
tests/unit.py "stock trek" waterside trek: explore:
tests/changed.py
```

`tests/run_all.sh -q` passed on the code with the review fixes, before the last rebase onto item-273. On three reserves (seeds 1, 4 and 6), 12,000 ticks from day 9 give the same bytes on one thread and on four with a restart halfway.

## Review

One independent review of `c083250d` read the code and found saves, memory safety and determinism sound. It found one serious fault (animals cut off by water shared the herd's memory and called off its journeys) and four minor ones: a watch in a park ran on past thirst, a wait at a pond broke off early, a search for water moved a journey's leg, and a played animal counted as arrived. All are fixed, the first with a test. The fixes were not reviewed again.

## Left

1. Matt's look.
2. Small edits to `behavior.zig` and `memory.zig` (item-273) and `animals.zig` (item-275) landed here under rule 13: the choice of a bank moved to `waterside.choose`, `memory.settled` counts goats and pigs, and the unused `findWater` is gone.
