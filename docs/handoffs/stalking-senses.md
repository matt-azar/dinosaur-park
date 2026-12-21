# Stalking and senses: the Allosaurus trial (item-216)

Status: open

Matt (2026-12-21): "I want more realistic animal behavior. As an example, I want predators to stalk their prey if applicable to their species. We will probably have to dramatically upgrade stealth mechanics." He picked "Allosaurus trial first" from the plan (a Claude Doc): build the senses and the stalk for one hunter, then show him a video and numbers before going further. He also asked for better animations around the new behaviors.

Overlap: item-142 claims `src/`. This item edits there under rule 13. Item-215 (rest and energy) changes hunting and fleeing at the same time.

## Done

- `src/kernels/senses.zig` (`park.senses`): one set of senses. `exposure` gives how clearly an animal notices a hunter: 1 is alarm, from 0.75 (`uneasy`) it lifts its head and looks. Sight is weaker behind and blocked by hills and trees (`Map.sight`). Scent carries only downwind. Sound comes from how fast and how heavy the hunter is.
- Prey dinosaurs (`herd.notice`, `herd.alert`) and livestock (`kernels/animals.zig`) both use it, for every hunter. The owner's scent (`hunting_owner.noticesAt`) uses the same `scentRange`, with unchanged results.
- `src/game/dinosaurs/stalking.zig`: the stalk, for species with `ecology.Profile.stalks` (Allosaurus only). It creeps to posts that are nearer, downwind and among trees, freezes while the prey or a herd mate watches it, switches to a nearer herd member, charges if watched from under 20 m, and gives up if spotted from beyond 30 m. It stalks for up to 100 s (other hunters 45 s).
- Poses (`kernels/pose.zig`, `dino_rig.zig`): a stalking hunter lowers its body 17% of hip height on bent legs with its neck reached out low and its tail still. A watching herbivore holds its neck tall and its head level. Species that do not stalk only duck (0.35).
- No new save state: the watch state, its focus and the plan's timer carry the alertness.

## Measured

24 new reserves of 256 cells, 90,000 ticks (12.5 game days), same seeds, ReleaseSafe in the cloud. Before is dev `ff94a460`, with item-215's rest and tiredness. After is that plus this item:

| | Before | After |
| --- | --- | --- |
| Allosaurus stalks that reach a rush | 21% of 381 | 62% of 407 |
| Allosaurus kills of living prey | 323 | 338 |
| All kills in the reserve records | 745 | 796 |
| Starved | 52 | 57 |
| Died of thirst | 111 | 101 |
| Carnivores, herbivores, livestock left | 806, 2977, 1054 | 806, 2961, 977 |
| Tyrannosaurus stalks that reach a rush | 27% of 316 (130 kills) | 17% of 287 (117 kills) |
| Quetzalcoatlus kills | 76 | 117 |

The same comparison before item-215 landed gave 20% and 62%, with 51 and 49 starved, so the starvation difference is within the noise between runs. About half of the successful Allosaurus stalks are charges started because the prey looked at it from under 20 m. The rest came within its ordinary rush distance unseen. An early figure of 32% before the change came from only 4 reserves. Tick cost: 45,000 ticks of one reserve took 2.20 to 2.21 s before and 2.20 to 2.24 s after on one thread.

## Choices made

Not confirmed by Matt: the 0.75 look-up threshold, scent at 85% of the sight radius, the 20 m charge and 30 m give-up distances, the 100 s limit, and the pose figures. Kept from his earlier calls: no stealth on foot in parks and no on-screen notice when something hunts you.

## Tests

- `zig build test`: `src/game/dinosaurs/stalking_test.zig` (sight behind, trees, hills, scent, sound, freezing while watched, an identical replay from a checkpoint mid-stalk).
- `tests/run_all.sh -q`

## Left

- Matt's verdict on the trial.
- Then, as separate stages: a wary stage for livestock and tuning for all prey, stalking for the other hunters that suit it (Tyrannosaurus is spotted more often now), the player on foot, played dinosaurs. `herd.alert` still ignores a played animal because it is not in the hunt or patrol state. The played-dinosaur plan needs it to count as a threat by how it moves and shows. `lurker.exposure` (item-221) is the visibility factor for a played ambusher: pass it as `Hunter.seen`.
- `calls.hears` (item-219) can use `park.senses.soundRange` when it wants more than plain distance.
- Rain does not hide sound yet.
