# Hunger and thirst drive animals smoothly

Status: done

Matt (2026-12-22): "Thirst/hunger drive needs a smart algorithm. It doesn't make sense that, for example, a carnivore would walk by a free carcass without topping up its hunger if it's at less than 100%. Same with thirst and walking by a pond." He suggested a drive that starts tiny just below 100% and grows to desperation near 0%, and that a full animal stays at 100% for a while.

This item owns when an animal seeks food or water. Items 226, 228 and 231 keep how the hunt, the grazing and the flight play out.

## Done

- Grass meals go on until 2% raw hunger, so that the full spell lasts.
- `src/game/dinosaurs/needs.zig` holds the one curve for dinosaurs, goats and pigs in parks and reserves. It replaces the cutoffs at 15, 25, 30, 32, 50 and 55%.
- **Full for a while.** `park.animals.felt` leaves the first 15% of the raw figure unfelt. The raw figure still climbs at the old rate, so food per day, starvation and saves are unchanged. Meters show the felt figure, for played animals too.
- **Detour.** How far an animal goes for free food or water: 8 m at first, 15 m at a need of 10%, 43 m at 20%, 110 m at 30%, any distance from 65%. It costs extra to rouse an animal that lies down, sleeps at night or rests at midday.
- **Chase.** Living prey is worth less distance than a carcass (400 m times the need squared). In a park the hunter first waits until it is 25% down, because penned prey keeps and the park pays for it.
- **In passing.** An animal takes a carcass or a drink within 30 m on the way elsewhere, at most half as far as its errand still has to go. A stalking hunter drops the stalk for a carcass. A hungrier animal goes less far aside for a drink.
- **The lesser need waits.** The stronger of hunger and thirst limits how far an animal turns aside for the other, so a very thirsty hunter does not waver between water and a carcass.
- **Herds drink together.** A herd leader sets out for distant water from a raw thirst of 40% and any other goat or pig from 55%. Below that they drink within 20 m. Without this they scattered, and up to a third fewer were left.
- **Deinosuchus waits for appetite.** It lunges at a drinker once it is 35% down. With the old figure it caught twice as many, because animals now drink more often.
- **Circling fixed.** A Brachiosaurus could circle the last point of its route for a minute or more because its slowest walk made a wider circle than the 0.8 m it arrives within. It now turns nearly on the spot (`walkStep` in `src/kernels/animals.zig`). This older bug caused thirst deaths in parks.

## Measured

24 reserves of 256 cells, 90,000 ticks (12.5 days), dev e0006f7c (with items 226, 228, 231 and 234) against the same with this change. Headless, cloud machine. Seeds vary a lot.

| | Before | After |
| --- | --- | --- |
| Starved | 29 | 18 |
| Died of thirst | 41 | 48 |
| Killed | 980 | 1,046 |
| Killed by Allosaurus | 281 | 354 |
| Killed by Deinosuchus | 185 | 120 |
| Herbivores left | 2,571 | 2,461 |
| Carnivores left | 807 | 832 |
| Goats and pigs left | 747 | 655 |
| Mean raw thirst | 0.341 | 0.247 |
| Mean raw hunger, carnivores | 0.198 | 0.246 |
| Thirsty (raw over 0.2), standing within 10 m of a bank and not drinking | 13.7% | 9.6% |
| Hungry hunter within 10 m of a carcass and not eating | 0.44% | 0.39% |

Before items 231 and 234 landed the change also halved the thirst deaths (69 to 37 on dev 8428893d). Those items removed much of that gap on their own.

The showcase park, 36,000 ticks (5 days), seeds 1 to 4: 84 kills before and 91 after, no deaths in either. On dev 5bcb215c and before item-231 one Brachiosaurus died in some of the old runs, of thirst or hunger.

## Choices made

Unconfirmed by Matt: every figure above, and that a hunter still stalks and ambushes only when the need is worth the chase.

## Review

An independent review of the first version found the wavering above, pigs that left a carcass half full, livestock that walked to water past a dinosaur, a circling fix that slowed ordinary approaches, and "Hungry", "Thirsty" and "Full" labels that did not match the meters. All are fixed. A second review of the later changes found that the largest nest-bred Brachiosauruses would creep too slowly at a bank and give it up, which is fixed too.

## Tests

- `zig build test`, filter "needs" for the behavior tests, one of them for the circling.
- Same seed for 6,000 ticks: one thread, four threads and a save and reload halfway end in the same file.
- `tests/run_all.sh` passes on dev e0006f7c. After the rebase over items 229 and 231, the animal tests and the operations, park, visitors and construction scenarios pass again. `tests/operations.sh` now also tolerates an egg that arrives while an animal stands on its spot, as it did for a rejected order.

## Left

- Reserve balance: Matt has not said whether fewer goats and pigs are acceptable. `needs.chase` is the lever for hunters, `needs.detour` for visits to water.
- About 1 Brachiosaurus in 12 on fully stocked Huge islands dies of thirst near crowded banks (measured by item-234).
- Two or three Brachiosauruses in a tight pen still push each other off a drinking spot (`dinoShy`) and lose time.
- Goats and pigs never look for water beyond 240 m, however thirsty (`Stock_WATER_REACH`).
- A swimmer already in the water fishes on its old terms.
- An idle, slightly thirsty animal can scan the shores twice in one decision. Run time was unchanged on 256-cell reserves. Large ones are not measured.
- Not seen on a GPU.
