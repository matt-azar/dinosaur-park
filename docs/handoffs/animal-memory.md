# Animals remember places and weigh risk against need

Status: done

Topics 1 and 2 of [smarter animals](animal-minds.md) (item-255). Matt (2026-12-23): "Do all 6. Emphasize 2. For example, animals should rarely die of thirst if they know of a viable water source because they should be willing to take any risk to satisfy their needs in desperate situations, including leaving their herd."

## Done

Commits `c5538835`, `49b1a91d`, `9ccf3091`, `15a70d57`.

- **Memory** (`src/game/dinosaurs/memory.zig`). Each band of dinosaurs, goats or pigs keeps up to 8 places where it was attacked, 4 where it drank undisturbed and 4 where it killed. A band shares one memory, so the young know what their herd knows. Bands that split both keep it, and one that joins another brings its own. In a park a species shares one.
- **Weighing** (`src/game/dinosaurs/risk.zig`, `animals.care`). One figure says how much danger still counts, from 1 down to 0 as thirst or hunger nears death. Danger is put in meters: a place counts as that much farther away. `Animals.bank` adds it to the distance and to the reach, so a slightly thirsty herd goes to a safer lake or waits, and a desperate animal takes the nearest water.
- The same figure replaces the separate thresholds in `herd.alert`, `wary.zig` and `signals.fright`. Desperate, an animal minds only a hunter that passes within about 4 m, or one running at it within 18 m. Smelling or hearing one is no reason to run then. A mother leaves her nest to drink. One running at it, the player's included, it notices as well as an animal in no need would, and no better, so a hunter from behind or from under the water still surprises it. The same goes for goats and pigs.
- A spent animal no longer lies down to sleep when it is about to die of thirst (`rest.collapse`, `rest.first`). A dinosaur walking after a friend turns off for water at 0.6 thirst. The young of goats and pigs are suckled and need no water.
- `risk.late`: it sets out early for water it knows to be far away. Goats and pigs go past their usual 240 m for water their herd remembers (`risk.range`).
- Herds move their ground away from where they were attacked, graze and wander there less, and hungry hunters with nothing on the wind return to where they killed.
- Saves: optional section, bit 4096 of the DIN1 header, last. Older saves open with no memories.

## Measured

12 reserves of 256 cells for 90,000 ticks (12.5 days), one run each, before and after on the same islands:

| | Before | After |
| --- | --- | --- |
| Dinosaurs dead of thirst | 11 | 2 |
| Killed by hunters | 345 | 348 |
| Herbivores left | 1,626 | 1,609 |
| Carnivores left | 391 | 401 |

After is the state before `9ccf3091`, which only makes goats and pigs in no need easier to surprise and adds the player's hunter. Two other versions gave 0 and 1 deaths, so only the drop in thirst is a real effect. A tick with 94 dinosaurs took about 0.10 ms before and 0.11 ms after on one cloud thread, with the other threads' changes of the day included. Not measured on `dellpc`.

The 11 deaths before: 8 were Edmontosaurus, 5 of them young. All but one had water within 75 m when at 0.8 thirst, had a hunter near for minutes, and had spent their last minutes walking to water, fleeing, giving way and napping in turn.

Later the same day the islands held nearly twice the animals (2,821 herbivores and 600 carnivores), from other changes on `dev`. Ten dinosaurs died of thirst there, most of them small carnivores that a big herbivore charged at the water again and again. Since the last commit they pick a bank without one and run only 15 m after they dodge. That left 4 deaths, with 2,861 and 580 animals.

## Choices made

Not confirmed by Matt.

- An attack fades by half in 720 s (a reserve day and night), good hunting ground in two and good water in four. A kill is forgotten after about three days, a bite after two, a scare after one.
- A fresh kill makes a place count as up to 150 m farther, a hunter in sight 120 m. Care falls from 0.5 to 0.9 thirst, and from 0.6 to 1 hunger.
- A band learns of a kill only if one of it was within 60 m.
- An undisturbed drink takes 30% off an old scare there, so a herd comes back in the end.
- Hunger makes an animal bold only while it eats or walks to food. Thirst makes it bold everywhere, also where there is no water to gain.
- The player's animal decides for itself, but attacks on it are remembered by its band.

## Tests

```sh
tests/unit.py memory: risk: wary: outsized:
tests/changed.py
```

One thread, four threads and a restart halfway give the same bytes over 12,000 ticks on a reserve. The whole suite passes at `15a70d57`.

Seen on screen (software drawing): a thirsty herd between a pond and a lake splits between them, walks to the lake after an attack at the pond, and at 0.93 thirst drinks at the pond with a Tyrannosaurus walking beside it.

## Review

Independent reviews of `c5538835`, `49b1a91d`, `9ccf3091` and `15a70d57` found no fault in saves or replay. Every behavior fault they found is fixed with a test, and the last review, of `8275264d`, found only a danger list too short for a big herd, which is longer now.

## Left

1. Drinks taken while swimming are not remembered (`wild_water.zig`).
2. Three of the last four thirst deaths were herbivores that spent two minutes or so walking to food at over 0.7 thirst, one of them with water 12 m away. Probably they were as hungry as thirsty. Not looked into.
3. Ideas 3 to 6 of [smarter animals](animal-minds.md).
