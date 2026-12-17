# Office pinball · item 108
Status: open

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

## Left

Confirm the live table in the final packages with the rest of the HQ controls.
