# Achievements and records · item 95
Status: done

## Done

The [medal list and checks](../../engine/src/game/progression/achievements.zig) follow [the shipping achievements](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/achievements.gd). The 30 entries include the 12 hatching awards, collection, exhibit and park progress, guest counts, profit, ratings, park age, goals, piloting and the secret. Browse them from the title or the owner's office. The last medal stays hidden until earned.

Official exercises can earn Passed with Honors. Each official mission has its own fastest time. Practice copies, edited layouts, sandbox, reserve and survival cannot set official scores or award ordinary park medals. Mission saves stay out of the park slots. The editor permits removing an ordinary dinosaur while retaining the mission subject. That removal is unavailable in the running challenge.

## Measured

- A clean park earned Breaking Ground, Open for Business, First Exhibit and Edmontosaurus. After continuing the park and using a separate sandbox, the stored profile still matched the live awards. Entering a reserve, leaving and returning kept the same records.
- The exercise check earned its medal on UTC day 20901. A second win kept that date. Official Summit Run times of 877, 980 and 562 ticks left 562 as the best. A 192-tick practice time left it unchanged after restart.
- The White Whale now recognizes both a regular encounter and the scripted final charge. Earlier checks looked only for the ordinary death animation. A retreat at partial health, a sandbox encounter and an authored exercise earned nothing. The final charge earned its medal once and kept its original date when the story advanced.

## Choices made

The profile keeps stable names, first earned dates and the fastest official tick counts in `achievements.json`. The writer syncs a temporary file before replacement. Loading an earlier island cannot clear a player's medals or restore a slower time. Unknown or repeated keys fail validation. The date uses the UTC day for both presentation and storage.

## Tests

See the two [profile checks](../../engine/src/game/progression/achievements.zig), [editor and mission checks](../../engine/src/game/missions/scenario_test.zig), and the viewer's `--title-test` and `--challenge-test`. Use a fresh `PARK_PROFILE` for each viewer run. The latter tests drive the actual title, continue, record and practice screens. The secret medal check supplies the two outcome states directly. The [story handoff](engine-story.md) covers how play reaches them.

## Left

Verify profile locations and write-error messages on the target platforms during the release checks. The current run covered Linux on dellpc.
