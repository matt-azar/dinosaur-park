# Rest for goats and pigs

Status: open

Matt, 2026-12-24: "goats and pigs should need rest too. why was this skipped?" Item-215 gave dinosaurs the need for sleep and left livestock out by the agent's own choice. Matt had not asked for that.

## Done

- `src/kernels/tiredness.zig` holds the one set of rates. `rest.zig` (dinosaurs) and `Animals.breathe` (goats and pigs) both use it.
- `Animals.stock_tired`, 0 rested to 1 spent, and the flag `SF_WINDED`. Too tired, a goat or pig walks. Fear and a pig's defense carry it at a run until it is spent.
- `stock_rest.first`: a tired one lies down before ordinary hunger or thirst, a spent one drops. `stock_day.graze`: a midday nap from 50% tired.
- Played: B sleeps, moving wakes it, a wound always does, time runs at 4x. Rest meter, "Weary", the key card and the livestock card's Rested bar.
- Saves: one figure for each live animal behind bit 16384 of the batch header, only written when one is tired. Older saves load with everyone rested.

## Choices made

Not confirmed by Matt.

- The dinosaurs' figures: too tired to run at 85%, 85 seconds from spent to rested, B from 25% tired.
- Livestock lies down unless it is 90% hungry (dinosaurs 70%), and one that has lain down sleeps to 50% however hungry it is. With the dinosaurs' limits hungry goats dropped, got up and dropped again.
- They lie down where they stand, among the herd.
- A sleeping goat no longer gets up to look at a visitor.

## Measured

`tools/balance/reserve.py --islands 8 --ticks 36000` (16 five-day reserves a side, before is bf132c2b, cloud): goats and pigs left 31.1 before and 30.8 after, herbivores 116.4 and 115.3, carnivores 23.8 and 24.6, killed 12.5 and 13.7. All within chance. Each goat or pig beds down tired about twice a day. It drops from exhaustion about once in three days, mostly after being chased or on a long walk to water.

## Tests

- `tests/unit.py "stock rest" "rest:" "key hints" "stock day" "refuge" "interface diff"`
- `tools/film.sh goat --need tired --when rest`

- `tests/run_all.sh -q` on 3c9f3cae: all passed but `year`. There a repair truck stood on the road the script puts back at tick 84600, so the edit was refused as it should be. Animals now sleep at other times, which moves the crews' work. Any fixed tick can meet a truck (a second one failed after the next rebase), so the script now tries four times and requires that exactly one succeeds. `tests/year.sh` passes. The whole suite was not run again after that change to the script.
- An independent review of 41c56e42 (the same work before its last rebase, so not on `dev`) accepted it: identical bytes on one and four threads and after a restart, saves from before load, dinosaurs unchanged to the byte over 3,611 ticks. It found two labels in the Controls list, since corrected.

## Left

- Matt plays it.
