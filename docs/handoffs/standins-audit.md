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

Batch 3 (third thread, Claude@cloud-standins3): six more models in `assets/standalone/camp/`, the cage repainted, and an in-game review of batch 2.

| Model | Triangles | Texture | Replaces |
|---|---|---|---|
| `rifle_sights` (merged into `rifle_iron.glb`) | 420 | 128 px | `gear_model.iron`: saddle and U-notch leaf at the rear, ramp, blade, brass bead and round hood at the front, on the same sight line (notch floor 28.5 mm, bead 34 mm). `glb.merge` appends it as a second primitive and records the counts in the rifle's `extras.park_parts`, so building it again replaces it. `gear_model.draw` draws the code sights only with the code rifle |
| `tire` | 1,580 | 512 px | the near `vehicle_wheels.mesh` (about 1,300). Chunky staggered lugs as real geometry, a cream steel wheel with vents, nuts and hubcap, unit radius about X like the code tire. `Library.wheelSet` uses it for near tires; far tires keep the code lathe |
| `cab_dash` | 920 | 512 px | `cockpit.draw`'s panel, padded top, speedometer housing and marks, plus a fuel gauge, radio, heater sliders, two vents, glovebox, key and the steering column. Dash-local, one model for both utility trucks |
| `cab_wheel` | 330 | 256 px | the code wheel: rim, three spokes (left, right, down), horn boss. Turns three times the tires' angle about its column |
| `gauge_needle` | 48 | 128 px | each needle (truck speedometer, the helicopter's airspeed and height) |
| `heli_cockpit` | 1,590 | 512 px | `cockpit.flight`'s brow, sills, bulkhead, floor, window frame, seats (cloth cushions, belts), panel, three dial housings and six switches. The attitude face stays code, drawn over the model's dark bowl |

`cockpit.drawModeled` and `cockpit.flightModeled` take the Library as `anytype` and fall back to `draw` and `flight`, which the unit tests keep calling. The cutaway pillars and headliner (owner at the wheel) stay code. The speedometer face sits 12 mm higher in both the model and the code, so more of its lower marks clear the padded top (the old-truck test keeps it 15 cm under the driver's eye). `data/camp.dpz` grew from 7.1 MB to 8.9 MB.

Feeder cage paint: `GREEN` (cage, walls, hatch post) from 0x37412f/0x46513c to 0x5f6d4b/0x72805c and the bars from 0x50564d to 0x767d70, as it read near black in shade.

Builder changes: `kit.lathe` (solids about game X), `kit.join` and `kit.finish`, a spec key `"game"` for props that model their own game mesh (the bake still comes from the detailed `build`), `"into"` for a part merged into another model (built only when named), and `rounded_box` with `radius=0` for plain boxes.

Batch 4 (fourth thread, Claude@cloud-standins4): nine more models in `assets/standalone/camp/`, same builder and fallback rule.

| Model | Triangles | Texture | Replaces |
|---|---|---|---|
| `fossil_tray_a`, `fossil_tray_b` | 520 each | 256 px | `room_displays` lab trays (box, tube and ellipsoid): a wooden tray with a bed of matrix, a paper tag, and a femur with chips and a brush (a) or three vertebrae and a rib (b). Every third tray from the second is a `b` |
| `incubator_egg` | 240 | 512 px | the hatchery egg ellipsoid: speckled cream shell, a little narrower at the top. The heat lamp and the indicator stay code |
| `hatchling` | 900 | 256 px | `room_displays.hatchling` (13 ellipsoids and tubes): a young sauropod with an olive blotched back, a cream belly, eyes and nostrils |
| `journal` | 220 | 256 px | the office journal boxes: lying open on a leather board, ruled pages with faded writing, a red ribbon. Modeled 3.4 cm to the top page and stretched in height with the pages written, as the code book grew |
| `tooth` | 300 | 256 px | the story clue (`walk.clues`, five tubes): one curved, keeled tooth following the same five lengths at the clue's size, with a stained root. The office tooth is the same model at a fifth, tipped back 0.49 rad on its stand (`room_displays.standing`) |
| `tooth_stand` | 120 | 128 px | the office plinth: dark wood, brass block and plate |
| `fence_pier` | 108 | 256 px | the concrete pier box under fence posts on slopes (`places.fences`): rain streaks, pits, a little moss low down. Modeled 38 cm square and 1 m tall, stretched from 20 cm under the bed to the top |
| `fence_pier_collar` | 360 | 256 px | the olive collar box: a painted steel sleeve with bolt heads, origin at the pier's top |

`Contents.drawWith(mesh, lib, key, origin)` takes the Library as `anytype` (null draws the code shapes, so `Contents.draw` and the interiors tests are unchanged). `places.pier` places the pier and collar through `Library.placeFixed` (new: a fixed instance that returns false when the model is missing) only when the context has it, so `places_test` still counts the code piers. `data/camp.dpz` grew from 8.9 MB to 10.0 MB.

Batch 5 (fifth thread, Claude@cloud-standins5, with two subagents): 21 more models in `assets/standalone/camp/` and the nest fix.

| Model | Triangles | Texture | Replaces |
|---|---|---|---|
| `bridge_post` | 120 | 128 px | the timber rail post box (`terrain.zig` `Span.timber`): tarred wood, bolt heads at both rails |
| `bridge_pile`, `bridge_brace` | 96, 60 | 128 px | the pile and sway brace tubes: round timber 1 m up +Y, stretched along it |
| `bridge_pile_weed` | 160 | 128 px | the weed tube at the water line: a ragged slime collar with clumps |
| `bridge_crossbeam` | 140 | 256 px | the cap beam box, with a bolt plate at each pile |
| `stair_tread`, `stair_riser` | 180, 24 | 256, 128 px | the footbridge stair boxes: two worn boards with nail heads, a riser board |
| `highway_post` | 160 | 128 px | the steel post box: a galvanized square tube with base plate, cap and bolts |
| `pier_cap`, `pier_column`, `pier_weed` | 150, 68, 220 | 256 px | the highway pier boxes: board-formed concrete, a wall with half-round ends, a weed band the same shape |
| `gull_body`, `gull_arm`, `gull_hand` | 200, 40, 40 | 256, 128 px | `seabirds.zig` code gull. Five pieces a bird through `lib.furnishing`, the arm and hand turned by the code's flap angles (`Wing`) |
| `fishery_fish` | 214 | 256 px | the `shoals.zig` code fish (still `.kind = .fish`, so swim, leap and darkening are unchanged) and the fish in a jaw (`wild_splash`: caught fish are listed and drawn by `heldFish` after the herd) |
| `minigun_mount`, `minigun_body`, `minigun_barrels` | 144, 284, 272 | 128, 256 px | `story_gun.zig` tubes: the mount turns to the heading, the body aims, the barrels aim and spin. Tracers and flash stay code |
| `monitor_vents` | 36 | 128 px | the office monitor's 11 vent boxes and power light (`workstation.hardware`) |
| `cab_frame_maintenance`, `cab_frame_old_truck` | 256 each | 512 px | `cockpit.frame`, the cutaway pillars and headliner, one model per truck's window figures |

Bridges: `terrain.BridgePart` names the modeled parts and their modeled sizes. `BridgeDraw` has a third mode `.place` that records each part's matrix (`terrain.bridgeParts`), and `Span.part` / `Span.rod` draw the code shape only when `modeled` is false. `Library.rebuild` loads all eleven parts or none (`bridgeModels`), places them as fixed models and sets `Mesh.bridge_models`, which `buildTile` passes to `bridge()`. The terrain cache keeps the flag (`Cache.bridge_models`), mixes it into each tile's key and rebuilds every tile when it changes. With the models the shadow proxies (`BridgeShadows`) skip the modeled parts, which cast their own. Deck, beam, rail and curb strips, the drain and the abutments stay code. `Library.groupOf(key)` (new) gives a model's render group to the fishery.

Nest (`camp/dino_nest`, a fal model): 112 vertices had zero normals, so the loader refused it (`glb.zig` `InvalidVertex`) and the code nest drew. `tools/environment/office_props.py` summed the normals of coincident vertices, which cancel on thin shells: it now keeps the vertex's own normal there. The shipped GLB was patched in place with face normals for those 112 (the fal source is not in the repository).

Not remade: the balloon burner (`environment/balloon.glb` already has a burner frame, only the code flame is drawn over it). The tunnel lining was remade in batch 6.

Batch 6 (sixth thread, Claude@cloud-standins6, one subagent for the boards and lamps): the dome tunnel lining (row 17), the last table row, as 16 models in `assets/standalone/camp/` built by `tools/blender/props/shapes_tunnel.py` and `shapes_tunnel_decor.py`.

| Model | Triangles | Texture | Replaces |
|---|---|---|---|
| `tunnel_wall` | 108 | 512 px | each side's wall panels: plaster, dark skirting, sage glazed tile dado, a green tile band, the brass strip, the timber band and the brass handrail on two brackets. Modeled on a 1.5 m run and fitted to each section |
| `tunnel_floor` | 12 | 512 px | the paving quads: sandstone flags in two staggered rows, worn paler down the middle |
| `tunnel_ceiling` | 36 | 256 px | the ceiling quads: plaster with two timber battens |
| `tunnel_cable` | 42 | 128 px | the iron cable tube, with clips |
| `tunnel_post`, `tunnel_beam` | 36, 12 | 256 px | each arch's posts (plinth, brass collar, iron strap) and its cross beam (iron plates, stretched to the span) |
| `tunnel_lintel` | 24 | 256 px | the striped board over each end |
| `tunnel_step` | 36 | 256 px | the hut stair's tread, riser and brass nosing (scaled to each rise). The stair's walls, rails and ceiling and the hut stay code |
| `tunnel_print_0` to `_3` | 52 each | 256 px | the four enamel prints (footprint, bone, eggs, fern), painted with PIL into the bake |
| `tunnel_sign_dome`, `tunnel_sign_exit` | 52 each | 512 px | the two direction boards |
| `tunnel_lantern`, `tunnel_light` | 188, 144 | 256 px | the wall lanterns and the ceiling lights. Their lamps stay code |

How it is fitted (`passage.zig`): each section model is an affine frame (`fitted`): its 1.5 m x runs from one station to the next, y up, z into the tunnel, so a wall is exact on bends and slopes. A frame that would be left-handed starts from the far end instead (the sections are symmetric along x). The floor and ceiling are parallelograms on the section's left edge, and on a bend (left and right edges differ by more than 4 cm) a second copy on the right edge covers the trapezoid; the code floor and ceiling stay under them in the joint color. Footprints stay code. Because the tunnel's lights and its dark interior light are set on the camera before `Library.begin`, the lining is walked twice with the pack: `passage.nearby` (lights only) before it, `passage.nearbyModels` (models and the remaining code) after it in `view.zig`. Without the pack `nearby` draws everything in code as before. `data/camp.dpz` grew from 12.0 MB to 13.4 MB.

Cabs for the other vehicles (same thread, Matt 2026-12-21 "Do this"): the security cart, medic buggy, ranger jeep and tour truck had a static wheel and dash baked into their shells (a lumpy generated wheel on the carts, a jumble in the jeep, the 0.3.1 safari builder's box and ring in the tour truck), none moving. `tools/environment/cab_cut.py` drops every shell triangle wholly inside a box around them (802, 482, 812 and 627 triangles; the GLBs are edited in place like `glass_cut.py`). `cockpit.cab(role)` now gives each of the six vehicles the truck dash's origin and a width scale (carts 0.82, jeep 1.1, tour 1.3), and `drawModeled` places `cab_dash`, `cab_wheel` (at 0.34 x width, turning with the steering) and the speedometer needle there. Only the two trucks keep the cutaway pillars and headliner. `Library.furnishedCab` follows `cockpit.cab`, so the cab also shows from outside near the camera. Without the model pack these four have no wheel (the code cab only draws for the trucks).

## Measured

Godot frontend, llvmpipe in a cloud container, the Medium showcase with the models placed by a temporary hook (not committed): every model loads, is textured and lit, and casts shadows on High and Low. Pictures: project files `agent-shots/2026-12-20-standins/` (Blender previews `blender-*.png`, in-game `in-game-*.png`, `fruit-close.png`). Not seen on a real GPU, and not yet seen in an actual survival camp or on a forage tree in play.

Batch 2, same setup with a temporary hook (not committed) placing props and a block of full litter: snag, frame, litter (High and Low), the campfire fix, and the Showcase feeder at 123, 1.1, 225 through a release (`"feeder": true`) with hatch, leaves, beacon, cage and folding walls. Pictures: project files `agent-shots/2026-12-20-standins-batch2/`. The snag was placed by the hook, not seen on a stripped tree in a reserve. Feeder cage paint reads close to black in shade.

Batch 2 review (this thread, Godot frontend, llvmpipe, High and Low, current Showcase): snag, construction frame and litter read well (litter on pavement and on a deck, tints right, sits on the surface). The frame's tarp is a loud royal blue. The feeder cage read near black (fixed above). Batch 3 in the same setup with a temporary hook (not committed) calling `cockpit.drawModeled` and `flightModeled` at a fake chassis and placing tires: dash, wheel turned by steering, speedometer needle, the helicopter panel with needles and the attitude face, tires at High and Low. Pictures: project files `agent-shots/2026-12-20-standins-batch3/` (the in-game tire is the first paint, before the rim's dirt was reduced). Not seen while actually driving or flying, nor the sights in a raised rifle in play.

Batch 4 (Godot frontend, llvmpipe, High, noon, Showcase): the nine models placed by the `DP_PROPS` hook (see Review hooks) all load, are textured and lit and cast shadows: trays, eggs, young, open journal, tooth on its stand, the clue tooth, pier and collar. In play in the reserve: the forage fruit on the trees, and the rifle raised in first person, where the batch 3 sights (rear notch, hooded front blade and bead) sit on the line of sight; the rifle itself reads near black in the shade of trees. On the Showcase the sloped-fence piers are along the lake fence at x 184, z 248 to 262 (seen only from the bridge beside it). In the shots `pier_a/b` from there it was not possible to tell the piers apart from the bridge. Pictures: project files `agent-shots/2026-12-21-standins-batch4/`.

Batch 5 (Godot frontend, llvmpipe, High, noon, Showcase): the lake footbridge (cells 93-94, 123-133) and the footbridge over the road (107-109, 37-44) with the modeled posts, piles and stairs in place and the code strips meeting them. Pictures: project files `agent-shots/2026-12-21-standins-batch5/` (`in-game-bridges.jpg`, `blender-previews.jpg`). The Showcase has no highway bridge, so the highway post and pier parts were seen only in Blender. The gull, fish, minigun, monitor strip and cab frames were seen only in Blender. The nest was not looked at in game after the fix.

Batch 6 (Godot frontend, llvmpipe, Medium, noon, Showcase dome entrance at cell 127, 78): walked through the tunnel in first person with a temporary hook (not committed) that put the owner on the way at set distances. Every lining model loads and is lit by the tunnel's lamps; the walls meet at the bends; the bend's floor is covered after the second-copy fix. Pictures: project files `agent-shots/2026-12-21-standins-batch6/` (`tunnel-before-after.jpg`, `tunnel-corridor.jpg`, `tunnel-lantern.jpg`, `tunnel-bend.jpg`, Blender previews `blender-*.jpg` and `blender/`). A first plaster paint read as dark speckles under the tunnel's warm light and was toned down. Batch 5 checks attempted: driving (`DP_DRIVE` hook) found no free maintenance truck or old truck on the Showcase again, and `--office` with a playbot opened the map view instead of the desk, so the cab frames and the monitor strip are still unseen in play.

Cabs (Godot frontend, llvmpipe, Medium, noon, Showcase): a temporary `DP_DRIVE` hook (not committed) put the owner at the wheel of the first takeable vehicle of a role (`vehicle_manual.canTake`, `owner_ride.enter`; all four roles were free this time). Seen from the driver's seat, looking ahead and down, and turning: dash, wheel and speedometer in all four. The jeep's windshield is only 0.6 m ahead of the eye, so its dash sits close and the wheel is below the view looking ahead. Pictures: `cabs-driver-seat.jpg` (security, medic, ranger, tour) and `cabs-before-blender.jpg` (the baked shapes before the cut, from the same eyes in Blender).

## Choices made (unconfirmed by Matt)

- A mango-like fruit with a stalk and one leaf, two skins (red-orange and yellow-green). The leaf is a thin solid so a one-sided material shows it from below.
- The lit fire is a teepee of five sticks so the code flames rise through it.
- One pack model for both the full snare and the dropped pack (the code used two colors).
- Batch 2: the construction frame no longer has the pile tinted with the building's color (one model for every lot). Litter keeps the code palette as a tint, so a can's ends and a bottle's cap take the color too.
- Normal maps on every prop (`normalTexture`, Blender tangent space). The renderer's `normal_amount` is 0.85 for any GLB with one.

- Batch 3: an off-road lug tire on a cream steel wheel for every vehicle (the code tire was a road tire with spokes). A three-spoke truck wheel and a fuel gauge, radio and heater block that the code cab did not have. Brown cloth helicopter seats. The rifle's front sight has a round hood.

- Batch 4: an open journal with ruled, written pages (the code book showed a page on top), two fossil trays (femur, vertebrae and rib), a curved keeled tooth with a stained root for both the clue and the office (the code office tooth was straight), and a bolted steel sleeve for the pier's collar.

- Batch 5: tarred dark timber for the bridge parts, close to the code rails' colors. A square galvanized highway post. The pier wall has half-round ends (the code box was square). A trout-like fishery fish, also for the fish in a jaw (the code jaw fish was gray-teal). The gull's head and beak are drawn at every distance (the code dropped them past 65 m). Cab visors folded flat and no mirror, to keep the road in view. The monitor strip's beige is a guess, not sampled from the computer's texture.

- Batch 6: a 1990s station look for the tunnel: sage glazed tile dado under a dark green tile band, lime plaster above, sandstone flags, plaster ceiling with timber battens. Painted enamel motifs (a splayed three-toed footprint, a knobbed bone, a cream and a gold egg, a fern frond; a geodesic half dome on the dome sign). Lanterns with iron guard wires.

- Cabs: the utility trucks' dash (radio, heater, glovebox) narrowed for the carts rather than a molded cart dash. The carts' headlight globes show inside the cowl from the seat.

## Workarounds

- `mission.pole` now takes `modeled: bool` and the caller asks `cairn(models, at)`: passing the model library into `pole` made its unit test analyze `models.zig`, which does not compile against the web SDL stub in `zig build test`.

## Tests

    uv run --python 3.13 --with bpy==5.3.0 --with numpy --with pillow python tools/blender/props/props.py [names] [--out DIR] [--preview DIR]
    python3 data/models.py rebuild && python3 data/models.py rebuild --check
    zig build test
    tests/run_all.sh -q

Batch 2 (before its push): `zig build test` exit 0, `tests/run_all.sh -q` ENGINE PASS, `zig build godot` and the pictures above.

Batch 3 (before its push): `tests/run_all.sh -q` ENGINE PASS (1,318 Zig tests, including a new check that the needle model's frame matches the code needle), `python3 data/models.py rebuild --check`, `zig build godot`. To look at the cab and cockpit without driving, put the hook described in Measured back in `view.zig` beside the litter draw.

Batch 5 (before its push): `python3 data/models.py rebuild --check`, `tests/run_all.sh -q` (result in the item record), `zig build godot -Doptimize=Debug`, the Godot pictures above. A new check in `terrain.zig`'s bridge test: with models the paint pass adds no post vertices and `.place` records them.

Batch 4 (before its push): `python3 data/models.py rebuild --check`, `tests/run_all.sh -q` ENGINE PASS (8 min 50 s on 4 cores), `zig build godot`, the Godot pictures above.

## Left

- Look in game at what batch 5 never saw there: a highway bridge with piers over water (build one), the gulls overhead, fish in fished water and in a jaw, the minigun in The Chase (mount and body orientation and spin direction were worked out by hand), the monitor strip in the furnished office (it may sink in or stand proud), the cab frames with the owner at the wheel, the nest in a park.
- Every table row is now remade. Still code on purpose or for now: the hut and its stair walls, rails and ceiling (`passage.stairwell`), the tunnel footprints, bridge deck strips and abutments, the rescue sling, the hatchery heat lamp and indicator, and the rifle muzzle flash (one frame).
- Tunnel: not seen on a real GPU, nor on a tunnel with a sharp jog (the Showcase's has one bend). The stair-hut ceiling over the steps (code, 0x897762) reads mauve under the tunnel light.
- Cabs: the bus (driver and crew seat) still has the 0.3.1 builder's static wheel and gauges. A cart-specific dash if the truck dash looks wrong in a cart.
- Seen in play by batch 4: the forage fruit on reserve trees (walk mode). Not yet seen in play: the batch 4 props in their own rooms (the Showcase's rooms are empty), a utility truck's cab while driving (no Showcase maintenance truck was free to take in about a minute of play), the helicopter cockpit while flying (the Showcase has no helipad), the snag on a stripped reserve tree, the pier on a real sloped fence. Graphics review of batches 2-4 on a real GPU.
- To add a prop: a builder in `tools/blender/props/shapes.py` (parts in game coordinates through `kit.blob`, `kit.tube`, `kit.lathe`, `kit.rounded_box`, `kit.sheet`, paint through `kit.material`), an entry in `PROPS` with its triangle budget (and `"game"` if it models its own game mesh), then the steps above. Keep a Library argument out of functions that unit tests call (see Workarounds; `anytype` works).

## Review hooks

Batch 4 used two temporary hooks in `view.zig` beside the litter draw (not committed). `DP_PROPS=1` draws `Contents.drawWith` for the office (with the tooth), lab (four trays) and hatchery (four eggs, three young), the clue tooth and a pier near 287, 147 on the Showcase, for `--shots` views such as `{"name":"desk","camera":[287.0,4.0,147.0,1.2,0.8,0.6]}`. `DP_DRIVE=m` (or `h`, `r`) teleports the walking owner beside the first takeable vehicle of that role and calls `owner_ride.enter`; start walking with a playbot (`key Tab`, `lclick 640 360`). `tools/godot.sh --quick` builds the host in Debug in seconds instead of about 5 minutes. In the reserve, `key V` before `key 1` and `rmb+` raises the rifle in first person. The Showcase's rooms are empty (no fossils, eggs or story), which is why the props were placed by hand.

Batch 6 used `DP_DECK=1` (not committed), beside the first `passage.nearby` call in `view.zig`: once the owner is on foot it puts him at the first dome entrance's way (`owner.enterDeck`), then every 10 s sets his `x`, `y`, `z`, `yaw` and `deck_dist` from `way.sample` at the next of 1.0, 2.6 ... 14.0 m. Playbot: `wait 25`, `key Tab`, `lclick 640 360`, `key V`, `move 0 -22`, then a `shot` every 10 s. A second env var skipping `nearbyModels` and passing `models = false` gave the code-only pictures.

## Overlap

`src/presentation/camp_world.zig` and `src/presentation/mission.zig` are inside item-142's `src/presentation/` claim, so they are not in this item's claim. The edits there are small and independent (rule 13): each draw call tries the model first and keeps its old code as the fallback.

Batch 6 edits `src/presentation/passage.zig` and one call in `view.zig` under the same rule.

Batch 5 edits `src/presentation/terrain.zig`, `models.zig`, `rendering/mesh.zig`, `seabirds.zig`, `shoals.zig`, `wild_splash.zig`, `residents.zig`, `story_gun.zig`, `cockpit.zig`, `walk.zig`, `src/ui/office/workstation.zig` and two call sites in `view.zig` under the same rule.

Batch 4 edits `src/presentation/room_displays.zig`, `walk.zig`, `places.zig` and `models.zig` (`placeFixed`) under the same rule.

Batch 3 also edits `src/presentation/cockpit.zig`, `gear_model.zig`, `models.zig` (`wheelSet`), `residents.zig` and `survival_vehicles.zig` (the two cab and cockpit calls) under the same rule: each tries the model and keeps the code as the fallback.
