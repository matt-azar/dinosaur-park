# Stalking and senses: the Allosaurus trial (item-216)

Status: done

Matt (2026-12-21): "I want more realistic animal behavior. As an example, I want predators to stalk their prey if applicable to their species. We will probably have to dramatically upgrade stealth mechanics." He picked "Allosaurus trial first" from the plan (a Claude Doc): build the senses and the stalk for one hunter, then show him a video and numbers before going further. He also asked for better animations around the new behaviors.

Overlap: item-142 claims `src/`. This item edits there under rule 13. Item-215 (rest and energy) changes hunting and fleeing at the same time.

## Done

- `src/kernels/senses.zig` (`park.senses`): one set of senses. `exposure` gives how clearly an animal notices a hunter: 1 is alarm, from 0.75 (`uneasy`) it lifts its head and looks. Sight is weaker behind and blocked by hills and trees (`Map.sight`). Scent carries only downwind. Sound comes from how fast and how heavy the hunter is.
- Prey dinosaurs (`herd.notice`, `herd.alert`) and livestock (`kernels/animals.zig`) both use it, for every hunter. The owner's scent (`hunting_owner.noticesAt`) uses the same `scentRange`, with unchanged results.
- `src/game/dinosaurs/stalking.zig`: the stalk, for species with `ecology.Profile.stalks` (Allosaurus only). It creeps to posts that are nearer, downwind and among trees, freezes while the prey or a herd mate watches it, switches to a nearer herd member, charges if watched from under 20 m, and gives up if spotted from beyond 30 m. It stalks for up to 100 s (other hunters 45 s).
- Poses (`kernels/pose.zig`, `dino_rig.zig`): a stalking hunter lowers its body 17% of hip height on bent legs with its neck reached out low and its tail still. A watching herbivore holds its neck tall and its head level. Species that do not stalk only duck (0.35).
- No new save state: the watch state, its focus and the plan's timer carry the alertness.

## Measured

24 reserves of 256 cells, 90,000 ticks (12.5 game days), same seeds, ReleaseSafe in the cloud. Before is dev `ff94a460`, with item-215's rest and tiredness. After is that plus this item:

| | Before | After |
| --- | --- | --- |
| Allosaurus stalks that reach a rush | 21% of 381 | 63% of 428 |
| Allosaurus kills of living prey | 323 | 333 |
| All kills in the reserve records | 745 | 767 |
| Starved | 52 | 60 |
| Died of thirst | 111 | 105 |
| Carnivores, herbivores, livestock left | 806, 2977, 1054 | 817, 3007, 973 |
| Tyrannosaurus stalks that reach a rush | 27% of 316 (130 kills) | 18% of 296 (116 kills) |
| Quetzalcoatlus kills | 76 | 100 |

The same comparison before item-215 landed gave 20% and 62%, with 51 and 49 starved, so the starvation difference (52 to 60 over 24 reserves) looks like noise between runs, but it is worth watching in the next stage. About half of the successful Allosaurus stalks are charges started because the prey looked at it from under 20 m. The rest came within its ordinary rush distance unseen. An early figure of 32% before the change came from only 4 reserves. Tick cost: 45,000 ticks of one reserve took 2.20 to 2.21 s before and 2.20 to 2.24 s after on one thread.

## Review

An independent review of `51c0c65c` found three hunting bugs, all fixed in the next commit with tests: switching to a nearer animal kept the old stalk's clock and could end the rush at once, a stalk that was given up still sent the pack charging, and the first route after a switch led to the old animal. Two limits it named are under Left.

## Choices made

Not confirmed by Matt: the 0.75 look-up threshold, scent at 85% of the sight radius, the 20 m charge and 30 m give-up distances, the 100 s limit, and the pose figures. Kept from his earlier calls: no stealth on foot in parks and no on-screen notice when something hunts you.

## Tests

- `zig build test`: `src/game/dinosaurs/stalking_test.zig` (sight behind, trees, hills, scent, sound, freezing while watched, an identical replay from a checkpoint mid-stalk).
- `tests/run_all.sh -q`

## Left

Matt saw the video and the figures and chose "Yes, continue the plan" (2026-12-21 23:08 UTC). The stages, in order, each a separate item because they edit the same files:

1. All prey and livestock: an uneasy stage for goats and pigs, the same extra hiding for a creeping or frozen hunter as in `herd.notice`, and each prey species' own best sense and alarm response (table in the plan doc).
2. The other hunters, one style at a time, Tyrannosaurus first (its stalks reach a rush 18% of the time, down from 27%): scent tracker with a short ambush. Then Deinonychus as a loose night pack, Spinosaurus on the shoreline, Quetzalcoatlus in the open. Deinosuchus keeps its lunge.
3. The player on foot in the reserve, including being stalked. No on-screen notice, and no stealth on foot in parks.
4. Played dinosaurs. `herd.alert` ignores a played animal because it is not in the hunt or patrol state. It must count as a threat by how it moves and shows. `lurker.exposure` (item-221) is the visibility factor for a played ambusher: pass it as `Hunter.seen`.
5. Longer balance runs, then a full test pass. Watch starvation (52 to 60 in the trial).

Show Matt a video and paired figures for the hunters. Improve the animations around each new behavior along the way (Matt). Keep kills within about 25% of the figures above.

The plan is https://claude.ai/artifact/9QsNi56CiuNA7eKAbhSmdG . The measuring and filming scripts are in the project files, `animal-behavior/lab/`: `build.sh NAME REF` and `run.sh NAME` run 24 paired reserves in about a minute, `director.py` and `roll.sh` film one hunt under xvfb in a throwaway copy of the repository. Their paths assume `~/lab` and `~/film`.

- `calls.hears` (item-219) can use `park.senses.soundRange` when it wants more than plain distance.
- Rain does not hide sound yet.
- Livestock use the same senses but not yet the extra hiding an Allosaurus gets from creeping low, freezing and standing among trees (`herd.notice`). That comes with stage 2.
- Scent and sound are only searched out to the sight radius / 0.75, so a hunter running flat out can be audible farther than any animal looks for one.
