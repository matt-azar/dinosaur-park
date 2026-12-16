# A playable park from launch to Continue · item-87
Status: open

## Done
Codex@dellpc · December 16, 2026. 8f54f66 added a shared title and loading stage, six live animals, seed and size previews, a staffed example, settings, notices, slot browsing, Continue and Return to title. A startup argument can still open a particular file.

## Measured
A new small island with seed 12345 has 6,559 water cells before construction. The operations example leaves 6,446 at tick 3,320. The player sees seven dinosaurs, nine guests and $42,302. The CLI registry has 24 staff. The initial test log used the operations actor list (19) for staff, which counts a different group.

## Choices made
Use a native starter island and an optional reference capture. The generated starter works without a packaged save. The launcher can supply the equivalent checkpoint for faster first play. Use an isolated preview worker and keep model resources resident through a change of scene. No changes to Zig 0.17.1, the shared RNG or native module imports. Geonomos stays separate.

## Tests
The debug viewer passed --title-test on dellpc with four threads and the model pack. The check clicks the visible controls, types a seed, submits the existing operations example through the command queue, opens Finance, saves, releases the session, chooses Continue and then loads the slot again. All three digests agree. Pictures under ~/.cache/dinopark-agents/shots/item-87, prefix first.

## Left
Review the release pictures including a tall window. Check the exit slot and distinguish active staff from the count of all operations actors. Mode launches belong with 81–83. A playable migrated Godot showcase waits on 96. The standalone distribution's third-party notices belong to 84.
