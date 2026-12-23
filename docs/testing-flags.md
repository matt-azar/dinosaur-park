# Testing Dinosaur Park

Run commands from the repository root. The [game guide](game-guide.md) covers the CLI, viewer and controls. Use per-agent folders so test runs leave player settings and parks untouched.

```bash
U="$HOME/.cache/dinopark/agent-user/codex"    # use your clone's suffix
mkdir -p "$U"/{data,config,cache,tmp,profile} "$HOME/.cache/dinopark-agents"
export XDG_DATA_HOME="$U/data" XDG_CONFIG_HOME="$U/config" XDG_CACHE_HOME="$U/cache"
export TMPDIR="$U/tmp" PARK_PROFILE="$U/profile"
tools/setup.sh
export PATH="$HOME/.local/bin:$PATH"
tools/standalone.sh version
```

## Pick a check

`tests/changed.py` picks and runs the checks for everything that differs from `origin/dev`. `--list` only says what it would run and why, and paths limit it to those files. It uses a Debug build, so the first run after an edit compiles in seconds. Unit tests come from the changed file, its folder and every file that imports it. Notes at the end of its list name what it left out, such as the Godot frontend.

The single checks:

| Change | Check |
| --- | --- |
| Unit tests by name | `tests/unit.py thirst picking`, or all of them with no word (about 4 minutes on 4 cores) |
| Animal behavior | Its unit tests and one short reserve run or `tools/film.sh` to see that it works |
| Reserve balance, only when Matt asks | `tools/balance/reserve.py` ([balance runs](balance-runs.md)) |
| Training a Deinonychus pack, Matt's experiment | `tools/training/run.sh` ([pack trainer](../tools/training/README.md)) |
| Core | `zig build test-core` |
| Simulation, save formats, kernels or shared viewer logic | `zig build test` or `tools/run.sh test` for ReleaseSafe |
| Godot frontend: input, saves, title, lights, rooms | `tests/godot_host.sh` |
| Godot shaders, fog, light or shadow settings | `tests/godot_shader_warm.sh` |
| Godot desktop packages | `tests/godot_platforms.sh` |
| Interface and keys against 0.3.1 | `zig build test-uidiff` and `zig build test-inputdiff` |
| Catalog | `python3 -B data/export.py --check` |
| Embedded models | `python3 -B data/models.py rebuild --check` |
| Main model pack | `tools/models.sh --check` |
| Whole headless suite from a Git checkout | `tests/run_all.sh -q` |
| Staged assignments | `tools/agents/status.sh --check-claims` |
| Coordination changes | `python3 -B -m unittest discover -s tools/agents` uses local temporary repositories and fake agents |
| Packaging | [Clean source build and verification](standalone-build.md) |

On a shared dellpc run the full suite under `flock "$HOME/.cache/dinopark-agents/suite.lock" tests/run_all.sh -q`. Omit `-q` for detailed results. The suite compiles the unit tests and the simulator side by side, then shares the scenarios over the cores (`PARK_TEST_JOBS` sets how many). On a 4-core cloud machine it takes about 6 minutes after a source change, nearly all of it one compile, and about 35 seconds when the source is unchanged. Use one GPU run at a time under `gpu.lock` and avoid concurrent load when measuring frame rates.

## Deterministic run

```bash
out=$(mktemp -d)
tools/run.sh new 12345 128 --mode sandbox --save "$out/start.save"
tools/run.sh run "$out/start.save" 900 --threads 1 --save "$out/one.save"
tools/run.sh run "$out/start.save" 450 --threads 4 --save "$out/half.save"
tools/run.sh run "$out/half.save" 450 --threads 4 --save "$out/four.save"
cmp "$out/one.save" "$out/four.save"
tools/run.sh verify "$out/four.save"
```

Use the same seed, game mode, commands and number of ticks before and after a refactor. Compare event output and checkpoint bytes. For changed rules document the first expected difference.

## Interrupted saves and rollback

Run `zig build test` for the [slot checks](../src/saves/slot_test.zig). The paid research case uses a disposable directory. It fails the sync and the final rename independently, checks the previous bytes stay intact and resumes them through both expedition returns. The [slot tests](../src/saves/slots.zig) cover the one shared autosave, clearing older builds' copies and automatic files, and upgrading an old slot.

For a downgrade rehearsal, work on copies. Keep the older executable and its compatible checkpoint together. Advance 300 ticks with the new build and record the result's hash. Run the previous build on its own copy of the original checkpoint. Confirm the new file's hash, resume it in the new build for 300 more ticks and compare with 600 uninterrupted ticks. Compare the same inputs and preserve both profile directories. See [the Linux results](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/save-reliability.md).

## Scripted play in the Godot frontend

To picture one animal, person, building or spot, use `tools/film.sh SUBJECT` (`--help`). It writes a sheet of stamped stills, or a clip with `--clip`, without a display or GPU.

To play the Godot game from a script and take pictures along the way, pass `--playbot FILE` after `--`, for example `tools/godot.sh --quality high --profile "$U/profile" -- --playbot play.bot --playbot_out "$out"`. Add `--reserve` before `--` to start in the reserve. The steps run in wall time while the game plays normally. They are listed in [playbot.gd](../godot/scripts/playbot.gd): `wait`, `key`, `hold`, `release`, `type`, `click`, `hit`, `hits`, `to`, `move`, `lclick`, `rmb+`, `wheel`, `shot`, `mark` and `quit`. `hits` prints every button on screen with its center, and `hit TEXT` presses the first one whose action contains TEXT, such as `hit .showcase` or `hit .id = .rex`. On a shared desktop, run the game on a spare headless output so it renders at full speed without taking the screen: `hyprctl output create headless PLAYTEST` and start it on that output's workspace.

## Viewer

To check desktop startup with the full model pack, run `./view --debug --title --inputbot='0.3:mark;1:quit'` in the isolated profile. During “Preparing the collection” the window should stay responsive and the progress indicator should advance. The viewer checks the same SHA-256 digest in 512 KiB chunks, pumps window events between chunks and refreshes the loading screen at most ten times per second. On Wayland, prefix the command with `WAYLAND_DEBUG=client` and filter stderr for `xdg_wm_base` ping and pong pairs. Run `zig test src/integration/resources.zig` to check cancellation and corrupt input.

Use the same isolated environment. `./view` opens the title. To exercise a saved park and take a repeatable picture, run

```bash
lock="$HOME/.cache/dinopark-agents/gpu.lock"
timeout 20m flock "$lock" ./view --check "$out/four.save"
timeout 20m flock "$lock" ./view --shot "$out/four.save" --output "$out/island.png" --size 1440x810 --ticks 0 --frames 5
```

To replay controls in an interactive window, quote a sequence of elapsed seconds and actions. For example, in the same isolated profile run

```bash
timeout 2m flock "$lock" ./view "$out/four.save" --size 1024x640 --mute \
  '--inputbot=0.5:F3;1:mark;1.3:W+;2.6:W-;2.9:mark;3:to=500,350;3.5:lmb+;3.8:move=70,-40;4.2:lmb-;4.4:mark;5:quit'
```

Omit the save to start at the title. The clock starts after the first picture and pauses for loading. A key or mouse button taps once. Append `+` to hold and `-` to release. Use `to=x,y` for a position, `move=dx,dy` for a relative move, and `wheel=1` or `wheel=-1` for zoom. `mark` prints the current window, camera, pointer, simulation and rendering counters. Allow time between actions for a slow machine to draw each state. This uses wall time like the original input bot. Use tick-based tests to compare exact simulation digests.

For a real playthrough use `./view --play-test --threads 4 --size 1280x720 --output "$out/opening"` under the same lock. For performance follow the [benchmark recipe](perf/standalone.md). Use High on the dellpc gaming laptop and repeat at Ultra with identical settings. Compare [fixed cameras](perf/standalone-visual.md). Record version, hardware, preset, window size and scene. Software rendering checks correctness only. See [viewer checks](game-guide.md#regression-checks).
