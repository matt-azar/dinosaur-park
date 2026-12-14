# Living Paleoart world palette

Status: open

## Done

- `a3953b6` claimed codex-3.
- `bf21230` added the named sRGB swatches in `scripts/util/palette.gd`, set water colors when Looks creates the material, painted the clothing rows once at texture warm-up and recolored the hazard bands.

## Measured

Budget is zero added tick work, draws, triangles or texture samples. I ran `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000` with each of `--ticks=1500`, `--ticks=1500 --rowsum` and `--framecost=1500`. Logs are in `~/.cache/dinopark/agent-user/codex/codex-3/`. Baseline on `a3953b6` was 0.24 ms drawing (0.09 clutter, 0.03 park visuals), 0.24 world, 3.11 guests (0.15 visitor renderer), 6.18 sum, slowest frame 22.2 ms.

## Choices made

- The actual clothing constants and palette builder are in `scripts/entities/person.gd`, outside this assignment. Neither Visitor nor PersonBatch picks RGB values. I kept the 14 shirt and eight pants indices that NpcProfile picks and updated their pixels on the shared Person texture, preserving uniform slots, skin, hair and all random draws. Cloth uses the guide's 0.6 saturation ceiling on madder and ochre. Signal and flower accents keep their stronger swatches.
- The single-channel sign atlas multiplies the board color in linear light. I use the ratio of ink to ochre luminance for hazard stripes. It also darkens the stripes on the tunnel's shared hazard sign.

## Tests

- `tools/setup.sh` built the native library and imported the project. Baseline `tools/test/run_all.sh -q` passed 17/17.

- First stage passed `godot --headless --path . --import`, `tools/test/run_all.sh -q` (17/17) and `NO_BUILD=1 tools/test/run_all.sh -k terrain` (1/1). No test matches `ground`.

## Left

- Staff uniforms need khaki and deep teal in the people textures.
- `xvfb-run` is missing. No installs, on-screen runs, five-camera pictures or renderer counts. A headless dummy renderer cannot measure draws.
- Exact ink hue needs support for two independent colors in `shaders/world_surface.gdshaderinc`. The current scalar atlas can only match brightness. The tunnel board in `scripts/world/tunnel.gd` is still yellow.
- The road bridge has separate white and yellow lines in `ParkVisuals._road_bridge`, outside the allowed hazard-band edits. The Grand Garden uses the imported `garden_bed` asset.
