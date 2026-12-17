# Shared paths, ranger coverage and the Clay interface

Status: open

## Done

- `f78ec4dd` lets families step aside, makes opposing crews pass or detour and brings a ranger into the correct exhibit to treat a patient. `9690bb42` preserves a legal ambulance turn on the return journey.
- `227b2d31` links Clay 0.14 into desktop and web and restores the rifle and helicopter marks. `c8594992` lays out menus, save browsers, the office and games. `f4d7f1d3` covers shared controls, the park, map, timed adviser messages and tool shelves. `e3d5d412` covers field HUDs, inspectors, reports and staffing.
- `c3df11e2` applies the same access rule to the player’s jeep, keeps grounded flyers on a foray out of treatment and rechecks before billing. Guests respond to manual steering too. Separate movement passes read stable party roles. Detours reconstruct the fence cache after load. `b76714f4` balances the brush rows on smaller screens.
- The five files requested by the concurrent comptime pass were released in `dd68285b` and `85b4031a`. The comptime work is integrated through `2ec0882d`.

## Measured

- 0.4.0-beta.1 Showcase Park, 64,000 ticks starting at 90,226. The baseline at `15bf449e` produced 73 blocked trips including 53 maintenance calls. At `9690bb42` the same starting park produced 15, including seven maintenance calls. Two were visible warnings. The runs diverge as guests make different choices.
- The rifle crosshair matched the Godot 0.3.1 reference rectangles at 1×, 1.25× and 1.5× in a shared software renderer. Separate game captures use a GeForce GTX 1660 Ti.
- A 4,000-tick Showcase replay at `c3df11e2` was byte-identical between one worker and four with a reload at tick 92,226. SHA-256 `6e5fc1de8799ce6f79d8fa7f3a784d437cc51fdeba6d81f06951b49682ba2aa7`.

## Choices made

Use the shipping 0.3.1 Drive, Manager, Advisor, Events and Hud behavior as the reference. Keep custom art, projection, graph, map and aim drawing in the game renderer. Use runtime Clay for layout, using the same logical bounds for painting and input. The vendored header and license ship in source exports, and the player credits and package notices include the license. Guest yielding uses existing row flags. The spatial index of approaching vehicles and party step kinds are transient.

## Tests

- `tests/run_all.sh` passed at the field layout milestone. `tests/operations.sh` catches the clinic return leg and compares interruptible jobs at one and eight workers.
- Direct unit tests using Zig 0.17.1 ReleaseSafe with the native code generator passed 662 tests before the brush adjustment. The focused Clay terrain run then passed 23 tests.
- `tools/standalone.sh source` rebuilt clean inputs, including the C adapter. Packaged Linux checks, Chromium save and reload, and the 52-step `--ui-test` passed during integration. The scratch directory is `~/.cache/dinopark-agents/shots/item-128`.
- Checked 90 management panel arrangements with the Showcase save, including the office display. Tested mission and reserve controls at four logical sizes. Software renders and interactive checks cover different subsets of the interface.

## Left

Complete the integrated review, final package checks and the final Showcase run. Windows and macOS remain unverified.
