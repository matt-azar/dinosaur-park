# Played Quetzalcoatlus swoop, carry, drop and fall damage (item-190)

Status: done

Matt's asks (2026-12-20, 11:05 and 11:06 UTC, voice typed):

- "If Quetzalcoatlus is flying low enough, make its attack a swoop down that can pick up a goat, pig, or person. Allow it to attack guests when the player is controlling it."
- "while carrying a gassed pig or goat. Clicking the attack button again drops the animal or person. Add fall damage." ("gassed" read as "grabbed".)

## Done

- `src/game/player/played_swoop.zig`: the played flyer's attack in the air (`played_animal.act` sends `.interact` here while it flies). Within 20 m of the floor under it (`swoop.low`, ground, water or treetops as the glider sees them), attack picks the best goat, pig or guest ahead and below (60 m ahead, about 60° either side) and swoops: the glider flies the tick with full forward stick, then `guide` bends the velocity toward the prey at 2.2 rad/s and keeps at least 14 m/s. The feet close when the prey passes within 2.2 m of them (segment test, so a fast pass does not skip it). After a grab or a miss it pulls up for 1 s toward a 20° climb. A miss: passed it, prey gone or taken, 4 s, or stalled against a tree or building.
- Carry reuses the AI's carry: livestock gets `air.carry` on the flyer and `carrier` on the row, so `wild_flight.aloft` keeps every hunter and forager off it, and it is held off its herd's steps with `SF_CONTROLLED` (`animal_control.holdStock`, released with `releaseStock`). It hangs where the AI's kills hang (`wild_flight.hold`, now shared). A guest row is `FROZEN` (the guest kernel leaves it alone, it is still drawn) and moved under the feet.
- Attack again drops it with the flyer's velocity. It falls under gravity with light drag. Landing in the flyer's feet (the flyer lands), leaving the animal, a dart or the flyer dying all let go the same way.
- `src/game/survival/fall_damage.zig`: one curve. No harm up to 3 m, all health at 15 m, a drop into water counts 35% of its height. Livestock loses that share of health through `hunting.harm` (deaths count as kills by nothing, the carcass stays). A guest: 0.75 or more dies (`fatalityAs "fell"`), more than 0 is a `.fall` emergency for the medics, unhurt rejoins the party or walks back to the nearest path. A hurt guest whose party is in a building or on a ride lies where the guest fell until the party is on foot again.
- Saved with the owner as an optional `GRIP` section after `ANML` (`owner.State.grip`): older saves read unchanged. A load checks it (`swoop.validate`) and frees a held animal or guest whose flyer is gone.
- HUD (`mission_hud.animalOnly`): "G or click: swoop" when low enough, "G or click: drop the goat" while carrying. Refusals show "Fly lower to swoop" or "Nothing to grab ahead" (`presentation/mission.zig`).
- Review (subagent, read only) found 5 issues, all fixed before the push: `moveStock` grounded a falling goat in one tick (now skips one in the grip), stuck `SF_CONTROLLED`/`FROZEN` on reset paths (now `free`), fatal drops lost while a party was in a shop (now waits), goats landing on buildings or trees (now `nearestWalkable`), taking over a goat in the grip (refused).

## Choices made (not confirmed by Matt)

- "Low enough" is 20 m over the floor. Treetops count as floor, so a guest under a tree can't be grabbed from above.
- Guests: only a party's followers or a guest alone. A leader with followers is not taken: the followers keep beside the leader in the guest kernel and would trail along the ground under the flyer. Staff and the owner are not taken.
- No load on the flight: a 40 kg goat or a guest doesn't slow or weigh down the glider.
- A carried guest is drawn standing (the guest mesh has no dangling pose); a carried goat or pig keeps its standing pose.
- The grab itself doesn't hurt; only the fall does.
- No new news or reputation event for a snatched guest beyond what the fall's emergency or death already brings.

## Tests

- `src/game/player/played_swoop_test.zig` (5 tests, names start "played flight:"): goat grab, carry, save mid-carry, too high, nothing ahead, 40 m drop kills it; pig low drop unhurt and set down on landing; leaving the animal lets go; a darted flyer drops a goat that falls over several ticks and dies; a guest grabbed in a park and dropped from 9 m becomes a `.fall` case. `fall_damage.zig` has its own test.
- To run one area, add a temporary filtered test of the `unit` module (not `park`: game tests live in `src/unit.zig`) to build.zig, for example `b.addTest(.{ .root_module = unit, .filters = &.{ "played flight", "fall damage" } })`, and don't commit it. 63 of 63.
- `zig build test`: 1,309 of 1,310. `tests/run_all.sh -q`: 1,358 of 1,359. The one failure in both is the input diff for Shift in walk mode, from 5761cc7e (Shift toggles crouch), not this item.

## Left

- Not seen on a GPU or played by hand. No pictures.
- No struggle or dangle poses for what is carried.
- AI flyers still only carry kills home; they don't swoop.
