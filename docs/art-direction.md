# Art direction

Living Paleoart applies to Dinosaur Park. Use the [current model pipeline](../assets/standalone/README.md) and [viewer checks](testing-flags.md) for new art. Use [matched captures](perf/standalone-visual.md) and the [performance guide](perf/standalone.md) for reviews. Godot file names and flags in the dated design decisions (`scripts/...`, `shaders/...`, `--demo`) refer to the 0.3.1 [shipping reference](versions.md). In 0.5.0 the Godot frontend carries the same grade in [godot/scripts/grade.gd](../godot/scripts/grade.gd), the swatches and procedural paint in [godot/scripts/tex.gd](../godot/scripts/tex.gd) and the sky in [godot/shaders/sky.gdshader](../godot/shaders/sky.gdshader). The standalone SDL viewer draws them in [src/viewer/shaders](../src/viewer/shaders).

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

The camera survey (item-116, December 17, 2026) reviews a change against the same saved park. Keep the save, eye, lens, light and preset fixed for each pair, and keep the photos and report outside the repository. Each frame must match a second paused readback and leave the world unchanged, and the survey fails on a missing model. Cameras reuse uploaded assets but reset pose and detail history. In a view list, `advance_ticks` from 1 to 15 advances from the previous frame and keeps pose history (for animation), and the default 0 resets poses at the current tick.

```sh
python3 -B tools/standalone/art/review.py views.json
./view --shot-list "$PARK_SHOWCASE" --views views.json --threads 4 --size 1440x810 --frames 2 --output after --mute
python3 -B tools/standalone/art/review.py compare.html --compare before after
python3 -B tools/standalone/art/review.py gait.json --gait
./view --shot-list "$PARK_SHOWCASE" --views gait.json --threads 4 --size 1280x720 --output stride --mute
python3 -B tools/standalone/art/review.py walk.html --gait --compare old-stride stride
tools/models.sh --footing "$PARK_SHOWCASE"
```

Check the seller and the path at eye height, the width and brightness of the shore from above, and the change from jade to straw in the meadows. A shadow should still show the animal’s markings. Look for a soft contact beneath the planted foot and daylight under the lifted one.

On the dinosaur rigs, knees lead and elbows trail in the animal’s own frame. Check both sides through an entire stride and at rest, including across a slope. Goats and pigs have a different visible hinge below the belly. Their wrists fold forward and their hocks fold back.

Watch the weight move over each supporting foot. The head leads a turn, the shoulders follow and the tail catches up last. At rest the chest can rise without dragging the toes. In a fall the legs buckle, the ribs take the weight and the cheek settles on the ground. A carcass stays still when the camera moves away and returns.

Choices from that pass (Codex, pending Matt’s review). The desktop viewer keeps the 1536-pixel dinosaur albedo, and the browser and auxiliary maps keep the 1024-pixel cap. One fish mesh serves all visible stock, at most 600 fish. Motion is a draw-only layer over the simulation’s positions, speeds and behavior, using each species’ hip height and stride phase. Folded legs are fitted from bone lengths once per rig, and the painted mesh decides which jaw and tail points touch the ground first. A carcass loads at rest and the fall plays only on a live-to-dead change.

**Measured on feet.** The live sole check samples every planted sole against the ground for eight seconds at 60 Hz. At `29deff62` 142 of 34,112 contacts were over 10 cm (0.42%, against 9.93% at `3f5ce8d1`), with a 1.56 cm mean gap and a 23.69 cm worst. Some soles still miss steep or fast-changing ground: hadrosaur slot 3 had the largest error and tyrannosaur slot 13 61 samples over 10 cm. Check a solver change against both whole-body smoothness and this live test. The focused rig tests run with `PARK_TEST_MODELS="$PARK_MODELS" zig test --dep park --dep content -Mroot=src/model_test.zig -Mpark=src/kernels/standalone.zig -Mcontent=data/root.zig --test-filter 'dinosaur rigs'`. Frame rates from that pass are in [the performance guide](perf/standalone.md#living-paleoart-package-on-dellpc).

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

### Palette in code (codex-3, 2026-12-14, 0.3.1)

`Palette` (`scripts/util/palette.gd`) holds the table's swatches by name as sRGB `Color`s and is the one source of world colors in GDScript; nothing else keeps a color literal for these. Shaders get them as uniforms that `Looks._mat` sets when it makes the material (`grass_leaf`, `dry_grass`, `road_paint`, `gravel`, `limestone` as raw sRGB `vec3`s, mixed before the texture is converted to linear; water's `shallow_col`, `deep_col`, `foam_col` keep `source_color`). The terrain's vertex colors still carry the native encoding (`ground.zig`: red minus blue is dryness 0 to 0.16, green the corner noise), which `MapRef` compares byte for byte, so the shader decodes dryness and brightness and ramps grass from moss through leaf to dry grass. Guests' clothes keep the 14 shirt and 8 pants slots `NpcProfile` picks (same random draws); their pixels on the shared `Person` texture are repainted from the clothes swatches once at texture warm-up, at the 0.6 saturation ceiling. Hazard bands multiply the sign atlas in linear light, so ink is matched by brightness only (two independent colors in `world_surface.gdshaderinc` would be needed for its hue). Drawing only: the `TICKS` lines were byte-identical before and after, and `--framecost` unchanged (6.13 to 6.12 ms on the showcase with 1,000 guests).

### Light in code (grok-3, 2026-12-14, 0.3.1)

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
- **Label sizes** (item-140, 2026-12-17, `30795ff5`, `41cafd75`). Standard controls share one label size, an 11-unit capital height, across park, menus and office. Headings, captions and body keep separate styles under the player's interface scale. Longer labels get their space or split at words, edits scroll to the caret, and long names end in an ellipsis with hover text. The closed-park suffix reserves its real width so a five-digit guest count fits. Not yet checked: live GPU presentation, the projected office screen and frame timing.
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

## The order of work for Living Paleoart

The style guide above came first (2026-12-14). The work after it runs as tasks in `docs/handoffs/assignments.md`, each with its own handoff, folded into this file when reviewed. The Living Paleoart handoff, with the task list and the fal spend so far, is `docs/handoffs/living-paleoart.md`.

The palette, color grade, core buildings, interface theme and first environment and character passes are in the game. The current priorities are Matt’s named requests and then the lowest grades in the December 14–16 visual audit (linked below). Check the [art lead’s open list](handoffs/living-paleoart.md#left) before scheduling a follow-up. Additional contact shading, ground haze and the High and Ultra brush filter still need measurements. Check the filter after transparent objects draw.

## Earlier record

The December 14–16 work on the 0.3.1 shipping game is kept as it stood on December 17 in the [frozen art direction](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/art-direction.md): the graded visual audit (“Where the look stands”, A to D per item, with the animal comparisons), the look on 2026-12-14 before the direction was chosen, the three directions Matt chose between, the production record by day and how the comparison pictures and concept paint-overs were made. Its commands (`--demo`, `--showcase`, `--rendercount`, `--framecost`) belong to the GDScript game at that revision. Use the [current review procedure](perf/standalone-visual.md) on `dev`.
