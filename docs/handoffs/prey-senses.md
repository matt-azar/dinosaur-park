# Prey and livestock senses by species (item-224)

Status: done

Stage 1 of the plan that follows the [Allosaurus trial](stalking-senses.md#left). Each prey species, goats and pigs get their own best sense and their own response to a hunter. Matt approved the plan on 2026-12-21 ("Yes, continue the plan").

Overlap: item-142 claims `src/`. This item edits there under rule 13.

## Done

- `park.senses.Keen` holds a species' sight, nose and ears beside an ordinary animal's. Dinosaurs have it in `ecology.Profile.keen`, goats and pigs in `kernels/animals.zig` (`nature`, not in saves). Sharper ears or a sharper nose only make an animal look up earlier. It still runs from what an ordinary animal would run from, or from what it sees.
- One `stalking.shows` says how much of a creeping hunter shows (low, still, among trees). Prey dinosaurs and livestock both use it, so an Allosaurus can now hide from goats and pigs too.
- Goats and pigs have the uneasy stage: they stop, lift the head and turn to what they half notice (`stock_day.uneasy`). A hunter after other prey only makes them look.

| Species | Senses | Alarmed |
| --- | --- | --- |
| Thescelosaurus | sight 1.15, ears 1.3, nose 0.8 | runs, each to a side of its own |
| Goats | sight 1.2, ears 1.25, nose 0.8 | bolt each its own way instead of bunching |
| Edmontosaurus | ears 1.4 | the herd runs one way, anyone who bolts calls, and mates up to 60 m look up |
| Triceratops | nose 1.4, sight 0.85 | a guard that notices rouses the others within 28 m (every 20 s at most), and the young get behind them |
| Stegosaurus, Ankylosaurus | nose 1.3, sight 0.7 | the same, and within 18 m of a carnivore they stand tail first and look back |
| Brachiosaurus | sight 1.3, nose 0.8 | healthy adults carry on and call every 20 s at most, other herbivores and livestock within 40 m look up, their young come close |
| Pigs | nose 1.5 | bolt together, big ones may stand (as before) |

- An animal with thirst or hunger above 0.6 goes on to water past a mere hint, and only looks up at a herd mate's alarm when the hunter is over 20 m away. Without this whole Edmontosaurus herds kept running and twice as many died of thirst.
- A guard whose own kind is being hunted reacts from the uneasy level.

## Measured

24 reserves of 256 cells, 90,000 ticks (12.5 game days), same seeds, ReleaseSafe in the cloud. Before is dev `2340ba01` (with item-222, pigs raiding nests). After is that plus this item.

| | Before | After |
| --- | --- | --- |
| Kills of living prey by AI hunters | 688 | 767 |
| All kills in the reserve records | 843 | 888 |
| Starved | 53 | 38 |
| Died of thirst | 89 | 61 |
| Carnivores, herbivores, livestock left | 835, 2772, 1024 | 828, 2811, 929 |
| Goats, pigs killed | 102, 132 | 158, 115 |
| Allosaurus stalks that end close, unseen | 56% of 355 | 50% of 380 |
| Tyrannosaurus stalks that end close, unseen | 12% of 217 | 11% of 235 |

Goats pay for scattering: about half again as many are killed, and 9% fewer livestock are left at the end. Bunching goats (`nature.bunch` 0.7) lost 124 against 105 before in an earlier run of the same seeds, so that is the knob if goats become scarce. Tick cost, measured before the review fixes: 45,000 ticks of one reserve took 2.6 to 3.0 s before and 2.5 to 2.7 s after on one thread.

## Review

An independent review found seven bugs, all fixed: tails turned toward guests, uneasy animals ignoring thirst, a guard's warning lost after a mere hint, one-tick-old cover for hunters, a played goat being turned, livestock bolting from sound too far away or across fences, and warnings that skipped hungry animals.

## Choices made

Not confirmed by Matt: every figure in the table above, the 0.6 need level, that goats notice hunters after other prey, and that goats scatter at the price above.

## Tests

- `src/game/dinosaurs/prey_test.zig`: early warning against alarm, sight by species, the tail stance, the herd's shared direction and call, the calm Brachiosaurus, uneasy and scattering goats.
- `routine_test.zig`: mates beyond 28 m of a calling Edmontosaurus now look up instead of ignoring it.

- `tests/run_all.sh -q`. The same 9,000 ticks on one thread and on four with a save and reload halfway end in the same bytes.
- Looked at in the Godot frontend in the cloud (software drawing): a Stegosaurus with its tail toward a large carnivore, and an uneasy goat with its head up. Not seen on a real GPU or on foot. No video.

## Left

- Stage 2 onward stays in [stalking-senses.md](stalking-senses.md#left). The After column above is its baseline.
