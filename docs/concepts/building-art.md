# Building models and art direction

Part of the project notes: `CLAUDE.md` is the core and its index says which file covers what. Moved here from CLAUDE.md's Concepts section on 2026-12-12, unchanged.

- Models are built in code with `util/mesh_builder.gd`: set `mb.mat = Tex.S_WOOD` (or brick, shingle, metal, stone, stripe, glass, plaster, tile, concrete, thatch, leaf, canvas) before adding parts to choose their surface texture; `ground_shade = true` bakes soft shade toward a model's base. The world shader bumps surfaces by the texture (with `detail`); from `S_CANVAS` on, layers are paint (128 = vertex color, lighter = white paint); `S_SIGN`/`S_SIGN2` are an atlas of sign pictures (`Tex.SIGN_*`) put on boards by `mb.add_sign`. MeshBuilder also has `add_hip_roof`, `add_shed_roof`, `add_barrel_roof`, `add_dome`, `add_steps`, `add_awning`, `add_arch`, `add_railing`, `add_panel`, `add_box(..., skip)` to leave out hidden faces, `add_bar` (a rail without end faces) and `add_decal` (a sign picture on a bare quad: liveries, hazard bands); roof textures turn to follow the slope (`slope_swap`).
- Matt chose [Living Paleoart](../art-direction.md) on 2026-12-14 for the well-kept 1990s expedition outpost (2026-12-08/09). Use true proportions and broad museum mural brushwork. Paint cream plaster in patches, pale limestone footings, stained timber along the grain and sage roofs along the ribs. Use deep teal enamel, sea blue Tidewater trim and small brass or madder accents. Keep the texture evenly lit and free of shadows so the engine can move the sun.
- `tools/environment/generate.py` shares `LOOK` across all references. `STYLE` adds the outpost materials and building view. Run `tools/environment/model.py NAME` and inspect the reference before paying for the mesh. Run it again to fit, clean eligible textures, import and pack. See `tools/environment/README.md` for exceptions and fitting notes.
- Every building but the balloon field (apart from its kiosk) is an imported model (the hidden old gatehouse too, `ParkArt` `entrance`; since 2026-12-13 the Viewing Tower keeps only the model's roof, its stairs and frame are built in code, see `decks.md`) (the Helipad and the Picnic Area since Matt, 2026-12-10: fal models `helipad` and `picnic_area`. The helipad's landing surface, ring and H are laid over the model's top in `Building._m_helipad`, because markings on a flat top come out of the reduction smeared, and the model is sunk so the surface is `Building.PAD_TOP`, the 0.3 m the helicopter stands at) (`Building.ART` maps a type to a model under another name; restaurants and food stands have one per theme, `VenueDesign.art_key`). No signposts or floating lettering outside buildings. The Welcome Center model stands at the back of its plot behind a paved forecourt (`_m_welcome_center`). The paramedics' buggy is the `medic_buggy` model. The Resort Hotel is the one model kept at more detail (Matt, 2026-12-09: 30,000 triangles close up, 5,300 at a distance, a 2048 px picture; `prepare.py` `DETAIL` and `rebake.py`), and its pool is added in `Building._resort_pool`.
- Buildings share a cached mesh per type. Generated landmarks, shops and feeders use ParkArt. Other buildings use the builder functions and shared furniture atlas. Front is +Z, centered inside the unrotated footprint. See `tools/environment/README.md` for fleet, foliage, fence and building asset preparation. Use `--buildingtris` and `--vehicletris` to check actual indexed triangle counts.
- Hidden building types (`"hidden": true`) load but are not offered (`entrance_small`). The old 4 x 3 hotel is gone (Matt, 2026-12-09): version 1 saves no longer load.
- Guest paths and plazas (Matt requested calmer paving on 2026-12-15 UTC, Codex chose limestone pending review). `Tex._paving` paints 24 flags per 4 m square with broken sand joints. The terrain shader carries the same pavement across junctions and adds a continuous gravel-colored edge on exposed sides. The Path tool uses `BuildGlyph` and the baked `g_path.png`. Check with `--demo --bakeicons --only=g_path`, import, then `--demo --icontest`.

## Close views of the reserve truck and park attractions

Codex measured these changes on 2026-12-15 with Godot 4.7 and the GTX 1660 Ti on `dellpc`. For each revision, remove the assembled object with RenderCount and measure the difference in a settled view. Draw counts stayed fixed. Medium includes shadows. Use the isolated views for costs because subtracting whole groups in the showcase sometimes gave negative counts.

| Object and local capture scene | Scene flags | Low draws | Low triangles, old → new | Medium draws | Medium triangles, old → new |
|---|---|---:|---:|---:|---:|
| Old truck, `truck34` | `--stock --reserve --ruins=garage,drive` | 2 | 10,574 → 12,054 | 3 | 20,140 → 23,100 |
| Viewing Tower, `tower35` | `--demo --decks` | 2 | 3,232 → 4,156 | 4 | 6,464 → 8,312 |
| Viewing Platform, `platform36` | `--demo --decks` | 2 | 1,298 → 1,200 | 4 | 2,596 → 2,400 |
| Balloon field, `field37` | `--demo --balloons --cam=139,10,0,0.7,10` | 3 | 6,702 → 8,002 | 9 | 20,106 → 24,006 |
| Grand Garden, `garden38` | `--demo --grand --cam=139,10,0,0.7,10` | 4 | 26,876 → 28,476 | 12 | 80,628 → 85,428 |

- The [truck bake](../../tools/environment/README.md) reads axle positions from `WheelSet.FIT`. Only concentric steel sections belong on the stationary shell. The rolling cap and shoulder stay exposed. The painted glass is opaque. The close shell grew from 9,566 to 11,046 triangles and 241,783 to 261,506 bytes. Wheels still cost 1,008 triangles in one draw and the distant shell still has 2,600 triangles.
- The tower and reserve lookout share the same frame. Thicken the stair planks downward to preserve the tread tops. On the platform, leave the front beam open at the stairs. Check all 32 tread corners against the eight Walkway steps with `surface_get_arrays` because `get_faces` rounds coordinates. The full platform fell from 4,545 to 2,687 triangles on two surfaces. The table uses the reduced roof visible from the approach.
- Keep the camera rig over the 8 m balloon field when measuring. Following a balloon can switch out the near mesh. The gate stays open to the basket, the mat fills the 4 cm gap and the fan and windsock stay still. The docked balloon casts a dark shadow on Medium.
- The garden keeps its 24 path cells, seating and 17.9 m square bounds. A low rosette faces taller aloe spikes at each entrance. Leaves reach 1.4 m from the center of a 3.9 m bed. Backlighting darkens them and the small flowers merge at strategy distance.

### Repeating the comparisons

The scenes are local to `dellpc`. Copy the named `.gd` and `.tscn` pair from `~/.cache/dinopark-agents/shots/codex-N/` into the clone's ignored `.godot/` folder, where N is the number in the scene name. Set `OUT` to an existing image folder. With isolated user folders and the GPU and suite locks, run the following at presets 0 and 1. Use 220 frames for the first three scenes and 250 for the last two.

```sh
./play --disable-vsync --fixed-fps 60 res://.godot/SCENE.tscn -- FLAGS --nohud --frames=FRAMES --speed=0 --preset=PRESET
```

For the corresponding simulation checks, use the scene flags without the camera and run `godot --headless --path . --fixed-fps 60 -- FLAGS --ticks=600`. Each pair produced identical `TICKS` lines. Local `./play --disable-vsync -- FLAGS --framecost=1000` runs used no camera override except `--cam=163,42,0.3,0.68,21` for the garden. One pair per preset cannot establish a speed change.

| Median frame time in ms | Low, old → new | Medium, old → new |
|---|---:|---:|
| Old truck | 5.42 → 4.99 | 6.01 → 5.84 |
| Viewing Tower | 4.12 → 4.05 | 4.71 → 4.64 |
| Viewing Platform | 4.25 → 4.08 | 4.65 → 4.61 |
| Balloon field | 3.30 → 3.33 | 4.25 → 4.19 |
| Grand Garden | 3.21 → 2.99 | 3.48 → 3.72 |

Run `tools/test/run_all.sh -j 4 -k 'outposttest|drivetest|walktest|viewtest|interiortest|balloontest|scenerytest'` for the related gameplay checks.

## Close planting in the three small gardens

Codex@dellpc, 2026-12-15, pending Matt’s review. The Topiary Garden has pairs of new leaves on the clipped dinosaur and corner shrubs. The Flower Garden has four curved bands of heather, cream, ochre and madder around the sundial. The Fountain Garden has a shorter bed of rose and cream flowers in each corner. Keep the center and the approaches clear. The original bowl height still sets the spray.

`tools/environment/gardens.tscn` bakes the additions into each existing material. It samples a pale patch of the original limestone for the vertex colors. Recheck those coordinates and the bed heights if replacing a source model. The far level keeps the original index list. No placement or care code changes.

To rebuild from the packed models before item-13, run the following from the project root after setup. Use the usual isolated user folders and GPU lock for the icon run.

```sh
src="$(mktemp -d)"
for key in topiary flower_garden garden; do
    git show "1f77d83:assets/environment/$key.res" > "$src/$key.res"
done
godot --headless --path . tools/environment/gardens.tscn -- "$src"
timeout 20m flock ~/.cache/dinopark-agents/gpu.lock ./play --demo --bakeicons --only=topiary,flower_garden,garden
godot --headless --path . --import
tools/test/run_all.sh -j 3 -k 'scenerytest|icontest'
```

On the GTX 1660 Ti, the first instance of each kind in the showcase at eye level (local camera at 2, 1.65, 3.1 m) kept one draw on Low. Medium with shadows kept three draws for the topiary and two for each flower bed model. The full meshes grew from 4,452 to 6,248 triangles for Topiary, 5,000 to 7,600 for Flower and 6,000 to 7,300 for Fountain. Distant triangles stayed at 1,500, 1,600 and 1,498 respectively. See the paired views in `~/.cache/dinopark-agents/shots/item-13/` (suffix 0 Low, 1 Medium).

The three resources grew by 126,696 bytes together. The bake seeds its generator by model name. Keep the clipped head and tail within the original plot. For a close comparison copy `plants13.gd` and `plants13.tscn` from the shots folder into `.godot/`. Export `D=~/.cache/dinopark-agents` and `S="$D/shots/item-13"` in turn. With isolated user folders run `timeout 20m flock "$D/gpu.lock" flock "$D/suite.lock" bash "$S/pair.sh" repeat`. Views 1 and 3 show the beds, 2 and 3 the dinosaur.

## Service exteriors

Codex@dellpc, 2026-12-15, pending Matt's review. The Bus Stop has a schematic of two lines meeting above a slatted bench. It is decorative and does not track the player's routes. The Storm Shelter has canopy brackets, a brass pull and four banks of louvers around the cupola. Its center sits 10 cm behind the roof center. The Cleaning Hut has standing seams down the roof pitch, gable vents, a divided sash and a broom rail. Both doors have brass kick plates.

The source is the three packed models at `ed66d43` with their existing 768 px textures. The bake uses MeshBuilder and the park palette, sampling one pale patch per texture for the fittings. Recheck the patches, mounting points and original triangle counts after replacing a source. Always start with the unmodified shells. The original vertex positions, UVs, index prefixes, bounds, distant indices and switch errors stay fixed. Each building still uses one surface. The additions cost 690, 464 and 370 triangles respectively at close range, with no new geometry at distance.

After setup, run from the root with isolated user folders on dellpc. Compare the hashes of the three resources across two runs of the scene. Check the approaches and rooflines with `--buildings` at presets 0 and 1.

```sh
src="$(mktemp -d)"
for key in bus_stop shelter cleaning_hut; do
    git show "ed66d43:assets/environment/$key.res" > "$src/$key.res"
done
godot --headless --path . tools/environment/service_exteriors.tscn -- "$src"
timeout 20m flock ~/.cache/dinopark-agents/gpu.lock ./play --demo --bakeicons --only=bus_stop,shelter,cleaning_hut
godot --headless --path . --import
tools/test/run_all.sh -j 3 -k 'scenerytest|interiortest|icontest'
```

### Checking the close meshes

On dellpc, compare the paired views under `~/.cache/dinopark-agents/shots/item-27/` (old above new). For the cached `service27` scene follow [the capture recipe](#repeating-the-comparisons) with `--buildings` and 510 frames. The front view on Low kept one draw per building and the front corner on Medium kept three with shadows. The fixed backdrop helps expose changes that nearby trees can hide.

| Building | Close triangles before → after | Distant triangles | Packed bytes before → after |
|---|---:|---:|---:|
| Bus Stop | 3,284 → 3,974 | 1,100 | 127,715 → 130,174 |
| Storm Shelter | 5,400 → 5,864 | 1,800 | 198,187 → 203,509 |
| Cleaning Hut | 4,500 → 4,870 | 1,480 | 171,307 → 167,339 |

For both the gardens and service exteriors, Codex@dellpc compared `./play --disable-vsync -- --showcase --cam=90,49,0.3,0.68,16 --framecost=1000 --preset=N` on the GTX 1660 Ti. Garden medians went from 4.80 to 3.78 ms on Low and 5.51 to 4.91 ms on Medium. The service buildings gave 4.14 to 3.80 ms and 6.13 to 4.79 ms respectively. Each is a single pair, insufficient to infer a speed change. Both batches kept the showcase `--ticks=600` checksum.
