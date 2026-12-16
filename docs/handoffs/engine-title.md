# A playable park from launch to Continue · item-87
Status: done

## Done
Codex@dellpc · December 16, 2026. 8f54f66 added a shared title and loading stage, six live animals, seed and size previews, a staffed example, settings, notices, slot browsing, Continue and Return to title. A startup argument can still open a particular file.

e17d7f5 places a new camera at the landing, fits labels around the stage, drains the starter construction events, keeps the parent name in Continue, removes the redundant load confirmation at the title and checks the automatic last visit separately from manual saves. Deletion still requires confirmation.

## Measured
A new small island with seed 12345 has 6,559 water cells before construction. The operations example leaves 6,446 at tick 3,320. After item 88 the player sees seven dinosaurs, nine guests, $41,852 cash and no debt. The CLI registry has 24 staff including commuters. The 18 posts cost $5,590 a day in salaries including fixed venue staff. Starting prices match a new park.

## Choices made
Use a native starter island and an optional reference capture. The generated starter works without a packaged save. The launcher can supply the equivalent checkpoint for faster first play. Use an isolated preview worker and keep model resources resident through a change of scene. No changes to Zig 0.17.1, the shared RNG or native module imports. Geonomos stays separate.

## Tests
The debug viewer passed --title-test on dellpc with four threads and the model pack. The check clicks the visible controls, types a seed, submits the existing operations example through the command queue, opens Finance, saves, releases the session, chooses Continue and then loads the slot again. All three digests agree. Pictures under ~/.cache/dinopark-agents/shots/item-87, prefix first.

ReleaseSafe also passed with the model pack at 932 × 1005. The final run at 1280 × 720 passed on the GTX 1660 Ti. Reproduce with `engine/view.sh --title-test --threads 4 --size 1280x720 --output /tmp/visit` with a new prefix. It creates and cleans its own temporary profile. The gameplay setup uses examples/operations.json, without manually clicking each construction tool.

| Visit | Tick | Guests | Dinosaurs | Staff | Cash |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before leaving | 3320 | 9 | 7 | 24 | $41,852 |
| Continue, Last visit | 3320 | 9 | 7 | 24 | $41,852 |
| Load, manual save | 3320 | 9 | 7 | 24 | $41,852 |

With the shipping prices, all three simulation digests were `552220c294e0831873d77e936783fd20fb23ecd27019ca66bbeac448dff8f7ef`. The pictures `rulesFinal-before.png` and `rulesFinal-after.png` in `~/.cache/dinopark-agents/shots/item-88` were byte-identical. The title, island, books, credits and Continue pictures share the rulesFinal prefix.

The installed launcher passed in an isolated 1280 × 720 X11 window. Open Staffed park, click Menu → Return to title and Quit. Restart the executable and choose Continue, return and quit again. Both runs updated the same exit slot in a private profile. The initial automated Quit click was too early during loading. Allowing time for the park and title to appear resolved it.

## Left
Mode launches belong with 81–83. A playable migrated Godot showcase waits on 96. The standalone distribution's third-party notices belong to 84.
