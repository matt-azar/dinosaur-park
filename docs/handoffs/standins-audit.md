# Code-built stand-ins: audit and Blender remakes

Status: open

Matt (2026-12-20): "Do an audit of all the items in the game that are still code-built procedural standins or otherwise low-poly code-built objects. Make them better in blender. For example, the fruit on trees in survival mode." Item `item-197`, owner `Claude@cloud-standins`.

## The audit (dev 3b7ec2ec, 0.5.0-dev)

Code-built means drawn from `rendering/mesh.zig` primitives (`box` 12 triangles, `tube` about 4n, `ellipsoid` about 2·s·(r−1)): flat, vertex-colored, untextured, rebuilt into the per-frame world mesh. Every catalog building already has a GLB in `assets/standalone/buildings/`, so the code shapes in `landmarks.zig` (helipad, tower, gardens, dome...) only draw when the pack is missing. Ranked by how often the player sees the object up close:

| # | Object | Builder | Tris | Modes | Seen | Moving parts to keep separate |
|---|---|---|---|---|---|---|
| 1 | Rifle iron sights, muzzle flash | `gear_model.zig:82` `iron`, `:107` | ~140 | survival, reserve, missions | First-person hands, always | Flash is one frame; could go into `rifle_iron.glb` |
| 2 | Truck cab interior (dash, pillars, wheel, speedometer) | `cockpit.zig:98`, `:74` | ~800 | all, driving | First person while driving | Steering wheel and needle |
| 3 | Helicopter cockpit (brow, sills, dials) | `cockpit.zig:188`, `:152`, `:80` | ~600 | park, reserve, story | First person while flying | Attitude and gauge needles |
| 4 | Vehicle tires | `vehicle_wheels.zig:227` | ~900 a tire near | all | Always, close while driving | Each wheel rolls and steers |
| 5 | Forage fruit on trees | `camp_world.zig:62` `fruit` | ~56 a fruit, 5 a tree | reserve, survival, missions on foot | Often, at head height | Count falls as fruit is eaten |
| 6 | Campfire (stones, logs, ash bed, flames) | `camp_world.zig:38` | ~680 | survival, reserve | Up close, at night | Flames and sparks animate (stay code) |
| 7 | Snare catch and dropped pack | `camp_world.zig:54` `pack` | ~116 | survival, reserve | On the ground | none |
| 8 | Litter (wrapper, cup, can, bottle, box) | `litter.zig:64` | 20-60 a piece | park | Paths, walk mode and overhead | Many per cell: needs instancing |
| 9 | Feeder lift hatch, rails, beacon | `feeder_lift.zig:190` | ~280 | park, reserve | Beside every feeder | Two sliding leaves, blinking beacon |
| 10 | Feeder lift cage | `feeder_lift.zig:221` | ~890 | park, reserve | Each release | Rising cage, four folding walls, ram |
| 11 | Mission flag and cairn | `mission.zig:154` `pole` | ~470 | missions | At the finish | Cloth waves (stays code) |
| 12 | Dead tree "snag" | `wild_cover.zig:161` | ~500 | reserve, survival, browsed parks | Common where browsed | Instanced Group (`models.zig:879`) |
| 13 | Fence piers on slopes | `places.zig:317` | 24 | park, reserve | Under posts on slopes | Height stretches to ground |
| 14 | Bridges (timber and highway) | `terrain.zig:662-758` | many | park | Walked and driven | Fitted per cell: needs modular pieces |
| 15 | Construction frame | `landmarks.zig:482` | ~160 | park | Each new building, mostly overhead | Scaled to the lot |
| 16 | Interior contents (fossil trays, incubator eggs, hatchlings, journal, tooth) | `room_displays.zig:114`, `:163` | 250 an egg, 900 a hatchling | park, indoors | Close, rare | Counts follow park state |
| 17 | Dome tunnel lining | `passage.zig:187`, `:267` | quads | park, walk mode | Close, rare | Follows deck stations (architecture) |
| 18 | Gulls | `seabirds.zig:68` | ~100 | outdoors | Far, overhead | Wings flap |
| 19 | Fishery fish | `shoals.zig:168` | sculpted | water | When wading near fished water | Instanced |
| 20 | Fish in a jaw | `wild_splash.zig:238` | ~90 | played animal | Brief | Wriggles |
| 21 | Story tooth clue | `walk.zig:662` | ~160 | park story | Rare, close | none |
| 22 | Helicopter minigun, tracers | `story_gun.zig:22` | tubes | The Chase | Close while flying | Barrels spin, gun aims |
| 23 | Balloon burner flame | `residents.zig:786` | 1 ellipsoid | park | Small | Blinks |
| 24 | Monitor vents, power LED | `ui/office/workstation.zig:120` | tiny | park HQ | Close, rare | none |

Fallback only (a GLB exists and is used): snare, spear, axe, rifle stock, nest and eggs, supply crate, rescue helicopter, buildings, people, dinosaurs, vehicles, fences and gates, balloon, pterosaurs, owner. Unused GLBs: `assets/standalone/environment/{bench,bin,lamp,parasol,planter,table}.glb` (no Zig code reads them). Overlay markers (build previews, walk-start ring, measure tape, attack mark) and the bus-shelter route map stay in code on purpose.

## Order of work

Batch 1 (this thread): fruit, campfire (static part), pack, mission cairn and pole. Batch 2: dead-tree snag, construction frame, litter (instanced), feeder hatch and cage (separate moving parts). Batch 3: rifle sights into the rifle GLB, truck and helicopter cockpits (wheel and needles separate), tires. Then the rest by rank.

## How a prop is made

Blender scripts in `tools/blender/props/` (bpy 5.3 through `uv run --python 3.13 --with bpy==5.3.0`, headless). Each prop is modeled, UV-unwrapped, given procedural materials baked to one small PNG (256 or 512 px, color with a little baked occlusion), and exported as GLB with the PNG beside it into `assets/standalone/camp/`. Then `embedded.json`, `python3 data/models.py rebuild`, and the Zig draw calls `lib.furnishing("camp/NAME", ...)` with the old primitive code kept as the fallback.

## Done

Batch 1 (0.5.0-dev, first push after the claim): six Blender models in `assets/standalone/camp/`, built by `tools/blender/props/` and drawn through `lib.furnishing` with the old primitive code kept as the fallback.

| Model | Triangles | Texture | Replaces |
|---|---|---|---|
| `forage_fruit_a`, `forage_fruit_b` | 260 each | 256 px color + normal | `camp_world.fruit` ellipsoids (56 a fruit). Two skins alternate on a tree |
| `campfire` | 1,000 | 512 px | stone ring, teepee of five sticks, ash bed with embers. Flames and sparks stay code |
| `campfire_ashes` | 900 | 512 px | the spent fire: charred stubs in pale ash |
| `camp_pack` | 700 | 512 px | `camp_world.pack` (full snare and the death drop): canvas pack, flap, straps, brass buckles, striped bedroll |
| `mission_cairn` | 1,000 | 512 px | `mission.pole` stones, 7 m pole, collar and gold finial. The waving cloth stays code |

The embedded camp pack (`data/camp.dpz`) grew from 2.1 MB to 4.5 MB, mostly the PNGs.

Batch 2 (second thread, Claude@cloud-standins2): thirteen more models in `assets/standalone/camp/`, same builder and fallback rule.

| Model | Triangles | Texture | Replaces |
|---|---|---|---|
| `dead_snag` | 700 | 512 px | `wild_cover.snag` (code tubes). Bleached gray wood with grain, cracks, moss at the foot, root flare, splintered top. Same unit space, so `models.zig` scales it to each stripped tree's crown as before; cached in `Library.dead_tree` |
| `construction_frame` | 1,400 | 512 px | `landmarks.Site.frame`. Slab with formwork, posts, beams, joists, braces, scaffold plank, ladder, lumber stack, tarp-covered pallet, striped barrier on A-frame legs. Modeled on a unit lot and scaled to the lot by `Library.landmark` |
| `litter_wrapper`, `_napkin`, `_cup`, `_can`, `_bottle`, `_box` | 70 to 130 | 128 px | `litter.Piece.emit` near shapes. Painted near white and drawn with the piece's palette color as the instance tint (`Library.tinted`, new). Far pieces keep the three-triangle code profile |
| `lift_hatch` | 420 | 512 px | the fixed part of `feeder_lift.hatch`: shaft, striped rim, black corners, rails, end stops, beacon post |
| `lift_leaf` | 160 | 256 px | each sliding leaf (diamond tread plate, strips, hinges). The second leaf is the same model turned half round |
| `lift_beacon` | 90 | 128 px | the beacon lamp: tint 1.6 while it blinks on, 0.45 off |
| `lift_cage` | 690 | 512 px | deck, under-frame, posts, roof grille, ram (`feeder_lift.cage` without walls) |
| `lift_wall` | 190 | 256 px | each of the four folding walls, hinged at its origin; `feeder_lift.modeled` builds each wall's turned and tilted matrix |

The lift models are modeled for a 2 m cell and scaled by `half / 0.95`. `data/camp.dpz` grew from 4.5 MB to 7.1 MB.

Batch 1 review fix: the campfire stones read their soot from the distance to the fire's center, but each stone's paint saw its own origin, so every stone baked nearly black. `kit.settle` now moves a part's placement into its vertices; the stones are gray with soot on the inner faces.

## Measured

Godot frontend, llvmpipe in a cloud container, the Medium showcase with the models placed by a temporary hook (not committed): every model loads, is textured and lit, and casts shadows on High and Low. Pictures: project files `agent-shots/2026-12-20-standins/` (Blender previews `blender-*.png`, in-game `in-game-*.png`, `fruit-close.png`). Not seen on a real GPU, and not yet seen in an actual survival camp or on a forage tree in play.

Batch 2, same setup with a temporary hook (not committed) placing props and a block of full litter: snag, frame, litter (High and Low), the campfire fix, and the Showcase feeder at 123, 1.1, 225 through a release (`"feeder": true`) with hatch, leaves, beacon, cage and folding walls. Pictures: project files `agent-shots/2026-12-20-standins-batch2/`. The snag was placed by the hook, not seen on a stripped tree in a reserve. Feeder cage paint reads close to black in shade.

## Choices made (unconfirmed by Matt)

- A mango-like fruit with a stalk and one leaf, two skins (red-orange and yellow-green). The leaf is a thin solid so a one-sided material shows it from below.
- The lit fire is a teepee of five sticks so the code flames rise through it.
- One pack model for both the full snare and the dropped pack (the code used two colors).
- Batch 2: the construction frame no longer has the pile tinted with the building's color (one model for every lot). Litter keeps the code palette as a tint, so a can's ends and a bottle's cap take the color too.
- Normal maps on every prop (`normalTexture`, Blender tangent space). The renderer's `normal_amount` is 0.85 for any GLB with one.

## Workarounds

- `mission.pole` now takes `modeled: bool` and the caller asks `cairn(models, at)`: passing the model library into `pole` made its unit test analyze `models.zig`, which does not compile against the web SDL stub in `zig build test`.

## Tests

    uv run --python 3.13 --with bpy==5.3.0 --with numpy --with pillow python tools/blender/props/props.py [names] [--out DIR] [--preview DIR]
    python3 data/models.py rebuild && python3 data/models.py rebuild --check
    zig build test
    tests/run_all.sh -q

Batch 2 (before its push): `zig build test` exit 0, `tests/run_all.sh -q` ENGINE PASS, `zig build godot` and the pictures above.

## Left

Batch 3 (rifle sights into the rifle GLB, truck and helicopter cockpits with wheel and needles separate, tires), then the rest of the table by rank. A look at a stripped tree in a reserve with the new snag. To add a prop: a builder in `tools/blender/props/shapes.py` (parts in game coordinates through `kit.blob`, `kit.tube`, `kit.rounded_box`, `kit.sheet`, paint through `kit.material`), an entry in `PROPS` with its triangle budget, then the steps above. Keep a Library argument out of functions that unit tests call (see Workarounds).

## Overlap

`src/presentation/camp_world.zig` and `src/presentation/mission.zig` are inside item-142's `src/presentation/` claim, so they are not in this item's claim. The edits there are small and independent (rule 13): each draw call tries the model first and keeps its old code as the fallback.
