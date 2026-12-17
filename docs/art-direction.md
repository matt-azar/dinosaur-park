# Art direction

Living Paleoart applies to Dinosaur Park. Use the [current model pipeline](../assets/standalone/README.md) and [viewer checks](testing-flags.md) for new art. Use [matched captures](perf/standalone-visual.md) and the [performance guide](perf/standalone.md) for reviews. Godot file names and flags in the dated design decisions refer to the [shipping reference](versions.md).

## The goal (Matt, 2026-12-14)

Graphics as good as possible while the game stays playable on the targets in the [shared rules](../AGENTS.md#rules) (60 fps on High on the `dellpc` gaming laptop, Ultra measured separately, 30 fps on Low on `mjapc`), and one cohesive artistic identity across buildings, animals, people, terrain, foliage, sky, light and the interface. The early-2000s console look was only an early, loose reference and is no longer the target.

**Matt picked B, Living Paleoart (2026-12-14, on the options card).** True anatomy and real places, painted surfaces and painted light, like a natural-history museum mural come to life. Every new piece of art follows the style guide below. The options page (pictures, palettes, interface mock-ups, ratings) is in the project files at `art-direction/index.html`, with its pictures in `art-direction/img/`, and published for Matt at https://claude.ai/artifact/SFaCmTGdpfdgrV2gpqKNQH. The concept paint-overs `art-direction/img/*-B.jpg` are the reference pictures for the look: they show where it leads, not what the engine must copy pixel for pixel.

## Style guide: Living Paleoart

Written 2026-12-14 from Matt's pick. The six core colors are the options page's, which Matt picked with the direction. Every other value below is a starting value chosen by Claude and not yet confirmed by Matt: tune it in the engine, and when a value changes, change it here first.

### Five checks for any piece of art

1. **True form.** Anatomy, proportions, buildings and machines are true to life. No toy proportions, no chunky cartoon shapes, no outlines, no cel shading.
2. **Painted surface.** Every texture shows confident brushwork that follows the form, with a few values per material. No photographic texture, no per-pixel noise or grain.
3. **Painted light.** Warm key light, cool shadows. Shadows are teal or violet, never gray or black. The light lives in the engine, not in the textures.
4. **One palette.** Every color comes from the families below. Strong color is a small accent, never a large surface.
5. **Depth by haze.** Distance steps back in bands of haze, lighter, cooler and simpler, like a diorama backdrop.

### Checking the standalone renderer

Use the [camera survey and gait comparison](handoffs/graphics-pass.md) to review changes against the same saved park. Check the seller and the path at eye height, the width and brightness of the shore from above, and the change from jade to straw in the meadows. A shadow should still show the animal’s markings. Look for a soft contact beneath the planted foot and daylight under the lifted one.

On the dinosaur rigs, knees lead and elbows trail in the animal’s own frame. Check both sides through an entire stride and at rest, including across a slope. Goats and pigs have a different visible hinge below the belly. Their wrists fold forward and their hocks fold back.

Watch the weight move over each supporting foot. The head leads a turn, the shoulders follow and the tail catches up last. At rest the chest can rise without dragging the toes. In a fall the legs buckle, the ribs take the weight and the cheek settles on the ground. A carcass stays still when the camera moves away and returns.

### Palette

Colors are sRGB. Large surfaces (ground, walls, roofs, foliage, hides, clothes) stay at or under 0.6 saturation and between 0.12 and 0.92 value in HSV. Small accents may reach 0.8 saturation. Nothing in the world is pure white, pure black or a pure primary.

| Family | Name | Hex | Use |
|---|---|---|---|
| Core | deep teal | `#1e4a48` | the darkest shade: deep foliage, deep water, shadow tint, interface headings and buttons |
| Core | jade | `#3f7f6d` | foliage in shade, water, interface accents and good bars |
| Core | leaf | `#6d8f45` | lit grass and lit foliage (replaces the lime lawn) |
| Core | ochre light | `#c68a2e` | the color of sunlight and highlights, dry grass tips, the interface's rule lines and warnings |
| Core | violet shade | `#5a5884` | shadow and haze tint, far mountains, dusk |
| Core | plate paper | `#f3e7cb` | interface panels, the lightest cloud tops |
| Core | ink | `#2b231d` | interface text and icons, hazard stripes |
| Ground | moss | `#3e5d3a` | grass in shade, under trees |
| Ground | dry grass | `#a99a5b` | dry season, worn grass, tips |
| Ground | packed earth | `#8f6e4e` | unpaved trails, bare ground, trampled exhibits |
| Ground | gravel | `#8c8577` | roads, shoulders, track bed |
| Ground | sand | `#d8c49a` | beaches, shallows' floor |
| Ground | rock lit / rock shade | `#a39a88` / `#625d6e` | cliffs and mountains: warm on top, violet in shade |
| Water | shallows / deep / foam | `#5f9e8f` / `#1e4a48` / `#efe6cf` | jade in between; foam as painted cream strokes |
| Sky | zenith / mid / horizon | `#4f7aa3` / `#9db8c8` / `#ecdcbc` | a warm band at the horizon, never white |
| Sky | cloud lit / cloud shade | `#f6ead2` / `#9d9ab3` | warm tops, violet-gray undersides |
| Outpost | cream plaster / limestone | `#e9dcc0` / `#d3c4a2` | walls, footings, paving |
| Outpost | stained timber | `#5b3f2b` | posts, beams, decks, rails |
| Outpost | sage roof | `#7f927a` | corrugated roofs, park vehicles with cream |
| Outpost | brass / enamel | `#b0893f` / `#1e4a48` | small fittings; the enamel is the deep teal |
| Outpost | sea trim | `#3d6b78` | the Tidewater buildings' trim |
| Signal | hazard | `#c68a2e` with `#2b231d` | hazard bands and bollards: ochre and ink, not yellow and black |
| Signal | road paint | `#e6d6b2` | road lines and markings: cream, not highway yellow or white |
| Signal | madder red | `#a8432f` | first aid, beacons, alarms, danger in the interface: small areas only |
| Signal | amber | `#d9902e` | warning lights, lamps at night |
| Clothes | khaki, madder, ochre, slate blue, jade, cream, charcoal, rose, heather | `#b9a77a`, `#9e4a37`, `#c68a2e`, `#4f6a86`, `#3f7f6d`, `#e9dcc0`, `#3a3936`, `#b67a6e`, `#6a6590` | guests' clothes, mixed per person. Staff wear khaki with deep teal |
| Hide | umber, olive, slate, ochre, belly cream | `#6b5139`, `#6b6a42`, `#5a6068`, `#b38545`, `#d9c9a4` | dinosaur and livestock base colors, countershaded |
| Flowers | madder, ochre, heather, cream, rose | `#a8432f`, `#d2a03c`, `#7a6aa0`, `#efe2c4`, `#c27f7a` | flower beds and wildflowers, as small dabs |

### Palette in code (codex-3, 2026-12-14)

`Palette` (`scripts/util/palette.gd`) holds the table's swatches by name as sRGB `Color`s and is the one source of world colors in GDScript; nothing else keeps a color literal for these. Shaders get them as uniforms that `Looks._mat` sets when it makes the material (`grass_leaf`, `dry_grass`, `road_paint`, `gravel`, `limestone` as raw sRGB `vec3`s, mixed before the texture is converted to linear; water's `shallow_col`, `deep_col`, `foam_col` keep `source_color`). The terrain's vertex colors still carry the native encoding (`ground.zig`: red minus blue is dryness 0 to 0.16, green the corner noise), which `MapRef` compares byte for byte, so the shader decodes dryness and brightness and ramps grass from moss through leaf to dry grass. Guests' clothes keep the 14 shirt and 8 pants slots `NpcProfile` picks (same random draws); their pixels on the shared `Person` texture are repainted from the clothes swatches once at texture warm-up, at the 0.6 saturation ceiling. Hazard bands multiply the sign atlas in linear light, so ink is matched by brightness only (two independent colors in `world_surface.gdshaderinc` would be needed for its hue). Drawing only: the `TICKS` lines were byte-identical before and after, and `--framecost` unchanged (6.13 to 6.12 ms on the showcase with 1,000 guests).

### Light in code (grok-3, 2026-12-14)

- **Grade:** `scripts/world/grade.gd` builds one 33-cube RGBA8 table once, behind the loading screen (about 50 ms), and `main._setup_environment` puts it on `adjustment_color_correction` (saturation and contrast stay 1.06). Shadows are screen-lifted toward `(0.042, 0.055, 0.074)`, gone by luminance 0.45; highlights from luminance 0.62 get a little ochre `(1, 0.86, 0.62)` and a white point `(0.974, 0.948, 0.888)`, part way to plate paper. Midtones and leaf green do not move, and no hue is treated on its own. (The prototype's lerps darkened and grayed dark materials, so they were dropped.)
- **Sun** (`main._update_sky`): at most 55 degrees up at 14:00, 51 when the park opens at 10:48 (about 61 before); the yaw walks from -35 to 145 degrees over the day and returns at the day wrap while `night_at` is 1. Midday `#fff0d8`, first and last hours `#ffc27a`, storm light violet-gray `(0.78, 0.76, 0.84)`. Sky fill lerps 0.6 toward `(0.5, 0.56, 0.82)` and ground bounce 0.6 toward `(0.56, 0.44, 0.3)`; nights keep their old luminance (so `Settings.night_share` means what it did), shifted toward teal-blue; interiors are cream lamplight `(0.86, 0.78, 0.66)` above and `(0.72, 0.62, 0.48)` below.
- **Sky** (`shaders/sky.gdshader`): the table's hexes as a three-stop gradient, the horizon warming toward `(0.98, 0.74, 0.50)` at golden hour, clouds with warm crowns and violet undersides. Codex, 2026-12-14 (codex-6, pending Matt’s review): the warm band is narrower so blue reads from street level. Two samples of the same moving cloud layer give its silhouette and the thickness above it. Overcast dims the solar glow and the thicker cloud banks get darker.
- **Haze:** exponential fog as before (`0.35 / view_distance`), plus the renderer's height fog (height 18 m, density 0.005, times `1 + 2 * storm`, off indoors: about 9% at the water, none from 18 m) and `fog_sun_scatter` 0.22 while the sun is up for the warm side; away from the sun the fog is violet-blue `(0.64, 0.66, 0.78)`. The Compatibility shader (`scene.glsl`, `fog_process`) takes the height veil and the distance term as a `max` and does not integrate along the ray, so true haze that builds along the ground, and mountains stepping back in bands, needs a pass of its own (open, see the order of work).
- Drawing only: `TICKS` unchanged, `--framecost` within headless noise (6.15 to 6.43 ms mean on the showcase with 1,000 guests). GPU cost not yet measured on `dellpc` or `mjapc`.

### Light

- **Key light:** a warm sun. Warm white at midday (about `#fff0d8`), toward gold (about `#ffc27a`) in the first and last hours. The sun stays lower than now for most of the day: at most about 55 degrees above the horizon, so shadows stay long enough to model forms. Golden hour is the look at its best (the itch.io cover).
- **Shadow side:** the sky fills it with violet-blue, the ground bounces ochre into it from below (`hemi()` in the shaders). A shadow is a cooler, darker version of the surface's own color, never gray.
- **Contact:** dark, cool pools where things meet the ground and in creases (baked occlusion in models, darker ground under buildings and animals).
- **Night:** deep teal-blue moonlight, never black. Lamps are amber. Storms are violet-gray, not neutral gray. Interiors are warm lamplight on cream.
- **The grade** (a 3D table in `Environment.adjustment_color_correction`) does the overall mood only: shadows toward teal and violet, lights toward ochre, the black point lifted to a deep teal-violet, the white point toward paper, midtones close to neutral so every material keeps its own color. It does not fix single colors (a wrong green is fixed at its source, in the palette) and never washes the whole frame sepia, orange or yellow.

### Surfaces and textures

- **Brushwork that follows the form:** planks along the grain, plaster in broad patches, roof sheets along their ribs, hide along its scale rows and muscles, grass in strokes from root to tip. Strokes are big enough to read from the usual camera at the texture's size: about two to four values per material, a lighter edge where light catches, a darker one in creases.
- **Color only:** a texture holds the material's color and painted form, not the light. No cast shadows, no sun direction, no strong highlights baked in, since the sun moves through the day. Soft occlusion in deep creases is fine.
- **Sizes stay as they are** (512 to 1,024 px for buildings, 1,536 px for dinosaurs, 512 px for people and livestock). The look comes from what is painted, not from more pixels.
- **Bump maps** stay, with soft rounded relief, not sharp noise. Detail textures (the Surface detail setting) add finer strokes, not grain.
- **Procedural textures** (`util/tex.gd`) are painted the same way: directed strokes and a few flat values, not value noise.
- **Condition:** park buildings are well kept and in daily use (Matt, 2026-12-09). Wear, rust and overgrowth only on the reserve's ruins and the old truck.
- Codex, 2026-12-14 (pending review). Carry warm limestone from guest paths through plazas and main streets. Use broad strokes across large flags, faint sand joints and a continuous darker rim only at open edges.

### Shapes

- **Animals:** true to current scientific reconstructions, with muscle, fat and soft tissue (no shrink-wrapped skull and ribs), each species' own integument. Proportions are never exaggerated for effect.
- **Buildings:** the 1990s expedition outpost, simple readable masses, straight true walls. No signposts or floating lettering: a building says what it is by its own shape.
- **Drinks Stand** (Matt, 2026-12-15, codex-24). Keep the seller visible from the path and at the default 48° strategy angle. Codex raised the striped edge to 2.32 m, shortened its reach and brought the figure 25 cm closer to the counter. Compare Low and Medium at 2 m on foot and 8–70 m away in strategy view in `~/.cache/dinopark-agents/shots/codex-24/`.
- **Rooms** (Codex, 2026-12-14, pending review). Carry stained timber and brass trim inside. Frame cream walls with a darker lower panel. Pool the light on the working side of the room, with a cooler wash in clinics and labs. Feather cool contact shadows under furniture and staff on every preset.
- **People:** real proportions, simple clothes in the clothes colors, faces kept simple.
- **Cliffs** (Codex, 2026-12-15, pending review). Carry broken beds of stone across steep faces, dipping slightly with the ridge. Give exposed stone a cool sky fill so seams remain visible in shade.
- **Exhibit fences** (Codex, 2026-12-15, pending review). Follow the grain of each timber slat and the length of each steel brace. Set slate collars and pale bolt heads against stained timber or teal posts. Keep ochre and ink in narrow bands along the lintel and moving leaves. Leave the red tint for damage.
- **Placed rocks** (Codex, 2026-12-15, pending review). Break each silhouette into broad faces with softer shoulders on boulders. Wrap interrupted mineral seams around the sides. Carry violet stone at the ground through to warm stone on the upper planes.
- **Silhouettes over triangles:** low-poly models with smooth shading are fine. What matters is a clear silhouette from the strategy camera and in first person.

### Foliage

- Codex, 2026-12-15 (codex-30, pending review). Keep bark solid when walking under a crown. Clear green leaves within 2.25 m of the lens and bring them back to full coverage by 3.25 m on every preset. Check both walk views on the stocked reserve near (257, 68) and (257, 109) meters.

- Codex, 2026-12-15 (codex-26, pending review). Break up the ordinary canopy with the slender dark spires of Italian cypress and the hanging olive sprays of weeping willow. Keep openings between the curtains of leaves so the low fork is visible on foot.

- Codex, 2026-12-15 (codex-25, pending review). Matt asked for a third giant. Give the sequoia a fluted cinnamon trunk with high, crooked limbs under a blunt crown. Matt asked for a higher, thicker crown on 2026-12-16 UTC (item-42). Leave about three fifths of the trunk clear. Overlap the jade sprays around the broken leader, with small openings at the tips. Browsing reveals the crooked limbs underneath. Codex@dellpc repeated only green samples. The lowest green rose from 8.8 to 11.3 m on the 18 m tree and projected green coverage rose 23%. Near and reduced triangles fell from 410/66 to 380/64. All 24 distant views gained green. A few layer edges remain visible directly above the tip. Compare the browse views with `--demo --giants` and the cameras in `~/.cache/dinopark-agents/shots/item-42/after.json`. Freeze shader time with `--fixed-fps 60 --time-scale 0` for a repeatable Giant Trees icon. In the Medium showcase, `--rendercount` lost 346–752 triangles per view and the first five draw counts matched. Headless `--showcase --crowd=1000 --framecost=1200` at fixed 60 fps gave 5.32 → 5.29 ms mean, ParkVisuals 0.02 ms both times.

- **Massed shapes:** clumps with a lit side and a shade side, like brush-painted masses, not hundreds of separate leaf cards. Lit leaves in leaf green with ochre on the tips, shade in jade and deep teal. No lime.
- Codex, 2026-12-14 (codex-15, pending review). Follow the giants’ layered fal crowns. Keep the wide, high umbrella of stone pine distinct from the whorled spire of Norfolk Island pine. Pair the arching fronds of Japanese sago with the forked Eastern Cape giant cycad. The Indian laurel fig has a low fork and a spreading crown, the southern magnolia an upright oval with cream flowers.
- **Distance simplifies:** far trees are fewer, larger shapes, lighter and cooler with the haze.
- **Grass:** leaf green when lit, moss in shade, ochre dry tips. Fewer, broader cards rather than many thin ones. Codex, 2026-12-14 (pending review). Group short blades into loose sweeps. Carry the leaf color through the roots and light both faces from above like the surrounding ground.
- **Flowers** are dabs of accent color from the flower row, never pure primaries in large beds.

### Sky, haze and water

- **Sky:** a painted gradient, warm at the horizon and teal-blue at the top, with big soft cumulus clouds: warm lit tops, violet-gray undersides.
- **Haze:** builds along the ground with distance, not with the camera's height, so the strategy view stays clear. Warm toward the sun, violet-blue away from it. Mountains step back in three or four bands of value.
- **Water:** jade over depth to deep teal, lighter and warmer over sand in the shallows, sky reflections softened, foam in cream strokes.
- Codex, 2026-12-15 (codex-21, pending review). Keep the jade-to-teal color ramp independent of opacity. Let the sand and fish show through the first meter, then build opacity faster toward 3 m. Use broad, soft glints even when looking toward the sun.

### Animals and people in the world

- **Hunting** (Matt’s request, 2026-12-15, codex-27, timing by Codex pending review). Keep the gaze steady and the neck low on approach. Lift into the rush, draw back, strike down and pull sideways. At a kill, give the head one stronger twist before taking and lifting mouthfuls on alternating sides. `DinoModel.HUNT_STYLE` sets the rhythm and range per hunter. Let the narrow beak stab quickly and the broad crocodilian head swing farther. Only Tyrannosaurus and Spinosaurus have open mouths in the mesh. Keep the other four jaw movements small to avoid stretching the face. Check the `HUNT` lines from `godot --headless --path . tools/rigging/check.tscn`.
- **Dinosaurs:** painted hides with plausible natural patterns (countershading, broken stripes, mottling) in the hide colors. Small display colors (crests, throats, wattles) may use the accent colors. A clear pattern of light and dark so each species reads from the strategy camera.
- **Guests:** a mix of the clothes colors per person, so a crowd reads as a soft mottle, not as confetti.
- **Staff:** khaki with deep teal, one uniform look for the whole outpost, each kind told apart by a small accent.

### The interface: museum plates

The interface looks like the plates of a natural-history book: warm paper, ink and one display serif.

- **Boot screen** (Matt, 2026-12-15, design by Codex@dellpc). Frame the Triceratops pair and the park tower in plate paper with a fine ochre rule. Set DINOSAUR PARK below the painting in the title screen’s spaced gold capitals, on one line as on the loading screen. Keep the dark stage visible around the plate at every window shape. See [Boot screen](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/main-menu.md#boot-screen).
- **Panels:** plate paper `#f3e7cb`, a thin ochre rule (`#c68a2e`) with a hairline inside it (`#d8c49a`), ink text `#2b231d`. A panel over the 3D view may be slightly see-through, never dark glass.
- **Type:** a display serif for names and titles (italic, deep teal), a humanist sans for everything else, figures with tabular numerals. Both open-licensed (SIL OFL), checked in under `assets/fonts/` with their licenses. The mock-up used Fraunces and Source Sans 3.
- **Bars and states:** good is deep teal to jade, warning is umber to ochre, danger is madder red.
- **Buttons:** the main action filled deep teal with paper text, the others outlined in deep teal.
- Matt, 2026-12-15 (codex-23). Fill the start menu buttons in forest green. Codex chose `#285638` with paper text and cream descriptions, lifting to `#356947` under the pointer with an ochre rule. Pressing returns to deep teal. Draw 2× and 4× as two and three solid triangles. Keep open arrows for the dock.
- Codex, 2026-12-14 (pending review). Use Source Sans 3 at weight 500 for small tabular figures and Fraunces Italic at weight 600 for plate titles. Darken warning text to umber and jade text toward teal for contrast. Keep ochre on borders and meters. Use paper lettering with an ink outline for notices drawn straight over the world.
- **Icons:** one set, inked lines of one weight in ink color. No emoji, no mixed styles. Codex, 2026-12-14 (pending review). Use a round two-unit stroke on a 20-unit grid for HUD buttons. Reverse ink to paper on selected teal buttons and keep counts on small madder disks.
- **Compass and map** (Codex, 2026-12-14, pending review). Keep the compass face paper even when pressed. The long madder point shows north and the short ink point shows south. On the map use leaf and moss for low ground and forest, rock for heights, jade to deep teal for water and paper for buildings. Reserve brighter tints for small marks that need to match the legend.
- **Portraits:** Dave, Paula and the staff painted in the same hand as the world, like plate illustrations. Codex, 2026-12-14 (pending review). Frame both advisers in ochre with a tight head-and-shoulders crop. Keep Dave against jade foliage and Paula against sunlit sand so the two read apart even in the notification list.
- **First person** keeps the interface to what is needed, in the same style.

### What every preset keeps

The look must hold on Low on `mjapc`. Textures, the palette, the grade and the light are the same on every preset and cost about what the game costs now: the grade is one table lookup in the adjustment pass, which is already on (saturation and contrast 1.06 in `main._setup_environment`). Only extras go behind settings: the brush filter (High and Ultra, a real post pass after the transparent objects, measured on `dellpc` first), and any extra haze or occlusion pass that measures over its budget.

### Off-model

- Neon or pure primary colors, lime greens, highway-yellow paint, black-and-yellow hazard stripes.
- Photographic textures, per-pixel noise, film grain, chromatic aberration, lens dirt.
- Outlines, cel shading, toy or chunky proportions.
- Black or neutral gray shadows, gray fog, a sepia or orange wash over the whole frame.
- Paper borders, vignettes or canvas texture laid over the 3D view: the plates are the interface only.
- Lettering on models, signposts in front of buildings.
- Rust, grime or overgrowth on the working park.
- Anything taken from the famous film or another game ([project rules](../AGENTS.md#rules)).

### Checking new art

- Look at it from the [five comparison cameras](perf/standalone-visual.md#reference-views) at 10:48 and in golden hour, and in first person, and set the pictures beside the concept pictures (`art-direction/img/*-B.jpg` in the project files).
- Ask the five checks above. Then: does a surface go past the palette's limits, is any light baked into a texture, does it read from the strategy camera?
- fal references are checked against this guide before the mesh is paid for. Follow the [environment art guide](../tools/environment/README.md) and [spending ledger](handoffs/living-paleoart.md#fal-spend).

## Where the look stands

**Historical art review.** The following audit, production record and capture instructions describe the December 14–16 shipping work. Use the [current review procedure](perf/standalone-visual.md) on `dev`.

Codex, 2026-12-14 local, before the fish change, pending Matt’s review. Matt called out fish and rooms and set the giant trees and new buildings as the standard. On the contact sheets in `~/.cache/dinopark-agents/shots/codex-14/`, compare the overlapping foliage of giant A, the roof seams and joinery of headquarters and the fitted drawers on the owner’s desk. Each reads at a distance and rewards a closer look. **A** holds that standard, **B** reads well with local gaps, **C** loses form, surface or lighting at walking distance, **D** needs rebuilding. Grades apply to each item in a group. Order reflects visibility and Matt’s priorities. These are stills, so grades cover appearance, not movement.

1. **Fish, D before codex-14, B after** (`world0`). A dark diamond with a separate triangle behind it, even clear of the water. Codex gave the fish a tapered body, a jaw, an ochre iris and a gill cover. The forked tail and paired fins read through water. Jade bars, a warm stripe and a pale underside show in a leap. The deepest shadows still hide most color. See the paired bank and leap views in `fish0` and `fish1` and use `--demo --flylook` to check the school. The single indexed mesh in `Fishery._fish_mesh` uses 184 triangles per fish on both presets, one draw for up to 600 fish and the existing swimming shader.
2. **Rooms and people at work** (`room0–1`). **D** for the ticket hall at both entrances, clinic, shop, all three food stands, lab, hatchery, R&D, both ranger rooms, cleaning store, depot, both workshops, landscaping shed, guest office and security. Repeated blocks stand in for everything from merchandise to machines. Fix the common counter, shelves, chairs, hardware and contact shadows first. **C** for the restroom, museum, resort lobby, all three restaurants and staff lodge. Partitions, skeleton, pendants and tables give them identities, but flat ceiling panels, saturated trim and empty floors dominate. **B** for the cabin and HQ including the owner’s office. Keep the cot, lamp, desk set and personal objects. Lift dark furniture out of brown ambient light. Employees **C** up close, with the same stiff hands and indistinct features as guests and little to tie them to their trades.
3. **Ground, rocks and water** (`ground0`, `world0`, showcase comparisons). Mountains **C** before codex-20, **B** after (Codex, 2026-12-15, pending review). The old overhead projection stretched cracks into near-black streaks. `Tex._cliff` uses the placed rocks’ brush and a wash of violet stone, warm stone and limestone. The terrain shader blends three projections by slope with extra sky fill on rock. Compare the demo peak at eye level and from above in `~/.cache/dinopark-agents/shots/codex-20/`. The skyline still follows the original triangles. All five placed rocks **C** before codex-19, **B** after (Codex, 2026-12-15, pending review). The slab edge used to stretch the speckled masonry texture. Now `Rocks` aligns corners across tiers and maps `Tex.S_STRATA` around the sides and across the caps separately. Low and Medium keep the same paint in the shared world material. Compare the demo path and the `--rocks` grid in `~/.cache/dinopark-agents/shots/codex-19/`. Deep tree shade still hides some seams. **B** for grass, beach and paths. Break up abrupt sand edges. Water **B** in sunlight, shaded shallows **C** before codex-21 and **B** after (Codex, 2026-12-15, pending review). The water shader softens the sun’s reflection and increases opacity with squared depth while keeping the original jade gradient. Fish read as dark silhouettes in shaded shallows. Deep pools still hide them. Compare the bank and strategy views in `~/.cache/dinopark-agents/shots/codex-21/`. Sky **A** near the horizon, distance haze **B** where several ridges merge.
4. **Outdoor furnishings and effects** (`props0–2`, `effects0`, `world0`). Lamp, bin and bollard **C** before codex-31, **B** after (Codex, 2026-12-15, pending review). At walking distance the lamp has six framed panes under a sage cap. Brass studs pick out the bin’s timber slats. Wrap the bollard’s ochre and ink band between brass collars. All three share deep teal enamel. `tools/environment/bollard.py` bakes the profiles, with the lamp and bin on the furniture atlas and the posts still in one MultiMesh. Compare Low and Medium in `~/.cache/dinopark-agents/shots/codex-31/props0.jpg` and `props1.jpg` (lamp and bin staged beside the demo bollards). Both fence kits and sliding gates **C** before codex-22, **B** after (Codex, 2026-12-15, pending review). The old sliding leaves had torn slats and incomplete bars. `ParkVisuals` and `Gates` now build continuous members with the same `Tex.S_JOINERY` paint on both presets. Bolts and washers on the posts drop out at distance. Compare the bank, path and strategy views in `~/.cache/dinopark-agents/shots/codex-22/`. **B** for bench, table, parasol, planter, garden bed, camp gate, fire ring and supply crate. **A** for the cot, locker and office props, especially the globe, painted map, framed mural and upholstered furniture. Dust and splash **D** before codex-18, **B** after (Codex, 2026-12-15, pending review). At arm’s length, sand and earth billows slow and thin as they spread. Jade and cream drops stretch along their arcs, round at the top and fade on return. The same two-triangle stroke serves fountain spray. See `scripts/world/effects.gd`, `shaders/particles.gdshader` and the lifetime comparisons in `~/.cache/dinopark-agents/shots/codex-18/` (Low with Effects enabled and Medium). Flock **C** up close before codex-32, **B** after (Codex, 2026-12-15, pending review). A cream breast and ochre bill keep the island gull visible head-on. Slate wings carry a pale bar and dark, separated tips. The wrist follows the shoulder into each beat and the birds glide between bursts. `Effects.bird_mesh` faces +Z and uses alpha zero for the moving wings in `shaders/birds.gdshader`. All four flocks share one MultiMesh and one surface, 282 triangles per bird. Compare `flock0.jpg` and `flock1.jpg` in `~/.cache/dinopark-agents/shots/codex-32/` (Low with Effects enabled and Medium).
5. **People and vehicles** (`people0–1`, `vehicles0`). Owner **A**, cleaner, driver, mechanic and ranger **B** for recognizable uniforms, all twelve guest types **B** at crowd distance and **C** in conversation before codex-33. Codex, 2026-12-15 (pending review). Give the eyes a tapered upper lid, dark iris and muted ivory at the corners. Let each face’s brows, nose and mouth follow the selected skin tone. `tools/people/faces.gd` bakes these strokes across the seams in the 512 px skin masks. Compare Low and Medium in `~/.cache/dinopark-agents/shots/codex-33/`. Refine fingers and cloth folds before adding more outfits. **B** for the assembled bus, safari truck, maintenance truck, ranger jeep, buggy, cart, helicopter and balloon. Cab fittings and wheels vary from crisp to smeared. Old truck **C** before codex-34, **B** after (Codex, 2026-12-15, pending review). Frame the cab glass with a dark seal and carry pale sky strokes across the panes. Fit a recessed steel rim around each rolling cap. Keep the rings concentric so they read the same through a turn. The close shell in `tools/environment/old_truck.tscn` uses the existing paint and adds no draws. Compare the assembled reserve truck in `~/.cache/dinopark-agents/shots/codex-34/truck0.jpg` and `truck1.jpg` with `--reserve --stock --ruins=garage,drive`. Judge the assembled rides with their seats and glazing.
6. **Animals** (`species0`). **A** for Ankylosaurus, Deinosuchus, Stegosaurus, Triceratops and the vulture. Scutes, plates, frill and flight feathers carry across scales. **B** for Allosaurus, Brachiosaurus, Deinonychus, Edmontosaurus, Spinosaurus, Thescelosaurus and Tyrannosaurus. Codex@dellpc (2026-12-15, pending Matt’s review) grouped their [flank markings](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/models.md#painted-flanks-and-crest) along the muscles in items 16 and 17. The hip bars and patches carry across scales. The feather fans are subtle from above and the old dark leg creases remain on Edmontosaurus and Spinosaurus. Quetzalcoatlus **B** in both poses. Item-19 carried the flying animal’s madder crest over the folded ridge, softening the edge at the eye. Goat and pig **B** with rounded [lower legs](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/models.md#livestock-contours) and a pig tail that stays with the rump at full stride. See the [motion checks](#animal-comparisons).
7. **Exteriors and decorations** (`exterior0–3`, including legacy buildings). Viewing Tower and its shared camp lookout mesh **C** before codex-35, **B** after (Codex, 2026-12-15, pending review). Run the grain along each brace and across each tread. Seat the splayed legs in teal shoes and mark the joints with square brass heads. Keep the lowest bay open for entry and the rails below eye level. `RideModels._tower` uses the fence joinery texture on both presets. Compare the approach, corner, stairs and deck in `~/.cache/dinopark-agents/shots/codex-35/tower0.jpg` and `tower1.jpg` with `--demo --decks`. Viewing Platform **C** before codex-36, **B** after (Codex, 2026-12-15, pending review). Keep the original canopy over seven landing planks. Align the eight separate treads with the walk up, leave the front beam open between the handrails and carry the tower’s stained timber, teal fittings and brass onto the smaller frame. Check the view from the deck with `--demo --decks=platform,first`. Compare Low and Medium in `~/.cache/dinopark-agents/shots/codex-36/platform0.jpg` and `platform1.jpg`. Balloon field **C** before codex-37, **B** after (Codex, 2026-12-15, pending review). Lead the eye from the path over the seven timber planks to the basket. Keep the ballast off that line and the rope below the rim. A madder and cream windsock and six pale fan blades distinguish the two back corners. Compare the docked and open field with `--demo --balloons` in `~/.cache/dinopark-agents/shots/codex-37/field0.jpg` and `field1.jpg`. Grand Garden **C** before codex-38, **B** after (Codex, 2026-12-15, pending review). Keep the four clipped corner spires. At each entrance pair low jade leaves over rose flowers with a taller aloe in an ochre bed. Fold the leaves along their length and let gold florets hang below the madder buds. Compare the loop on foot and from above with `--demo --grand` in `~/.cache/dinopark-agents/shots/codex-38/garden0.jpg` and `garden1.jpg`. The Topiary Garden (**C** before item-13) now has individual leaves over the clipped shapes. The Flower and Fountain Gardens (**B**) carry raised beds around the sundial and fountain. See [small gardens](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts/building-art.md#close-planting-in-the-three-small-gardens). The bus stop, shelter and cleaning hut (**B**) now have a slatted bench and route diagram, louvers and door hardware, and roof seams and a broom rail respectively ([service exteriors](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts/building-art.md#service-exteriors), item-27). Both batches are Codex@dellpc’s choices of 2026-12-15, pending Matt’s review. **B** for the small entrance, Brassclaw and Tidewater food stands, drinks stand, feeders, hatchery, helipad, small maintenance garage, picnic area, restroom, tour station, dome and dome entrance. Empty openings, large plain panels or heavy trim need a second level of detail. Egg sculpture, statue, gazebo and dig pit **B**. **A** for the remaining exteriors including the orchard stand, all restaurants, playground, billboard, fossil display and the seven ruins. Keep weathering confined to abandoned sites.
8. **Foliage and interface** (`trees0`, `ui0`). Giants and cycads **A**, both conifers and broadleaves **B**. The broadleaf forks still expose flat edges of sprays. Ground cover **B**, check transitions to bare grass on Low. Adviser portraits, ink controls and paper typography **A**. Park HUD, Manager and Paleontology windows **B** for the screen area occupied and large empty lower panels. These UI grades predate the smaller panes in `b9b7545`.

### Animal comparisons

Codex@dellpc, 2026-12-15, GTX 1660 Ti. Compare Low and Medium at walking height and from above in `~/.cache/dinopark-agents/shots/item-{16,17,19}/`. For the seven hides, use `--demo --nohud --models=walk --turn=1.42 --shots=FILE` at fixed 30 fps with the item-17 camera files. Check the hip eight frames apart. Use the close views for the crest and livestock because the showcase cameras largely miss them.

The seven 1,536 px albedos grew by 547,691 bytes in total. The folded crest texture shrank by 6,139 bytes. On Medium with `--showcase --speed=0 --nohud --rendercount --rckinds=dinosaurs`, dinosaur draws held at 13/22/17/28/32/18 on repeat. Goat and pig grew from 700 to 796 and 682 to 772 triangles respectively (+4,027 bytes together). With `--rckinds=dinosaurs,livestock`, total draws stayed at 183/256/260/307/218/204 and whole-frame triangles rose by at most 0.17%. Use totals because isolated shots drifted.

Headless at fixed 60 fps with `--showcase --preset=1 --crowd=1000 --framecost=900`, mean frame times in ms were 7.10 → 6.18 (item-16), 6.07 → 5.57 (item-17) and 5.81 → 5.96 (item-19). Treat the differences as run variation. The livestock tick stayed at 0.03 ms. Run `tests/run_all.sh -k 'rigtest|icontest|dinotest|pigtest|preytest'`.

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

The style guide above came first (2026-12-14). The work after it runs as tasks for Codex and Grok Build in `docs/handoffs/assignments.md` (Matt, 2026-12-14: they do the building, Claude coordinates and reviews), each with its own handoff, folded into this file when reviewed. The lead's handoff, with the task list and the fal spend so far, is `docs/handoffs/living-paleoart.md`.

The palette, color grade, core buildings, interface theme and first environment and character passes are in the game. The current priorities are Matt’s named requests and then the lowest grades in [the visual audit](#where-the-look-stands). Check the [art lead’s open list](handoffs/living-paleoart.md#left) before scheduling a follow-up. Additional contact shading, ground haze and the High and Ultra brush filter still need measurements. Check the filter after transparent objects draw.

## Living Paleoart production record

Matt chose this direction on December 14, 2026. Scope, palette limits and remaining approvals are tracked in the [lead handoff](handoffs/living-paleoart.md). These are the artists’ results on the listed revisions. The numbered Codex runs below refer to `codex-N`, distinct from the later numbered backlog items. Unless noted, find the comparison pictures on dellpc in `~/.cache/dinopark-agents/shots/codex-N/`. Use `./play` for NVIDIA tests on that machine and compare the same camera, window and preset.

### December 14, 2026

| Run | What changed | What to compare |
|---|---|---|
| Codex 3 and Grok 3 | Shared [palette](#palette-in-code-codex-3-2026-12-14) and [lighting](#light-in-code-grok-3-2026-12-14), including the lower sun and 3D color table (`461a35d`). | One extra lookup in the existing adjustment pass. Codex 3 had no pictures. The later sky comparison includes the earlier world. |
| Codex 5 | Replaced 35 buildings and 30 menu images (`1ec72cf` through `1213081`). Preserve openings, roof fixtures, signs, seating and bay clearance on remaining structures. | Building triangles fell from 439k to 377k. No view gained draws. The dome entrance’s raised steps conflicted with the existing stair cut in `RideModels.hut` at z = 0.95–1.2. |
| Codex 6 | Narrowed the warm horizon band and painted warm cloud crowns over violet bases (`8c1eebc`). Added frozen storm shots (`b1d1ee6`). | Same draws, passes, fog and grade. The `history-before.jpg` sheet starts from `2c44396`. Also check `before-after.jpg` and its morning, evening and storm versions. |
| Codex 7–8 | [Museum plates and roster refresh](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts/advisers-ui.md) (`d7754b8`, `97d9e2c`, `39e3a90`, `d6e40dd`). Both complete OFL licenses now [ship with exports](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/main-menu.md#credits-and-licenses). | Ink on paper measured 12.6:1 and teal buttons 8:1. Median roster refresh fell from 57.4 to 2.5 ms, though first open still took about 37 ms. |

### December 15, 2026

| Run | What changed | What to compare |
|---|---|---|
| Codex 9–11 | 24 ink icons, the compass and minimap and 256 px paintings of Dave and Paula (`a8fc6a7`, `c70638f`, `425932f`, `d35796a`). | Manager HUD 0.66 → 0.54 ms. See the later [Manager refresh](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts/advisers-ui.md#manager-window-refresh-codexmjapc-2026-12-15). |
| Codex 12–13 | Matt asked for calmer ground and fuller trees. Limestone flags, shorter leaf cards and painted sprays (`f9187ca`, `6506140`, `c215bd2`, `9db88c2`). | Ground sheets came from Intel UHD 630. On GTX 1660 Ti merged tree triangles fell about 4%, with peak Low GPU time 0.113 → 0.049 ms. The next tree pass replaced these six species. |
| Codex 14 | Matt’s quality audit and rebuilt fish (`fd5b49f`). | 16 → 184 triangles each. One draw for 600, isolated GPU 0.058 → 0.120 ms. |
| Codex 15 | Stone pine, Norfolk Island pine, Japanese sago, Eastern Cape giant cycad, Indian laurel fig and southern magnolia (`3530b9b`, `927c942`), with 160 px depth-layer tiles. | Same draws, fewer merged triangles. Sources and rejected fig are under `~/.cache/dinopark/fal-stage/codex-15/`. |
| Codex 16–17 | [Walk-in rooms](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts/interiors-story.md) gained lighting, trim, furniture and contact meshes (`6376443`, `9f764a7`). Stage furniture and eight fixed layouts during load (`47a9478`, `086b86d`). | Check all 24 room entries in 21 layouts. Across 25 views, mean Low 1.85 → 1.84 ms and Medium 1.90 → 2.07 ms. First draw worst 97 → 14 ms Low and 96 → 19 ms Medium. Loading grew about 300 ms. |
| Codex 18–21 | Dust and splash strokes, layered rocks, cliff projection and clearer shallow water (`aa19275`, `b5c9bcb`, `a83eed6`, `38dc4cd`). | Two triangles per particle, 500 cap and one draw. The five rocks kept their geometry budgets. Near-black cliff area dropped from 55% to 2% Low and 5.6% Medium. Check fish in deep water. |
| Codex 22–24 | Rebuilt fence panels and gate leaves, filled speed icons, green title buttons and the higher drinks awning (`616ee9f`, `763f449`, `9d1c6d5`). | Walk-shot fence triangles fell 102k → 76k Low and 200k → 133k Medium. Buttons measured 6.9:1. The awning clears 2.32 m, up from roughly 1.5 m. |
| Codex 25–26 | Added the giant sequoia (`e2e600d`, `ac96cdf`), then Italian cypress and weeping willow (`fde36c8`, `c642d37`, `1a0f5f2`). Narrow the willow and lift its sprays away from paths. | The giant added up to six calls per shot. Cypress and willow kept draws steady and triangles within 0.5%. Near meshes have 438 and 572 triangles respectively, then 88 and two at distance. Keep the rejected willow as a reference for missing leaves. |
| Codex 27–30 | Six [hunter sequences](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/models.md#hunting-pose-sheets) (`ec2bd6b`), [playing an animal](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts/game-modes.md#playing-an-animal) (`bd5d8c6`), [first playtest](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/playtest/2026-12-15-codex.md) and leaf fade for walking (`75c6893`). | Hunter draw count held and animal time shifted 1.32 → 1.34 ms. The target’s water state lets the pig swim during play. Other runs retained their tick checksum. Foliage clears near the camera, trunks stay solid. |
| Codex 31–33 | Fittings for lamps, bins and posts, painted gulls and twelve guest faces (`673ece3`, `28a3adc`, `d5f2d02`). | Same draw counts. Inspect the hiker’s left brow, the girl’s lower lip and the sundress brim at close range. |
| Codex 34–38 | [Reserve truck, tower, platform, balloon and Grand Garden](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts/building-art.md#close-views-of-the-reserve-truck-and-park-attractions) (`36a20f8`, `6ca8535`, `c60d333`, `40a08d2`, `244d7f3`). | Tower +924 triangles, platform −1,858. No added draws, same 600-tick checksums. |
| Codex 39–43 | [Tooling review](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/tooling-review.md) (`662cace`), failed-worker handling (`37798e5`), [single-rig workflow](models.md#fit-and-bind-one-dinosaur) (`2c6f037`), pose sheets and skin weights (`1822650`, `a5630b9`, `a71c31f`). | Failed jobs stop before stale output reaches fitting. Recheck lip markers after mesh changes. Only Spinosaurus and Tyrannosaurus showed a clear change of gape. |

### December 15 local time, December 16 UTC

**Higher sequoia crown, item-42.** At Matt’s request, Codex@dellpc reused the codex-25 model and painting in `8413b53`. The [foliage measurements](#foliage) cover the resulting shape and cost. Two projected views counted 38,873 → 47,655 green pixels across four slices. The footprint stayed 8.264 × 7.744 m. All non-sequoia pixels in both forest atlases matched. On dellpc, use `~/.cache/dinopark-agents/shots/item-42/after.json` with `./play --demo --giants --nohud --shots=PATH`. In `browse.jpg` the tree at (100, 67) progresses from healthy through browsed, dying and dead. Repeat with `--overgraze=X,67,20` using 107, 104 and 100 for X.

To reproduce the bake from the existing `~/.cache/dinopark/fal-stage/item-42/` stage with NumPy, SciPy and Pillow, run the following from the repository root. The `trees` output directory must exist. The JSON, mesh, texture, forest atlases and frozen icon repeated byte for byte. `scenerytest`, `treetest` and `icontest` passed, as did the 127-test suite.

```sh
stage="$HOME/.cache/dinopark/fal-stage/item-42"
python3 tools/environment/prepare.py "$stage" giant_c
godot --headless --path . --import
godot --headless --script tools/environment/pack.gd -- "$stage/giant_c.json"
godot --headless --script tools/landscape/export_trees.gd -- "$stage/trees"
python3 tools/landscape/forest.py "$stage/trees"
godot --headless --path . --import
./play --fixed-fps 60 --time-scale 0 -- --demo --bakeicons --only=tree_giant
```

**Reversing dinosaurs, item-51.** Codex@mjapc added a signed walking phase to PoseKernel 2. See [movement, contact tests and the comparison frames](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/models.md#backing-away-from-a-fence). Neither item used new fal assets.

## How the comparison pictures were made

- Cameras: `tools/store/art_direction.json` (`--showcase --nohud --shots=...`, see `docs/testing-flags.md`), five shots: main street from the gate deck, first person in main street, the Brachiosaurus exhibit, the strategy view, the plaza from above. About two minutes for all of them in the cloud container.
- Concept paint-overs: each screenshot repainted by fal's `nano-banana-2/edit` with a style brief that keeps the composition (about $1.40 for 22 pictures). Brief and script: project files `art-direction/prototype/` (`paint.py`, `styles.json`).
- In-engine grades: a scratch patch, not on dev (`art-direction/prototype/look-prototype.patch`, `--look=A|B|C`): a 33-cube color table built in GDScript, tints on the sun, ambient, sky and fog colors in `main._update_sky`, a fog multiplier, and for B a Kuwahara (brush) filter. The filter was first a full-screen quad reading `hint_screen_texture`, but in this renderer the screen is copied before transparent objects, so the quad drew the lake bed over the water; the pictures apply the same filter to the finished frame instead (`prototype/kuwahara.py`), which is what a real post pass after the transparent ones would do. A starting point for the chosen direction's grade, nothing more.
