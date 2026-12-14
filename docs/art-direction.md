# Art direction

Part of the project notes: `CLAUDE.md` is the core and its index says which file covers what. Read this before changing how anything looks.

## The goal (Matt, 2026-12-14)

Graphics as good as possible while the game stays playable on the targets (`CLAUDE.md`, "Rules": 60 fps on `dellpc`, 30 fps on Low on `mjapc`), and one cohesive artistic identity across buildings, animals, people, terrain, foliage, sky, light and the interface. The early-2000s console look was only an early, loose reference and is no longer the target.

**Matt picked B, Living Paleoart (2026-12-14, on the options card).** True anatomy and real places, painted surfaces and painted light, like a natural-history museum mural come to life. Every new piece of art follows it. The style guide (palette values, light, texture and foliage rules, the interface) is the first step below and is not written yet. The options page (pictures, palettes, interface mock-ups, ratings) is in the project files at `art-direction/index.html`, with its pictures in `art-direction/img/`, and published for Matt at https://claude.ai/artifact/SFaCmTGdpfdgrV2gpqKNQH.

## Where the look stood on 2026-12-14 (dev aacbec5)

- Four levels of realism in one frame: dinosaurs with realistic paleoart skins (1,536 px, PBR maps), fal buildings in hand-painted "stylized realism" (512 to 1,024 px, grayed 22% by `park_finish` in `environment_art.gdshader`), 1,600-triangle crowd people on 512 px, and code-built bridges, stairs, rocks and most interiors on 128 px procedural surfaces.
- No owner of the palette: the grass is pushed green twice (`LUSH` vertex tint in `native/src/ground.zig` and x2 in `terrain.gdshader`) into a neon lawn; flower beds and guests' shirts are pure primaries; hazard orange fence bands and highway-yellow road lines. Only the buildings have a stated palette (`tools/environment/README.md`).
- Flat midday light: the day starts at 10:48, sun high, strong ambient light, no occlusion. Golden hour (the itch.io cover) already looks much better.
- Two kinds of foliage: the fal trees cut into layers beside lime leaf cards and cone-like conifers.
- The interface belongs to no world: Godot's built-in font, dark glass panels (`#121716` at 90%) with an amber accent (`Hud.make_theme`, `UiKit`), code-drawn icons, flat vector portraits.
- Every fal style brief in `tools/environment/generate.py` (buildings, dinosaurs, people, trees, props, gates) still says "like an early-2000s console game". Rewrite them with the chosen direction before generating anything new.

## The three directions

- **A, Field Station** (grounded naturalism): a real island filmed for a nature documentary. Muted olive and moss greens, humid haze, believable materials, much more detailed people. Highest asset bar, shows every seam between our model sources, closest to the famous film and the realistic park games, and wants the Forward+ renderer for occlusion and bounced light.
- **B, Living Paleoart** (painted naturalism, recommended by the thread, **picked by Matt**): a natural-history museum mural come to life. True anatomy, painted textures and painted light: jade and teal greens, golden light, teal and violet shadows, layered painted haze, a museum-plate interface (warm paper, ink, a display serif). Joins up the mixed model sources, costs about what the game costs now, and is our own. Needs the textures repainted (a filter alone is not enough).
- **C, Island Postcard** (bright, clean stylized): a holiday-island diorama with smooth textures, pastel buildings, turquoise water, a friendly rounded interface. Cheapest and most readable from above, but fights the darker side (survival, raptor packs at night, Moby) and pulls the dinosaurs toward toys.

## The order of work for Living Paleoart

0. A style guide in this file: the palette (the options page's swatches are the start: deep teal `#1e4a48`, jade `#3f7f6d`, leaf `#6d8f45`, ochre light `#c68a2e`, violet shade `#5a5884`, plate paper `#f3e7cb`), warm key light with teal and violet shadows, brushwork on every texture, foliage as massed shapes, painted skies, layered haze, the museum-plate interface. Anatomy and proportions stay true.
1. Then the steps below, in order. The brush filter is a High and Ultra extra and needs a real post pass after the transparent objects (see the prototype note at the end); measure it on `dellpc`.

### First steps (any direction)

1. One palette for the world in one place (grass, water, flowers, clothes, hazard and road paint).
2. A color grade as a 3D table (`Environment.adjustment_color_correction`: it works in the Compatibility renderer, the prototype below uses one), a lower sun for more of the day, and haze that builds along the ground with distance rather than with camera height (depth fog alone washes out the strategy view: the prototype's denser fog did).
3. Contact shading: baked occlusion in models, darker ground under buildings and animals.
4. New fal style briefs, then new assets in batches (buildings, trees, furniture, people; dinosaurs last).
5. An interface theme: a real typeface, one icon set, panels and portraits in the direction's style.
6. Mountains retextured by slope and strata, with a finer mesh.

## How the comparison pictures were made

- Cameras: `tools/store/art_direction.json` (`--showcase --nohud --shots=...`, see `docs/testing-flags.md`), five shots: main street from the gate deck, first person in main street, the Brachiosaurus exhibit, the strategy view, the plaza from above. About two minutes for all of them in the cloud container.
- Concept paint-overs: each screenshot repainted by fal's `nano-banana-2/edit` with a style brief that keeps the composition (about $1.40 for 22 pictures). Brief and script: project files `art-direction/prototype/` (`paint.py`, `styles.json`).
- In-engine grades: a scratch patch, not on dev (`art-direction/prototype/look-prototype.patch`, `--look=A|B|C`): a 33-cube color table built in GDScript, tints on the sun, ambient, sky and fog colors in `main._update_sky`, a fog multiplier, and for B a Kuwahara (brush) filter. The filter was first a full-screen quad reading `hint_screen_texture`, but in this renderer the screen is copied before transparent objects, so the quad drew the lake bed over the water; the pictures apply the same filter to the finished frame instead (`prototype/kuwahara.py`), which is what a real post pass after the transparent ones would do. A starting point for the chosen direction's grade, nothing more.
