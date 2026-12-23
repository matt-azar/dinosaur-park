# Pack roles and learning from experience

Status: done

Topics 4 and 5 of [smarter animals](animal-minds.md) (item-267). Matt (2026-12-23): "Do all 6."

## Done

**Pack roles** (`parts` and `waits` in `src/game/dinosaurs/stalking.zig`). Only kinds that hunt as a pack, which is Deinonychus, in every mode.

- With three or more on the stalk, the oldest drives the prey, or the oldest two of a pack of five or more. The rest go round, crouched and 28 m or more away, to where the prey is likely to bolt (`herd.bolts`), and lie down there.
- Once all are in place the driver runs in. The others stay down until the prey is 11 m or 1.5 s away, turns off, or stands or is cornered with a driver on it, and then go for it from the front.
- Prey that watches the driver no longer freezes the whole pack. The others go on round it.
- Nothing about roles is saved. They follow from who is stalking and where they are, so a pack that loses its driver picks the next one.
- Two hunters still come from two sides at once, as before.

**Learning** (`src/game/dinosaurs/lessons.zig`). All carnivores, in every mode.

- A blow from prey makes a hunter wary of that kind, by the share of health it cost. All there is to learn at 40%. Packmates on the same hunt learn half of it, also when one of them dies. A full chase in vain teaches a little (0.12).
- A wary hunter leaves that kind of dinosaur alone (from 0.35) and looks at other prey first. It minds young and crippled animals less.
- It fades by half in two reserve days. A kill of that kind halves it. Hatchlings start with half of what their mother knows.
- Hunger wins: wariness counts in full up to 0.6 hunger and not at all from 0.95.
- Goats and pigs teach too, but are only ranked lower, never refused, so an exhibit's hunters still eat.
- Saves: optional section, bit 8192 of the DIN1 header, last. Older saves open with no lessons.

## Measured

24 hunts a row on a flat field in daylight, two minutes each, same seeds before and after:

| Pack and prey | Killed before | Killed after |
| --- | --- | --- |
| 5 on grown Edmontosaurus | 7 in 112 s | 20 in 90 s |
| 3 on grown Edmontosaurus | 0 | 3 in 101 s |
| 5 on Thescelosaurus | 24 in 39 s | 24 in 36 s |
| 3 on Thescelosaurus | 24 in 37 s | 24 in 39 s |

No hunter died in any of them. These rows are from before the review fix below.

One ordinary reserve of 256 cells for 45,000 ticks (6 days) ran before and after: 18 and 22 animals killed, 4 by Deinonychus in both, 3 and 4 Deinonychus lost. One run each, so it only shows that nothing broke.

In a crowded reserve (`--stock full`, 1,100 dinosaurs) nearly all Deinonychus and Quetzalcoatlus die on the first day, mostly to Brachiosaurus and Triceratops. That is the same without this change.

## Choices made

Not confirmed by Matt: every figure above, and that the oldest drives.

## Tests

```sh
tests/unit.py crew: lessons: stalk
tests/changed.py
```

The full suite passed at `b9909ed0`. One hunt on an ordinary reserve was watched from above in software drawing, following one hunter: it stalked, lay still, struck and ate. The camera was too near to show the whole pack at once. Nothing was run on `dellpc`.

One thread, and two threads with a restart halfway, gave the same bytes over 45,000 ticks on that reserve and 12,000 on the crowded one.

## Review

An independent review found no fault in saves or memory. It found that packmates stayed down while the driver fought prey that stood its ground, that a pack learned nothing from a pig or goat that killed one of them, and that other kinds of hunter could be taken for one lying in wait from over 60 m. All three are fixed, the first two with a test. The recheck found that a driver behind a large cornered animal still did not count, which is fixed with a test too.

## Left

1. The played animal does not learn on the player's behalf, and nothing on screen says what a hunter has learned.
2. Idea 6 of [smarter animals](animal-minds.md).
