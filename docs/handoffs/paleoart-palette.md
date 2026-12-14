# Living Paleoart world palette

Status: done

## Done
- `a3953b6` claimed codex-3.
- `bf21230` added the named sRGB swatches in `scripts/util/palette.gd`, set water colors when Looks creates the material, painted the clothing rows once at texture warm-up and recolored the hazard bands.
- `7ec8339` recorded the baseline and first stage.
- `1ffb742` moved the ground ramps, paving, grass cards, stones, flower colors, road markings and sign paint onto Palette. Terrain and grass use the same drying function and cached material parameters.
- `d944a7d` recorded the paired timings and guest-row comparison.

## Measured

Budget is zero added tick work, draws, triangles or texture samples. I ran `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000` with each of `--ticks=1500`, `--ticks=1500 --rowsum` and `--framecost=1500`. Logs are in `~/.cache/dinopark/agent-user/codex/codex-3/`. Baseline on `a3953b6` was 0.24 ms drawing (0.09 clutter, 0.03 park visuals), 0.24 world, 3.11 guests (0.15 visitor renderer), 6.18 sum, slowest frame 22.2 ms.

The first after run was slower across every system (11.60 ms sum, 0.43 drawing, 45.2 worst, led by the park simulation). I repeated both sets of scripts and shaders back to back against the rebuilt library. The paired results in ms were as follows.

| System | Before | After |
|---|---:|---:|
| Drawing | 0.24 | 0.23 |
| Clutter | 0.09 | 0.09 |
| Park visuals | 0.03 | 0.02 |
| World | 0.24 | 0.23 |
| Guests | 3.07 | 3.05 |
| Visitor renderer | 0.15 | 0.14 |
| Sum | 6.13 | 6.12 |
| Median | 5.15 | 5.16 |
| Worst | 20.8 | 18.9 |

The ordinary `TICKS 1500` lines matched byte for byte (habits 3665561033, money 1178056, 30 dinosaurs). With `--rowsum` both animal hashes were `5153f0ba6cff545d`. The 981 guests hashed to `37d10660` before and `f2b6c537` after, each twice. To check that difference I repeated both in the local debugger with `-d -b res://scripts/thread_test.gd:24`, feeding it `locals` then `c`. Debugging itself changes the hashes. Comparing the two printed arrays of 55,917 values in groups of 57 found only 32 differences, all in four riders (rows 149, 150, 807, 808, state RIDE). Only DX, DY, DZ, DYAW, WYAW, PACE, PHASE and WPHASE changed. Those are drawing fields. Every printed simulation field and packed clothing index matched.

## Choices made
- The actual clothing constants and palette builder are in `scripts/entities/person.gd`, outside this assignment. Neither Visitor nor PersonBatch picks RGB values. I kept the 14 shirt and eight pants indices that NpcProfile picks and updated their pixels on the shared Person texture, preserving uniform slots, skin, hair and all random draws. Cloth uses the guide's 0.6 saturation ceiling on madder and ochre. Signal and flower accents keep their stronger swatches.
- The single-channel sign atlas multiplies the board color in linear light. I use the ratio of ink to ochre luminance for hazard stripes. It also darkens the stripes on the tunnel's shared hazard sign.
- MapRef compares every vertex byte. Kept the native encoding as weights, decoded dryness from red minus blue and brightness from green in the vertex shader. Grass ramps from moss through leaf to dry tips. Drying preserves the texture variation relative to leaf green. Grass and ground take raw sRGB uniforms from Looks before texture conversion. Water keeps its source_color uniforms.
- The four existing wildflower quadrants use ochre, cream, rose and heather with madder or ochre centers. No pattern, random draw, mesh or texture size changed.

## Tests
- `tools/setup.sh` built the native library and imported the project. Baseline `tools/test/run_all.sh -q` passed 17/17.
- First stage passed `godot --headless --path . --import`, `tools/test/run_all.sh -q` (17/17) and `NO_BUILD=1 tools/test/run_all.sh -k terrain` (1/1). No test matches `ground`.
- Second stage passed `native/build.sh`, the headless import, `NO_BUILD=1 tools/test/run_all.sh -q` (17/17) and `NO_BUILD=1 tools/test/run_all.sh -k terrain` (1/1). An inline Python comparison matched all 45 distinct palette hex values to the guide, checked base and accent HSV limits and verified the vertex decode on 303 samples before quantization.

- `tools/test/run_all.sh` passed 114/116 in 11 min 50 s. Both failures passed on the unchanged build with `NO_BUILD=1 tools/test/run_all.sh -j 1 -k 'dinotest|threadguests'` (2/2). The 1,000-animal stress case took 73,556 µs in parallel and 10,673 µs on retry against a 20,000 µs limit. The logs are under `tmp/dinopark-tests` and `retest/dinopark-tests` in the cache above.

## Left
- Investigate intermittent `threadguests` separately. The full run gave guest hashes `20ab3fcf` and `e68528da` with one and eight threads and money 1344557 and 1345464. Both thread counts in the serial test run gave `20ab3fcf` and 1344557. The cause is unconfirmed. This is separate from the 1,500-tick drawing comparison.
- Review `scripts/entities/seating.gd:154` separately. It uses the leader’s instance ID to choose among seats. Loading resources can shift those IDs. That is a likely explanation for the rider drawing differences above. No seating changes here.
- Staff uniforms need khaki and deep teal in the people textures.
- `xvfb-run` is missing. No installs, on-screen runs, five-camera pictures or renderer counts. A headless dummy renderer cannot measure draws.
- Exact ink hue needs support for two independent colors in `shaders/world_surface.gdshaderinc`. The current scalar atlas can only match brightness. The tunnel board in `scripts/world/tunnel.gd` is still yellow.
- The road bridge has separate white and yellow lines in `ParkVisuals._road_bridge`, outside the allowed hazard-band edits. The Grand Garden uses the imported `garden_bed` asset.
