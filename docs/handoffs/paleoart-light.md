# Handoff: Living Paleoart light and grade

Status: open

## Done

- c2ec33c: claim.
- The grade, the lower sun, the painted sky and the ground haze. Drawing only. `scripts/world/grade.gd` builds one 33-cube table once, during the loading screen (between the texture stage and the island), and `main._setup_environment` puts it on `adjustment_color_correction`. Saturation and contrast stay 1.06. The sun peaks at 55 degrees and walks from the morning side to the evening side. The sky is a three-stop gradient with larger, softer clouds. Exponential fog is unchanged in density, with a small height term and sun scatter.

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

## Tests

- `godot --headless --path . --import` (no script errors; `Grade` registered).
- `godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --ticks=2000` (checksum unchanged, above).
- `godot --headless --path . --fixed-fps 60 -- --demo --daytest` → `DAYTEST PASS`. `scripts/day_test.gd` did not need a change.
- No test name matches sky (`rg sky tools/test/run_all.sh` is empty). `-k day` is `daytest`, which passed.
- `tools/test/run_all.sh -q` → 17 of 17 passed in 1 min 39 s.

## Left

1. Pictures. `xvfb-run` is not on this machine (`command -v xvfb-run` finds nothing) and the task says not to install it. The five comparison shots, before and after, were not taken. Nothing was started on the screen. Matt, or the next session with `xvfb-run`, should run, with XDG folders of its own:

   `env -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --display-driver x11 --rendering-driver opengl3 --resolution 1600x900 -- --showcase --nohud --shots=tools/store/art_direction.json`

   Pictures land in that run's user folder under `shots/art-direction/`. Worth a second look at golden hour (`t` near 0.15 and 0.85) and at a storm, which the five shots (all `time` 0.3) do not cover.

2. GPU time. Please run `./play --benchmark=all` on `dellpc` and `./play --benchmark=0` on `mjapc`, with the agent user folders from `docs/handoffs/assignments.md`. The grade is one lookup in a pass that was already on, and the fog change is a few arithmetic ops in the existing fog shader. Headless `--framecost` cannot see the GPU.

3. Haze along the ground. The renderer will not integrate fog along a ray. A real ground-following haze, and mountains stepping back in three or four bands, needs a different approach (a short pass, or the height term used harder and accepted as a veil). Left for Matt if the pictures show the horizon still too thin.

4. `docs/art-direction.md` still has the old "flat midday light" note and the prototype tint sentence. The values that should replace them are in Choices made.
