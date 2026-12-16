# Dinosaurs starving and going thirsty beside a fence

Status: done (the feeding half is on `dev`; the turning half and the banks moved to item-40)

Matt, 2026-12-15 05:16 UTC, with a picture from his park (Day 15): "Brachiosaurus died of starvation in an exhibit full of trees and herbivore feeders." Thread "Fix Brachiosaurus starving beside food". The feeding half is on `dev`. The turning half is not: it broke three tests, and the walker is grok-15's task (dinosaurs stuck on fences, `docs/handoffs/dino-fence-stuck.md`), so it is left there with everything found below.

## Done

- b5d6ac2 (`scripts/entities/dinosaur.gd`, `scripts/entities/water_habitat.gd`, `scripts/contain_test.gd`):
  - Since the collision pass (3051091) a fence stops a long body short of a tree or feeder beside the fence. The errand needed the animal on the goal cell (`cell() == _goal_cell`, browse by adjacency), so it went idle, picked the same nearest tree again (`_nearest_tree` is deterministic and an unbrowsed tree stays leafy) and walked at it until it starved. Now a mouth that reaches counts: `_mouth_at(p, more)` = within `head_front + HEAD_REACH` (2 m, the library's own reach in `walkStep`) with no fence between (`clear_ground_to(p, true)` reaches over water, rocks and buildings, only a fence stops it). Browsing adds `CROWN` 3 m.
  - Food it gives up on (stood still `STILL_GIVE_UP`, or arrived and could not eat) is remembered for `MISS_TIME` 120 s, at most `MISS_MOST` 4 cells (`_miss`, `_was_missed`), and `_nearest_tree` and `_go_feeder` pass those over, so it goes to another tree or the feeder. Not saved.
  - A swim or wade errand (`TO_SWIM`, "Going for a wade") never gave up: a Brachiosaurus stood by the fence with one waypoint left until it died of thirst. `Dinosaur._stood_still(dt)` now holds the stand-still count for `_act`'s errands and `WaterHabitat` (both `TO_SWIM` branches call `finish` after `STILL_GIVE_UP`).
  - `--containtest` gained two checks: a hungry Brachiosaurus browses a giant tree on the cell inside the fence (from 3.9 m), and a tree it gave up on is passed over.

## Measured

Matt's save `new-showcase.json` from `mjapc` (05:16 UTC, Day 15, seed 3, 192 cells), with Brachiosaurus #28, #29 and Triceratops #2 revived (copy in the cloud project files `brach-fence/brach-revived-save.json`, with the probe logs), 24,000 frames at `--speed=4` (about 3.3 game days), probe `brach-fence/probe_all.gd` (hook in `main.gd`: `if _args.has("brachprobe"): add_child(_test_script("brach_probe").new())`).
- Old code (`park-probe-old-code.log`): both Brachiosaurus and Triceratops #2 die at frame ~3,300 without eating or drinking once (#2 stands at (78, 41) "Going to drink" to (66, 44), route never shrinking). Spinosaurus #13 starves at frame 4,965 in every run, old code or new: not looked at.
- Runs of the same code on the same save differ a lot (one old-code run lost 22 dinosaurs, another 6), so compare several runs, never one.
- With the feeding fix alone, both Brachiosaurus browse at once (hunger 0.55 to 0.02) but later die of thirst, wedged nose to a fence.

## Choices made

Mine, not confirmed by Matt: `MISS_TIME` 120 s, `MISS_MOST` 4, `CROWN` 3 m, `HEAD_REACH` 2 m (as the library), the swim and wade give-up at the same 8 s as food and water.

## Tests

Full suite 117 of 117 on this push (`tools/test/run_all.sh`). Area: `tools/test/run_all.sh -k 'containtest|dinotest|swimpreytest|parktest'`.

## Left

1. **A long animal with its nose to a fence and its way behind it cannot turn, and dies of thirst.** `walkStep` turns only the short way; the neck at its 1 rad limit blocks that turn, the 0.15 forward creep presses into the fence, `slideAlong` finds nothing toward a waypoint behind, the head-reach rule pops nearby waypoints and then the route is cleared (`DE_BLOCKED`); the script plans the same way again. Tried here (patch `docs/handoffs/brach-fence-backoff.patch`, against dev 7a24ba9): when the turn toward a waypoint behind it (`facing < 0`) is blocked, back off at 0.3 of its walking speed (`backOff`, swept with `bodyTo`), and at a blocked step with its way behind it back off instead of popping or clearing. It fixes the case (test `docs/handoffs/brach-fence-turn-test.gd.txt`, for `contain_test.gd`: fails on `dev`, 19 m off after 1.2 s; passes with the patch, 13.7 s) and `containtest`'s long runs stayed at 58 to 60 of 60, but it broke `dinotest` (Allosaurus #5 died of thirst), `swimpreytest` (the tyrannosaur never waded in after the owner) and `parktest`. Removing the blocked-step half alone did not help. Richer versions (long way round, a backing timer, turning before walking on) wedged medium animals in corners. For grok-15: fold it into its walker fix, or drop it if its own fix covers the case (run the saved test either way).
2. **Dinosaurs pass over a bank they could not drink at.** Goats and pigs already do (`Stock._bad_water`, `stockFindWater`'s bad bank). The same for dinosaurs needs `dinoFindWater` to take the bad bank (the `BankAsk` field exists) and an `AnimalKernel` version step: `native/src/animal_kernel.zig` and `animals.gd` are in grok-12's claim, so it was taken out of this push. grok-15 is asked to make "passed over for a while" the general rule in `_route_to`; water banks belong in that.
3. **Matt's park loses many dinosaurs to thirst in 3 game days**, on the old code too: in different runs Allosaurus #22, #23, #55, Tyrannosaurus #21, Deinonychus, Ankylosaurus, Edmontosaurus, Triceratops #3, #4, Quetzalcoatlus #18, Deinosuchus. Typical: "Going to drink" with the same route for minutes, `still` 0 (so the give-up never fires), e.g. Allosaurus #23 at cell (114, 40) to (125, 53), Triceratops #2 at (78, 41) to (66, 44), Edmontosaurus #5 at (48, 35). Logs in project files `brach-fence/`.
4. Matt's two Brachiosaurus in his own save are already dead; this stops it happening again, it does not bring them back.
