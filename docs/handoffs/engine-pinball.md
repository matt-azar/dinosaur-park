# Office pinball · item 108
Status: done

## Done

- `f8e280b3` adds the original Orbit Rex table. The ball collides with rails, posts, bumpers, kickers, moving flippers and other balls. Three sets of lights release multiball. Each new ball has one early drain save.
- `7fae0883` adds the [original artwork](../../engine/viewer/pinball.svg) beside the existing cards and minimap in the viewer atlas. Use `engine/viewer/bake_office.sh` to rebuild the office sprites.
- `e359b165` adds desktop and Start shortcuts, taskbar switching with Solitaire, the cabinet display, keyboard and mouse controls, sound and a profile high score. Window focus loss pauses a live ball and releases the park's aim control. [Playing guide](../../engine/README.md).

## Measured

The private Linux window at 1440 × 1080 on dellpc launched from the desk, entered play, opened help, minimized to the desktop and resumed. The first profile recorded 8,720 points. The second recording of the real SDL application used the normal office example and scripted keyboard and pointer input. It reached multiball and showed 82,530 on ball three. The video is a local preview, outside the repository.

The two office apps fit the 800 × 640 CRT together. The CPU interaction check exercised all 15 shortcuts and Start entries at 640 × 480, 736 × 464, 900 × 580, 1280 × 720 and 1690 × 610. The same park digest survived play. The office atlas grows from 272 to 1,008 pixels high within the existing GPU texture.

## Choices made

Orbit Rex is a new space-themed table. No Windows game code or artwork is included. The table uses a 240 Hz clock independent of the park. It can be interrupted by Start or a report without advancing the ball. Closing the window ends the round. Only the high score persists across sessions, in `orbit-rex.txt`. A locked update keeps the higher score when two desks share a profile. The standalone save and catalog formats are unchanged.

## Tests

Three table tests cover frame-rate independence, pause, contact with a moving bat, multiball, early saves, tilt and game over. A profile test covers an older open window attempting to overwrite a higher score. Desktop and WebAssembly both compile through the regular viewer path. The real Chromium and Linux visits opened the table from the desk. A 42-second, 1440 × 1080 capture of the Linux game includes the plunger, flippers, scoring and multiball. It used X11 input and the game’s stereo mixer. `39c53afa` also keeps park remapping from intercepting the table's shortcuts.

### Office save transfer on December 17

A Linux package ran inside a fresh home with a read-only installation, no checkout, no networking and no personal profile. It opened the desk, fired the ball, displayed Help, minimized, resumed, wrote a best of 1,020 and saved the park. The Windows package under Wine continued that park and wrote a best of 5,230. Chromium then imported the Windows save through **Load park**, reached 5,120 on the CRT and exported a new quick save. The original Linux profile opened the export at the same desk and correctly retained its own 1,020 record. High scores are private preferences. Each exported park passed the CLI integrity and round-trip checks.

| Leg | Park tick | File SHA-256 prefix |
| --- | ---: | --- |
| Linux | 41,397 | `ba4456f529e4abd2` |
| Windows under Wine | 41,516 | `b1a207898c150ae3` |
| Chromium | 41,548 | `b1517d8d425dd9c7` |
| Linux again | 41,677 | `da9bf5fea224f2bd` |

To repeat, press F at the HQ desk, choose **Pinball**, launch with Space and flip using the arrows. Use F1 for Help. Escape returns to the game and Escape again minimizes it. Restore it in the taskbar. Stand up and save the park before transferring it.

## Left

Native Windows, Intel Mac, Apple Silicon and hosted web checks are included in the general platform work.
