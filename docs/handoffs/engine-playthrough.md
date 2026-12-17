# Playing the standalone game · item 112
Status: done

## Done

- `a7d20815`, `322960a0` restored the two shipping owners. The old walk view drew a generic person. The pack now carries the actual park and reserve models, corrected texture slots, bind poses and animation clips. Equipment follows the animated hands. The third-person camera uses the owner’s height and the boots adapt to the terrain.
- `dbe02a4c`, `8e201ac1`, `0ac802ec`, `d94fd954` ported the shipping typography, plates, title and island picker, opening view, walk HUD, tool trays, management reports, research and settings. `c87a696c` kept the staffed example alongside the larger showcase.
- `965f7ef9`, `ec1077c5` carried the [Living Paleoart palette](../art-direction.md) into the shared shaders. Sunlit edges, cool shade, moving clouds, brushwork across the ground, wind in the grass, distant haze, water depth and shoreline foam use the same lighting on both targets.
- `c476e8a3` restored sociable, watchful, curious and easygoing animals. Temperament affects actual behavior. The ecology record keeps a familiar animal’s number and the time of a pending call response.
- `1236f6e5`, `62332138`, `3690b56e`, `82b1aa45`, `58fae887` ported the inspectors, reserve controls, alerts, staff and guest views, including live star ratings. Ordinary inspection keeps the current camera. Choose **Follow** to move with the subject.
- `0f3d6b0f`, `250add2a` keep hover text out of the news log, price only eligible trees, preserve legibility when zoomed in on a large animal and use singular labels for one adult, kill or contest.

## Measured

Linux Vulkan on dellpc, GTX 1660 Ti. Release build `250add2a` with 136 GLBs, 167 images, 12 dinosaur rigs and 18 people. Linux ZIP digest starts with `ee66bdc9f6b4`, executable with `b0db655aa5dc`, browser ZIP with `3b7e42ffc55c`.

Repeated the [packaged Medium measurement](../perf/standalone.md#packaged-medium-on-dellpc) from the normal desktop with the same two checkpoints, 932 × 1005, 4×, four workers, four seconds warm-up and twelve seconds measured. The park started with 1,000 guests, the reserve with 1,500 animals.

| View | Average fps | 1% low fps | Slowest frame (ms) |
| --- | ---: | ---: | ---: |
| Park overhead | 119.4 | 72.24 | 15.12 |
| Park on foot | 190.1 | 79.43 | 15.10 |
| Reserve overhead | 71.2 | 47.30 | 22.69 |
| Reserve on foot | 205.7 | 77.91 | 20.55 |

No dropped simulation ticks or frames longer than 33 ms. All averages cleared 60 fps. The reserve overview still drops below that pace in its slowest frames. These averages are lower than the four runs recorded for `20d6307b`. The runs differ in code and machine load, so they do not isolate the cost of any single effect.

## Choices made

- Used the shipped meshes, portraits, typefaces and artwork directly. The office computer retains its own surface and controls. No new art service, production dependency, native import, native RNG or Zig version change.
- The interactive opening starts at 10:48 with the clock stopped during the welcome. The player can stock a reserve or start empty. Replay and command-line fixtures retain their own starting ticks.
- Keep the normal wheel action local to the panel, minimap, palette or brush under the pointer. Ctrl and the wheel zoom the camera over land. On a short window the tray scrolls while the categories remain reachable.
- Use Shift-click on **Showcase park** to reach the smaller staffed example without adding a title row. The selection rim keeps the shipping 24 segments and 90% opacity and stops growing at four pixels.

## Workarounds

The local launcher uses a separate profile. The December 17 comparisons pair equivalent activities across different saves and camera angles. Only the two lighting pairs hold the park, camera and time constant. The review excludes the office computer. No change to the frozen release candidate.

## Tests

- Played from a new profile by mouse and keyboard. Built the headquarters, path, fences, pond, hatchery, feeder and entrance. Released two Edmontosaurus, followed guests, ordered digs, saved and reloaded. Walked through the Welcome Center and inspected Dave, a feeder and an animal. In a separate empty reserve, released three Brachiosaurus, saved, continued, inspected the herd and walked beside it.
- `--play-test` built a park, compared Continue, reached 60.06% genome progress, funded embryology and added a second species. Checked the bank, campaign, closing, reopening and the actual price of 11 trees and two giants. A first run stopped on a moving resident. The fix skips blocked cells before spacing the trees and includes the marked cells in the quote cache. The same test then passed without changing its planting target.
- `--ui-test` exercised 52 steps at 960 × 600 and 1280 × 720. `--title-test` covered walk mode, HQ, the sandbox, a stocked reserve, saves and recovery. `--challenge-test` covered six exercises and five missions. The broader 510-test suite passed during this pass, before the final presentation and tree fixes.
- `engine/web.sh check SITE --play` passed on the final browser build in Chromium, including rendering the example, saving, reloading, Continue and the backup.

## Left

The local **Zig Preview / Living Paleoart** directory holds the installed game, a 28-second recording of the owner outside and inside the Welcome Center, web archive, performance logs and **Compare.html** with 26 shipping comparisons and the earlier Zig views. Use those captures to review the remaining differences across saves. The Linux and Chromium pass does not qualify Windows, macOS, other browser engines or Low on mjapc. Items 77 and 97 still need target machines. The shipping game remains available.
