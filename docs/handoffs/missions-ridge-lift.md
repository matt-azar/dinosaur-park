# Ridge Lift mission and a stocked Tables Turn (item-203)

Status: open

Matt (2026-12-20 23:53 UTC): "Add #2 -- ridge lift. Also, for the T-rex mission "The Tables Turn", make the island fully stocked so that the owner can't just focus on you." #2 is Ridge Lift in the plan doc "Missions: rebalance and new missions" (thread "Plan better balanced and new missions").

Overlap: item-142 claims `src/game/`, `src/presentation/`, `src/ui/` and `src/view.zig`. This item edits there under rule 13 (Matt's direct ask) and claims only this handoff.

## Done

- **Ridge Lift** (`scenarios/list.zig` `.ridge`, after Summit Run). The player is a grown female Quetzalcoatlus at cell (58,100) on the slopes below Summit Run's peak (the authored Summit island, stocked as Summit Run is). A steady south wind blows. Seven markers in order, cells (44,146) peak, (22,142), (88,132), (20,116), (110,97), (40,30), then a landing at the beach (132,38). A marker counts when the flyer is in the air within 20 m of it (horizontally); the beach counts when it has landed within 20 m. Flapping is limited to 10 s in all: every tick of Climb (Space), taking off included, and the automatic beats that keep it off water or ground it cannot stand on. Taking off needs wing time left. Out of wing time it can glide on and land by the beach, but touching down anywhere else, or skimming the ground or water, loses with "Your wings gave out before the beach." The HUD line shows the marker, its distance and the wing time left; the compass and map mark the next marker with Summit Run's flag.
- **Ridge lift** (`src/world/thermals.zig` `ridge`): wind that meets a slope rises at wind speed times the sine of the slope (measured 10 m upwind over ±10 m), fading by e every 35 m above the ground; the lee sinks at half that. `rising` is now thermals plus ridge lift, so the variometer and glider use both. The wind is `hunting_owner.wind`, the one the animals already smell by, at 9 m/s times its strength (`owner_motor.sky`). So every played glider (parks, reserves, missions) now gets ridge lift. A mission can fix the wind (`Definition.wind`, Ridge Lift: toward north at 0.8, 7.2 m/s), which also fixes the scent wind there.
- `played_flight.stepWith(..., flaps)` limits flapping without a second flight model: with `flaps` false the stick's climb is clamped to zero and the automatic flapping over water is off.
- **The Tables Turn stocked** (`list.zig` rex `.stock = true`): the island is stocked as a reserve (98 dinosaurs and 36 livestock on the default seed), clear of the rex's start and the owner's hiding place (`mission_layout.stock`, shared by setup and the mission editor). The owner is now the traveler the AI hunts (`hunting_owner.prepare`), so wild carnivores stalk him by scent and sight like any hunter. If another carnivore reaches him first the mission is lost: "Another carnivore got the owner first." (`Reason.runner_taken`). The owner minds the closest grown carnivore on the ground within 40 m, wild or played (`mission.threat`): within 18 m with a round loaded he stands and shoots instead of running (`evade`). The developer editor's `stock` field now applies to The Tables Turn too.
- Tests: `mission_play_test.zig` "Ridge Lift passes markers in order and wins on the beach" (wind and lift on the first peak's faces, wing time spent only while flapping in the air, markers only in order, landing wins) and "Ridge Lift ends when a flyer out of wing time touches down short of the beach". The two owner duel tests use `Fixture.unstocked(.rex)`, and the two developer-herd tests set `"stock":false`, since a typed herd is added to the stocking otherwise. Ridge added to the editor and HUD layout loops.

## Measured

- Ridge course, in a Python port of `owner_motor.soar` and the ridge field with a simple autopilot (not in the repo): about 95 s to the beach, about 10.1 s of flapping (just over the budget; a person who uses the slopes better needs less). The start is at dawn, so thermals are nearly nil and ridge lift does the work. Not flown in the real sim end to end, nor by hand.
- Tables Turn with an idle rex, 8 seeds of 9,000 ticks (`park commands rex.dpz begin.json 9000 --seed N`): another carnivore took the owner in 5 (after 84 s, 220 s, 312 s, 345 s, 167 s), the rex died in 3 (two shot after 4.5 and 9 min, one killed by a wild carnivore). So the island is now dangerous to both. No active-rex bot was run.

- An independent review (subagent, 2026-12-21) found the HUD, compass and starting heading followed the hidden owner instead of the flyer, the editor's start cell did not move the flyer, take-off and water beats cost no wing time, and the owner spent rounds on sleeping carnivores. All fixed in the second commit.

## Workarounds

- `Id.ridge` sits after `.summit`, so mission saves made before this change decode the later missions one place off. Validation rejects most of them. Accepted under the no-backward-compatibility rule.

## Choices made (not confirmed by Matt)

- Wind 7.2 m/s from the south; ridge lift figures (9 m/s per unit strength, 35 m depth, half-strength lee sink); markers 20 m; 10 s wing time; the course cells and the beach landing; losing on touching down out of wing time.
- Ridge lift for all played gliders, using the existing scent wind (one wind for the island).
- Losing The Tables Turn when another carnivore gets the owner (rather than counting it as a win or letting the mission go on). The owner's 40 m awareness and 18 m stand-and-shoot rule.

## Tests

- `zig test -j2 --test-filter "Ridge" --test-filter "win-retry" --test-filter "scenario" --test-filter "mission" --test-filter "developer" --dep content --dep park --dep sdl --dep inputdiff_godot --dep inputdiff_accepted --dep inputdiff_known -Mroot=src/unit.zig src/ui/clay/layout.c -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -Msdl=src/web/sdl.zig -Minputdiff_godot=tests/fixtures/inputdiff/godot-0.3.1.tsv -Minputdiff_accepted=tests/fixtures/inputdiff/accepted.tsv -Minputdiff_known=tests/fixtures/inputdiff/known.tsv` (127 of 127).
- `park challenge ridge --save ridge.dpz`, `park challenge rex --save rex.dpz`, then `park commands rex.dpz begin.json 9000 --seed N` with `begin.json` = `[{"tick":0,"action":{"scenario":{"begin":{}}}}]`.

## Left

- Matt to fly Ridge Lift and play The Tables Turn by hand. Not seen on a GPU.
- The marker is Summit Run's flag pole on the ground; a marker in the air (ring or balloon) would read better for a glider.
- Thermals are not used by the course (dawn). A later start time would add them.
- A real-sim autopilot test for the full course (the ported check is not in the repo).
