# Handoff: Living Paleoart light and grade

Status: done

## Done

- c2ec33c: claim.
- The grade, the lower sun, the painted sky and the ground haze. Drawing only. `scripts/world/grade.gd` builds one 33-cube table once, during the loading screen (between the texture stage and the island), and `main._setup_environment` puts it on `adjustment_color_correction`. Saturation and contrast stay 1.06. The sun peaks at 55 degrees and walks from the morning side to the evening side. The sky is a three-stop gradient with larger, softer clouds. Exponential fog is unchanged in density, with a small height term and sun scatter.
- 4d4341b: claim grok-4, to finish the suite the killed grok-3 run never recorded.
- 1e044a9: why that run was killed. The journals do not name a sender. Details under Left.

## Measured

Headless, this machine, XDG folders under `~/.cache/dinopark/agent-user/grok`. Not GPU figures.

- Grade table: 49.4 ms once, while the loading screen is up (`--demo --daytest` printed `Grade table in 49.4 ms`). A separate probe of `Grade.apply` alone was 49.3 ms. The `--framecost` run below printed 52.7 ms for the same build. 33×33×33 RGBA8. Not on a play frame: `--framecost` starts at frame 300.
- Tick checksum, before and after, same command (`godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --ticks=2000`):

  `TICKS 2000 browsed=1 dead=0 died=0 habits=819554231 staff=2,2,1,0,2,2,2,0,0,1 grass=1833.65 gardens=1 manager=Dave/0 money=252498 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1534.4 needs=13.63 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=2`

- `--showcase --crowd=1000 --framecost=800`, before:

  `FRAMECOST frames=800 mean=6.15 ms max=20.7 ms dinosaurs=30 livestock=28 guests=1002 median=5.07 ms`

  `COST guests 3.09, animals 1.21, wildlife 0.01, staff 0.34, vehicles 0.24, world 0.23, player 0.06, drawing 0.23, ui 0.44, engine 0.29, sum 6.13` (ms)

  After, same command:

  `FRAMECOST frames=800 mean=6.43 ms max=19.6 ms dinosaurs=30 livestock=28 guests=1002 median=5.32 ms`

  `COST guests 3.18, animals 1.27, wildlife 0.01, staff 0.37, vehicles 0.26, world 0.26, player 0.07, drawing 0.24, ui 0.46, engine 0.31, sum 6.41` (ms)

  Mean is 0.28 ms higher. Drawing moved 0.01 ms. Spikes are still the guest tick, the same place as before. Headless times swing about 2 ms run to run, so this is inside that.

- Sun elevation from the same rotation the light uses (`Basis` YXZ, local +Z toward the sun). Noon is 55 degrees. The park opens at 10:48 (`t=0.3`) with the sun at 51 degrees, against about 61 before (the old arc was `lerpf(18, 162, t)`, overhead at 14:00).

  | time | t | elevation | night |
  |---|---|---|---|
  | 06:00 | 0 | 7° (light off) | 1 |
  | 06:21 | 0.022 | 18° | 0 |
  | 08:00 | 0.125 | 28° | 0 |
  | 09:31 | 0.22 | 42° | 0 |
  | 10:48 | 0.3 | 51° | 0 |
  | 14:00 | 0.5 | 55° | 0 |
  | 17:36 | 0.7 | 51° | 0 |
  | 22:00 | 1 | 7° (light off) | 1 |

  `--daytest` saw the side change at the wrap: the sun turned 166.0 degrees in one frame and `0.00 deg x light`. Camera step 0.000 m. `DAYTEST PASS`.

- Grade on palette swatches, sRGB, the formula in `grade.gd` (byte quantization is at most half a step). Midtones do not move. Black lifts to a deep teal-violet. White moves toward paper, not orange.

  | swatch | in | out |
  |---|---|---|
  | black | 0, 0, 0 | 0.042, 0.055, 0.074 |
  | mid gray | 0.5, 0.5, 0.5 | unchanged |
  | leaf `#6d8f45` | 0.427, 0.561, 0.271 | unchanged |
  | moss `#3e5d3a` | 0.243, 0.365, 0.227 | 0.248, 0.370, 0.236 |
  | white | 1, 1, 1 | 0.990, 0.956, 0.891 |
  | sand `#d8c49a` | 0.847, 0.769, 0.604 | 0.870, 0.793, 0.634 |

- Height fog, the compatibility formula `1 - exp(min(0, (y - 18) * density))` with density 0.005: about 9% at the water (`y=0`), 6% at `y=6`, 3% at `y=12`, none at 18 m and above. Distance density is the old `0.35 / view_distance`. At Medium (380 m) that is still about 5% at 50 m and 17% at 200 m. Indoors the height term is 0 (a room at `y=-90` would be about 42% fog if it stayed on).

## Choices made

- The grade is not the scratch prototype's lerp. That lerp (`pow(1-lum, 2) * 0.38` toward `(0.13, 0.22, 0.3)`, then `pow(lum, 2) * 0.22` toward `(1, 0.86, 0.6)`) pulled dark materials down and toward gray. Moss `#3e5d3a` went from value 0.36 to about 0.35 and lost green. The table here screen-lifts shadows toward `(0.042, 0.055, 0.074)` and that lift is gone by luminance 0.45. Highlights start at luminance 0.62: a little ochre `(1, 0.86, 0.62)` and a white point `(0.974, 0.948, 0.888)`, part way from white to plate paper `#f3e7cb`. No hue is treated on its own.
- Daytime sun color is the style guide, not the prototype's 0.5 lerp toward `(1, 0.84, 0.6)`. Midday is `#fff0d8`, the first and last hours `#ffc27a`. The prototype lerp would have left midday gold. Storm light goes violet-gray `(0.78, 0.76, 0.84)` instead of the old blue-gray.
- Sky fill and ground bounce do use the prototype weights: the old sky color lerped 0.6 toward `(0.5, 0.56, 0.82)`, the old ground color 0.6 toward `(0.56, 0.44, 0.3)`. Golden hour and cloud still move them, less than before. Night and deep night keep close to the old luminance and shift toward teal-blue, so `Settings.night_share` still means what it did. Interiors move to cream lamplight `(0.86, 0.78, 0.66)` from above and `(0.72, 0.62, 0.48)` from below, same energy as before.
- The daytime sky colors are the guide's hexes (`#4f7aa3`, `#9db8c8`, `#ecdcbc`, `#f6ead2`, `#9d9ab3`), not the prototype lerps off the old blue sky. Golden hour warms the horizon toward `(0.98, 0.74, 0.50)`. Clouds are about twice the old size, with a wider edge, so they read as big soft masses. The sun disc is unchanged.
- The sun's yaw walks from -35° to 145° across the day. The old pitch through 90 did that flip by passing overhead, and a 55° cap never does. The 180° return is at the day wrap, while `night_at` is 1. Once the light is fully back (`t=0.022`) the sun is already 18° up, so the shadow map is not asked to cover a sun on the horizon.
- Fog stays exponential. Godot 4.7's compatibility shader (`drivers/gles3/shaders/scene.glsl`, `fog_process`, checked against the 4.7-stable source) does support `fog_height` and `fog_height_density`: a veil from the fragment's height, then `max` with the distance term. It does not integrate density along the ray, so it cannot by itself build haze along the ground with distance. Height is 18 m, density 0.005 (times `1 + 2 * storm`), off indoors. Distance density is not raised. `fog_sun_scatter` is 0.22 while the sun is up: the same shader adds sun color times `pow(dot(view, sun), 8) * scatter`, which is the warm-toward-the-sun haze, with no second pass. Away from the sun the fog color is violet-blue `(0.64, 0.66, 0.78)`.
- These tuned numbers are not written back into `docs/art-direction.md`. That file is outside this task. The reviewer folds them in.
- The grok-3 log line `timeout ... Killed` is GNU timeout passing on a signal, not the 3-hour limit firing. Checked on this machine (coreutils 9.12): `kill -9` of the command under `timeout` makes the shell print `Killed` for `timeout` and status 137. A real time limit exits 124.
- Stopped the first full-suite attempt after about a minute. Every running log already had `SCRIPT ERROR: Parse Error: Identifier "Palette" not declared` at `scripts/util/tex.gd:107`, and the test logs were 467 MB. This clone's class cache was last written at 15:27, and `palette.gd` did not land here until 15:37, so Godot had never registered `Palette`. Ran `godot --headless --path . --import` (it registered `Palette`) and ran the suite again. No game file changed. The two `.uid` files that import created are not mine to add: I deleted the untracked copies so this clone stays clean, and noted them under Left.

## Tests

- `godot --headless --path . --import` (no script errors; `Grade` registered).
- `godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --ticks=2000` (checksum unchanged, above).
- `godot --headless --path . --fixed-fps 60 -- --demo --daytest` → `DAYTEST PASS`. `scripts/day_test.gd` did not need a change.
- No test name matches sky (`rg sky tools/test/run_all.sh` is empty). `-k day` is `daytest`, which passed.
- `tools/test/run_all.sh -q` → 17 of 17 passed in 1 min 39 s.
- grok-4, this clone, after the import above registered `Palette`: `TMPDIR=$HOME/.cache/dinopark-agents/tmp/grok tools/test/run_all.sh -j 4` at `1e044a9` → 116 of 116 passed in 8 min 52 s. Logs for that run are 1.2 MB under that `TMPDIR`, and it left no `dinopark-user.*` folders. The runner changes in `cde026a` landed after this run and do not touch game code, so the suite was not repeated.

## Left

1. Pictures. `xvfb-run` is not on this machine (`command -v xvfb-run` finds nothing) and the task says not to install it. The five comparison shots, before and after, were not taken. Nothing was started on the screen. Matt, or the next session with `xvfb-run`, should run, with XDG folders of its own:

   `env -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --display-driver x11 --rendering-driver opengl3 --resolution 1600x900 -- --showcase --nohud --shots=tools/store/art_direction.json`

   Pictures land in that run's user folder under `shots/art-direction/`. Worth a second look at golden hour (`t` near 0.15 and 0.85) and at a storm, which the five shots (all `time` 0.3) do not cover.

2. GPU time. Please run `./play --benchmark=all` on `dellpc` and `./play --benchmark=0` on `mjapc`, with the agent user folders from `docs/handoffs/assignments.md`. The grade is one lookup in a pass that was already on, and the fog change is a few arithmetic ops in the existing fog shader. Headless `--framecost` cannot see the GPU.

3. Haze along the ground. The renderer will not integrate fog along a ray. A real ground-following haze, and mountains stepping back in three or four bands, needs a different approach (a short pass, or the height term used harder and accepted as a veil). Left for Matt if the pictures show the horizon still too thin.

4. `docs/art-direction.md` still has the old "flat midday light" note and the prototype tint sentence. The values that should replace them are in Choices made.

5. Why the grok-3 run died. Not found as a named killer. The run was SIGKILLed, and it was not the kernel OOM killer, not systemd-oomd, and not its own time limit.

   The log is `~/.local/state/dinopark-agents/logs/grok-grok-3-20261214-151003.log`. Watcher pid 59256, started 15:10:03 ET by the pre-herdr watcher (`setsid`, its own session; the log line has no "in herdr"). Last agent line says the full suite is next. Then `dinopark-agent-run: line 4: 59262 Killed timeout --kill-after=120 "$MAX" bash -c "$CMD"` and `[watch] 2026-12-14 15:51:07 ended, exit 137`. That `bash -c` is the one in the watcher of that hour: line 4 is the `timeout` line, and `$0` is `dinopark-agent-run`. The work commit `461a35d` is 15:37:06 ET, so the run lived 14 minutes past the push and 41 minutes in all. The limit in the log is `3h`. A fired limit exits 124.

   What was checked, all without sudo, same boot (up since 10:20 ET):

   - `journalctl -k --since "2026-12-14 15:00" --until "2026-12-14 16:10"` filtered for oom, "Out of memory", and "Killed process": no entries. UFW kernel lines were still being recorded through 15:51, so the kernel log was live.
   - `journalctl -u systemd-oomd --since "2026-12-14 14:00" --until "2026-12-14 17:00"`: no entries. The unit is active. `earlyoom` is inactive.
   - Root slice and `user-1000.slice`: `OOMKills=0` and `ManagedOOMKills=0`. User slice `MemoryMax=infinity`. No coredump in 15:40–16:00.
   - User journal 15:48–15:53, priority warning: only xdg-desktop-portal "Invalid session type". No kill.
   - The watcher was not restarted at 15:51. It had started at 15:23:35 and at 15:53:37 logged this run as ended. Earlier restarts (15:10:13, 15:12, 15:14, 15:18, 15:23) left the run going.
   - Codex's run in the other clone exited 0 at 15:51:57, fifty seconds later.

   So something sent SIGKILL to the agent process (timeout then raised that signal on itself, which is why the log names `timeout`). Nothing in the journals says who. A full `/tmp` and two suites at once are the circumstance the coordinator described. They did not leave an OOM record.

   The class cache still in this clone explains the size of those logs. It was written at 15:27, during grok-3, and it names `Grade` but not `Palette`. `palette.gd` reached this clone at 15:37, when `461a35d` was committed, and the run's last line says the full suite was next. A suite started from that cache prints `Palette` parse errors on every frame (the first grok-4 attempt did, and `dinopark-tests` was 467 MB within a minute). That is the kind of output that filled `/tmp`. It is not, by itself, a SIGKILL.

6. `scripts/util/palette.gd.uid` and `shaders/palette.gdshaderinc.uid` are not on `dev`. The other uid files are tracked, including `scripts/world/grade.gd.uid`. `godot --import` created these two. I deleted the untracked copies so this clone's `git status` stays clean (a dirty tree stops the watcher). The next import here will recreate them. They belong with the palette files.
