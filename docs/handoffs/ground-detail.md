# Ground detail textures up close (item-180)

Status: open

Claude@cloud-grounddetail, December 20, 2026. Matt picked item 3 of the O3DE review: tiled close-up detail textures with relief over the painted ground, blended by height-based rules and faded out with distance, on High and up so Low and Medium don't pay.

## Done

- `assets/environment/ground/`: painted grass, dirt, rock and sand tiles, 1024 x 1024, with height (alpha) and normal maps. Made with fal `fal-ai/nano-banana-2`, 12 requests (two painted and one photographic candidate per material), about $1 to $1.50. Painted candidate `a` was picked for all four, following Living Paleoart (no photographic textures). The encoding, the normal convention, the prompts and the request ids are in its README. Credits are in `assets/licenses/credits.txt`. The raw pictures and the request log are in project files `ground-detail/raw/`, and `tools/environment/ground_detail.py build` remakes the tiles offline from them. ambientCG and Poly Haven (CC0) are blocked by the cloud network, so none of their textures were used.
- `godot/shaders/zig_ground.gdshader` (`paintedGround`, 0.4.0 ground style only): within 42 m (fading from 16 m), on quality 2 (High and Ultra with Surface detail on) once the arrays are loaded. The layer weights are grass, dirt (worn ground and forest litter), stone and sand. Only layers with weight over 0.01 are sampled. They are height-blended (the higher layer wins in a narrow band). The same heights move the painted stone and sand edges near the camera, so rock shows through grass in its cracks. The color multiplier (gain per layer, `DETAIL_GAIN`) and a normal bend go on top of the paint. Rock is triplanar, skipping planes under 5%. Paved routes are untouched.
- `godot/scripts/host.gd`: `_setup_ground_detail` and `_load_env_image`, a separate block beside item-173's claim (rule 13). The two `Texture2DArray`s load once, the first time the ground draws at High or up, so Low and Medium never load the roughly 22 MB. `tools/godot-desktop.sh` packages the PNGs.
- Commits: 521ce971 (first version), then the review fixes (lazy load, smooth blend ramp, vertical relief on cliffs).

## Measured

- Matt (2026-12-20 09:24 UTC) asked for slightly more subdued strata and lines: the painted strata are about 40% softer on every preset (lip 0.12 to 0.075, seam 0.26 to 0.15), the rock detail gain is 0.42 and its relief 0.6 of the others. Comparison: project files `agent-shots/2026-12-20-ground-detail/slope-softer-strata.jpg`.
- Matt (2026-12-20 20:46 UTC) on the first grass at walking height on High: "looks pretty silly" (big painted clover and blades, yellow and orange, rows, smeared on slopes). The grass was replaced with a fine painted turf (fal nano-banana-2, candidate `e`, luminance only, no rows in a 6 x 6 tiling). Grass and dirt gains went down. Every layer is now triplanar, so slopes are not smeared (flat ground still takes one plane). Walk-height comparison, before (Matt's version) on top: project files `agent-shots/2026-12-20-ground-detail/walk/`. Medium is still pixel-identical. The dark triangle shards in his screenshot (dry season, morning) were not reproduced on the showcase in wet or forced dry season. They look like meadow blade cards or the low stones from `src/presentation/meadow.zig`, which predate this work.
- Pictures from cloud llvmpipe at 1280 x 720 on the showcase, frozen, with matched cameras before (dev d2b7ff76) and after. They are in project files `agent-shots/2026-12-20-ground-detail/`: `*-before-after.jpg` (top is before), and `before/`, `after/`, `views.json`, `diff.py`.
  - Changed: close (lakeshore), first_person, slope (cliff), with 28 to 63% of pixels changed.
  - Barely changed: street (parity's avenue is a wooden deck), 378 pixels.
  - Identical (0 pixels over 3/255): overview (120 m, beyond the fade), and close and first_person at Medium.
- GPU cost: not measured, since llvmpipe can't show it. The reviewer's count of extra texture fetches per pixel within 42 m on High: open grass 2, grass and dirt edges 4, rock and grass slopes 4 to 8, worst case 12. No change past 42 m or on Low and Medium.
- Load: about 225 ms on the main thread here (4 cores) to decode and build mips, once, on the first High frame.

## Choices made (not yet confirmed by Matt)

- Painted textures from fal instead of CC0 photos, because of the art direction. Tile sizes: grass 2.2 m, dirt 2 m, rock 4 m, sand 2 m. Fade from 16 to 42 m. Gains: grass 0.55, dirt 0.7, rock 0.42, sand 0.7. High and up only.
- The multiplier goes on the sRGB paint, as tuned in the pictures. That is stronger in linear light than the README's encoding suggests.

## Tests

- `tests/run_all.sh -q`: ENGINE PASS, before and after the review fixes.
- Independent review of 521ce971: no correctness bugs. Both shader variants compile in Godot 4.7 opengl3. Its four findings (space, blend step, cliff relief, load on every preset) were addressed or recorded above.
- Pictures, from the repository root:

```sh
export XDG_DATA_HOME=/tmp/gd/xdg/data XDG_CONFIG_HOME=/tmp/gd/xdg/config XDG_STATE_HOME=/tmp/gd/xdg/state DINOPARK_TRIAL_DIR=$HOME/.cache/dinopark/trial
D=/mnt/project-files/agent-shots/2026-12-20-ground-detail/
zig build godot
tools/godot.sh --xvfb --mute --showcase --size 1280x720 --fixed-size --shots /tmp/gd/after --views ${D}views.json
uv run -q --with pillow python -I ${D}diff.py ${D}before /tmp/gd/after close street first_person slope overview close_medium first_person_medium
```

## Left

1. Measure High on `dellpc` at the close, first-person and slope cameras, with and without (Surface detail off), and the first-High-frame load hitch.
2. Matt's look check. If the grass tile's faint rows or the rock's 4 m repeat show in play, a second rotated sample of grass and rock at another scale is the usual fix (two more fetches).
3. The 0.3.1 ground style (`ground_style` 1) has no detail layer.
