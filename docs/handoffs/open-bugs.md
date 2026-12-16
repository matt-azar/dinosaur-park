# Open bugs

Status: done (stepping and feeders are on `dev`; the vehicle work moved to item-36 and item-37)

Grok Build@dellpc. Three pieces: a reserve steps without reading the camera, vehicles stop for people and stay off buildings, and feeders, the stand's name, and a or an. Each piece has its own handoff.

## Reserve stepping

## Done

`5f3d5683` A reserve steps every living dinosaur every third tick, staggered by its number, and every tick while it is hunting, fleeing, fighting, swimming, or within 40 m of the owner. The camera is not read. A park still steps every dinosaur every tick. Details in `docs/handoffs/reserve-stepping.md`.

## Measured

On `dev` after the feeder commit, the showcase `--ticks=300` line did not move when the schedule landed. The reserve `--stock --ticks=600` line moved (`habits`, `pos`, `needs`) and Low and Ultra printed that same line. `animals tick` on a 376-dinosaur reserve fell from 7.34 ms to 4.41 ms in the worktree measurement. Eight-day kills on seeds 1-4 stayed inside the old seed spread. Figures are in the piece handoff.

## Vehicles

## Done

People, staff, repair parking and the routing weights are on `dev` (`fea5cdd0`, `50364462`). Walls were not pushed: the line-1 bus cannot turn off the shared stop into a 6 m opening without entering the food building or the fence. That departure is item-36. Guests yielding and the jeep camera were not started. They are item-37. Details in `docs/handoffs/vehicle-people-buildings.md`.

## Measured

`busfencetest` on the vehicle patch, walls off: everything in the finished runs passed except `through_shut` 40, a stopped body on a fence, not a center line through a shut gate. People run down stays the patch's earlier showcase figure (1,061 ticks before, 264 after). Yield and the jeep camera were not run.

## Feeders and names

## Done

`fcafe6eb` The `"juniper"` stand shows as Brassclaw Grill. An exhibit whose Herbivore Feeders cover what its herbivores eat takes most meals from the feeders and still takes 15% from the land. A or an follows the word's first sound (`Article.choose`), including the hatch notice that read "A Edmontosaurus". Details in `docs/handoffs/feeders-and-names.md`.

## Measured

Reserve `--stock --ticks=600` did not move. Showcase grass use fell a little: four feeders are 1,600 kg a day and do not cover every herd. The lines are in the piece handoff.

## Choices made

- Brassclaw Grill. The theme key stays `"juniper"`.
- One Herbivore Feeder counts as 400 kg of plants a day. At full coverage, 15% of eating decisions still take the land. Both figures are ours, 2026-12-15.
- Near the owner, for the step schedule, is 40 m. The notice distances live only in GDScript.
- Parks are not put on the third-tick schedule.

## Tests

Feeder push: import, quick tier 18 of 18 including `articletest`, `scenerytest`. Stepping push: import, quick tier 18 of 18, `behaviortest`, and the reserve `TICKS` pair at Low and Ultra. The whole suite waits until the vehicle piece lands or this item ends.

## Left

- The shared-stop departure is item-36. Guests yielding and the jeep camera are item-37. Delete each patch in the push that replaces it.
- Juniper remains in `docs/handoffs/assignments.md` and `docs/handoffs/living-paleoart.md` on purpose.
- The reserve kill comparison is 8 days, not 40.
