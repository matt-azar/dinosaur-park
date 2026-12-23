# Pond fish run out

Status: open

Matt (2026-12-22): "make fish run out faster in ponds".

## Done

- A water cell holds 2.5 kg of fish for each meter of depth, up to 10 kg at 4 m. It held 10 kg however shallow it was. `capacity` in `src/game/wildlife/fishery.zig`. The rest of the rule: [animals](../concepts/animals.md#habitat-and-water).
- Fishers and straying Quetzalcoatlus pass over water with hardly any fish (`prospect`, `worthwhile`).

## Measured

How long a pond feeds a fisher before its stock is down to a quarter, worked out from the stock's formula with the size and average depth of real reserve ponds. Catches that miss are left out. Every case was "never" before.

| Pond | Fish before | Fish now | Taking 35 kg a day | Taking 70 kg a day |
| --- | --- | --- | --- | --- |
| 105 cells, 0.45 m | 1,050 kg | 118 kg | 3.3 days | 1.4 days |
| 192 cells, 0.41 m | 1,920 kg | 197 kg | 6.9 days | 2.6 days |
| 341 cells, 1.09 m | 3,410 kg | 929 kg | never | never |
| 2,000 cells, 2 m | 20,000 kg | 10,000 kg | never | never |

`tools/balance/reserve.py`, 24 islands of 256 cells twice each, 12.5 days, cloud, on dev 8aed7a64: 0 of 51 rows moved beyond chance. Quetzalcoatlus 4.62 to 4.67 (chance 0.60), Deinosuchus 7.56 to 7.60, Spinosaurus 3.65 to 3.85, starved 0.46 to 0.56. The same on 9511e6e2, with a first version that skipped more ponds.

## Choices made

Unconfirmed by Matt: 2.5 kg a meter, parks included, regrowth left at 35% a day.

## Tests

- `tests/unit.py "herd habitat" wildlife thermal` and `tests/run_all.sh -q`.
- The thermal test in `played_flight_test.zig` waits for days in game time. Its bird had lived on fish from water of no depth, so it now feeds the bird.
- Not looked at: a park swimmer living on its pool alone. The review worked out that a pool of 48 cells (the minimum) dug to 1.6 m regrows at most 17 kg a day, down from 42. Deinosuchus eats 40 and Spinosaurus 70, so they need a feeder or prey.

## Left

- Matt's look. To make ponds run out sooner still, lower `kg_per_meter`, or the regrowth in `balance`.
