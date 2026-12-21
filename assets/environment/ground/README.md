# Ground detail textures

Tiled close-up detail for the terrain shader: grass, dirt, rock and sand. The painted ground color stays the base, and these add relief and fine strokes near the camera.

## Files

All are tileable 1024 x 1024 PNG RGBA8.

| File | RGB | A |
|---|---|---|
| `grass.png`, `dirt.png`, `rock.png`, `sand.png` | detail color multiplier / 2 (128 = x1.0, range about 0.6 to 1.6) | height, 0..1, mean 0.5 |
| `grass_n.png`, `dirt_n.png`, `rock_n.png`, `sand_n.png` | tangent-space normal, n * 0.5 + 0.5 | 255 |

The multiplier was computed on linear-light color. Sample the texture without sRGB conversion and use `rgb * 2.0` as the factor. The ground shader applies it to its sRGB paint, which roughly doubles the contrast in linear light; its per-layer gains (`DETAIL_GAIN`) were tuned that way. It holds mostly brightness: its chroma is kept at 40% of the picture's deviation from gray. Grass is pure luminance (no chroma), because the game recolors it and the shader uses only its brightness pattern. Broad variation is removed by dividing by a blur of sigma 1/6 tile (grass 1/16 tile, so no patch or row pattern survives tiling).

Height is the picture's luminance in log space, high-passed (minus a blur of sigma 128 px, grass 64 px), blurred by 1.2 px and scaled so the 0.5th and 99.5th percentiles fit 0..1 around 0.5. Bright parts are high: grass blades, pebbles, rock faces (cracks are low), ripple crests.

## Normal convention

OpenGL (Godot's convention, green up): +X points toward +u (right in the image), +Y points toward the top of the image (toward -v, as PNG rows and Godot's v run downward), +Z out of the surface. Normals come from a 3 x 3 Sobel of the height with wraparound, slope scale per material in `NORMAL_STRENGTH` (grass 1.5, dirt 5, rock 7, sand 3.5). Mean slope: grass 7.5 degrees, dirt 4, rock 8, sand 5.

## Suggested tile size

| Material | Meters a tile |
|---|---|
| grass | 1.5 |
| dirt | 2 |
| rock | 4 |
| sand | 2 |

## Source

Generated 2026-12-20 with fal `fal-ai/nano-banana-2` (2K, 1:1, PNG), three candidates a material (two painted, one photographic). We picked painted candidate `a` for each, following Living Paleoart (no photographic texture).

**Grass replaced on 2026-12-20 evening.** Up close in game, grass `a` read as a cartoon of big clover leaves and broad yellow blades with orange-red specks, far too large and busy, and it tiled in visible rows. Grass v2 asks for a fine, quiet painterly turf: many thin short blades in mixed directions, densely and evenly packed, no clover, flowers, pebbles or large shapes, low contrast, green only. Five candidates: `d` to `g` on `fal-ai/nano-banana-2` (seeds 41, 53, 67, 79) and `h` on `fal-ai/flux-pro/v1.1-ultra` (seed 41) for comparison. We picked `e` (seed 53): soft painted blade strokes, even density and no rows in a 6 x 6 tiling. `d` and `f` showed faint bands, `g` read as tangled lines, and `h` was dense but harsh and photographic. Grass `a` to `c` keep the v1 prompt in the script (`SUBJECTS['grass_v1']`). The output belongs to the project under fal's terms of service. Credited in `assets/licenses/credits.txt`.

Prompt for the v1 pictures (`{subject}` and the style per material and variant are in the script; grass v2 ends with the `FINE` style instead):

> Seamless tileable square texture of {subject}, seen from directly above, perfectly flat and orthographic, no perspective, no horizon. Evenly lit with soft flat light, no cast shadows, no sun direction, no highlights, no vignetting, uniform brightness from corner to corner. The pattern fills the whole frame edge to edge, with no objects, no border, no text. Hand-painted game texture in a painterly natural-history-mural style: confident brushwork that follows the form, two to four values per material, soft rounded relief, no photographic noise or grain.

| Material | Seed | fal request id |
|---|---|---|
| grass (v2, candidate `e`, nano-banana-2) | 53 | 01a29535-4db7-7743-9a61-a506310240cf |
| grass (v1, replaced) | 11 | 01a292a1-1f2b-7ed3-8b60-b0302f5e94da |
| dirt | 11 | 01a292a1-1f2c-7ab3-93c1-9392bc3a4c06 |
| rock | 11 | 01a292a1-6515-7d51-8ab6-12906f10425e |
| sand | 11 | 01a292a1-6569-7fe0-a8b3-dcbd921e1fb1 |

Every request (all 17 candidates, with result URLs) is logged in `/mnt/project-files/ground-detail/raw/requests.jsonl`, beside the raw pictures.

## Rebuilding

    uv run --with pillow --with numpy python -I tools/environment/ground_detail.py fetch       # asks fal only for missing pictures
    uv run --with pillow --with numpy python -I tools/environment/ground_detail.py candidates  # side-by-side sheets
    uv run --with pillow --with numpy python -I tools/environment/ground_detail.py build [--pick=rock=b]

`build` runs offline from the raw pictures (`GROUND_DETAIL_RAW` overrides their folder). It scales each picture to 1280 px and closes the wrap with a min-error cut (image quilting): the 256 rows past the tile are laid over its first rows along the cheapest seam where they agree, then the same for columns. No mirroring and no repeated content. It also writes a 3 x 3 preview (color on the palette's ground swatch, lit by the normal, and height) to `/mnt/project-files/ground-detail/preview.png`.
