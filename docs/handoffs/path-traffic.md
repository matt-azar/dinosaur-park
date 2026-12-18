# Shared paths, ranger coverage and the Clay interface

Status: done

## Done

- `f78ec4dd` lets families step aside, makes opposing crews pass or detour and brings a ranger into the correct exhibit to treat a patient. `9690bb42` preserves a legal ambulance turn on the return journey.
- `227b2d31` links Clay 0.14 into desktop and web and restores the rifle and helicopter marks. `c8594992` lays out menus, save browsers, the office and games. `f4d7f1d3` covers shared controls, the park, map, timed adviser messages and tool shelves. `e3d5d412` covers field HUDs, inspectors, reports and staffing.
- `c3df11e2` applies the same access rule to the player’s jeep, keeps grounded flyers on a foray out of treatment and rechecks before billing. Guests respond to manual steering too. Separate movement passes read stable party roles. Detours reconstruct the fence cache after load. `b76714f4` balances the brush rows on smaller screens.
- `85b67cb1` checks an adviser's action, price and target before purchase. It removes stale illness messages, hides cards on foot and in vehicles and caches repeated coverage checks until the route or map changes. The cache stays out of saves.
- `1cdd1661` distinguishes a failed active assignment from a medic who treats on foot or an empty returning crew that can park automatically. The latter two cases keep their history and counters.
- The five files requested by the concurrent comptime pass were released in `dd68285b` and `85b4031a`. The comptime work is integrated through `2ec0882d`. The visitors directory was released for the next batch in `f4fa3267`.

## Measured

- 0.4.0-beta.1 Showcase Park, 64,000 ticks starting at 90,226. The baseline at `15bf449e` produced 73 blocked trip events including 53 maintenance trips. At `1cdd1661` the same starting save produced 15, including seven maintenance trips. All 15 were history only. The runs diverge as guests and animals make different choices. At tick 138,000, before the evacuation, the counts were 29 and six.
- At `1cdd1661` all eight dispatched care orders completed. Four other animals were already marked escaped when they became sick. Rangers prioritize recapture in that case. Some rescue and fence repair orders expired in that emergency. The 64,000-tick event trace and a second run recording escape flags reached the same simulation hash. See `probe/proven.log` and `probe/incident.log` in the scratch directory below.
- The rifle crosshair matched the Godot 0.3.1 reference rectangles at 1×, 1.25× and 1.5× in a shared software renderer. Separate game captures use a GeForce GTX 1660 Ti.
- A 4,000-tick Showcase replay at `1cdd1661` was byte-identical between one worker and four with a reload at tick 92,226. SHA-256 `6e5fc1de8799ce6f79d8fa7f3a784d437cc51fdeba6d81f06951b49682ba2aa7`.

## Choices made

Use the shipping 0.3.1 Drive, Manager, Advisor, Events and Hud behavior as the reference. Keep custom art, projection, graph, map and aim drawing in the game renderer. Use runtime Clay for layout, using the same logical bounds for painting and input. The vendored header and license ship in source exports, and the player credits and package notices include the license. Guest yielding uses existing row flags. The spatial index of approaching vehicles and party step kinds are transient.

## Tests

- `tests/run_all.sh` passed at `1cdd1661`. The first run passed all 667 uncached Zig tests before the CLI build was interrupted. The repeat used the cached results and finished with `ENGINE PASS`. `tests/operations.sh` catches the clinic return leg and compares interruptible jobs at one and eight workers.
- Direct unit tests using Zig 0.17.1 ReleaseSafe with the native code generator passed 662 tests before the brush adjustment. The focused Clay terrain run then passed 23 tests.
- `tools/standalone.sh source` rebuilt clean inputs, including the C adapter. Packaged Linux checks, Chromium save and reload, and the 52-step `--ui-test` passed during integration. The scratch directory is `~/.cache/dinopark-agents/shots/item-128`.
- Checked 90 management panel arrangements with the Showcase save, including the office display. Tested mission and reserve controls at four logical sizes. Software renders and interactive checks cover different subsets of the interface.
- At `1cdd1661` the packaged Linux ReleaseFast viewer passed `--title-test`, `--play-test` and the 52-step `--ui-test` at 1280 × 720 on High. This includes recovery from a damaged save, a reserve restart, the indoor office and the campaign check. The 1520 × 950 map comparison uses the same save, camera and staged zoom at `05c486dd` and `1cdd1661`.
- The clean export at `1cdd1661` passed Linux package inspection and a Chromium smoke test with the ReleaseSmall browser build. Chromium rendered the example park, saved, reloaded and made a backup. The console logged readback stalls and a GPU teardown warning after the pass. Both packages include identical regenerated starting parks. See `proven/repacked/` for the checked archives and test logs.
- Independent review approved `1cdd1661` after the adviser quote and coverage fixes. All 34 targeted Zig checks passed, including opposing trucks, a real obstruction, an inaccessible gate, wooded treatment, changed prices, on-foot treatment and empty returns.

## Left

Windows and macOS remain unverified. Keep copies of saves for rollback. The previous preview at `05c486dd` rejected a new save with `InvalidGuestField`. Loading the old Showcase save into the new build worked.
