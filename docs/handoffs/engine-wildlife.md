# Wildlife in the standalone engine · item 92

Status: implemented for milestone 2

## Done

* The animal kernel keeps its existing movement, body dimensions, needs, aging and population handles. Each animal also has a saved species, identity, name, family, fertility, health and social record. The DIN1 wildlife section saves these fields and nests without copying pointers or struct padding.
* Founders enter a reserve fully grown. Hatchlings use the genome available when they hatch. Natural births use a normal mutation around the parent means. Species ecology follows `scripts/wildlife.gd` and the catalog.
* `wildlife.zig` has the park commands for naming, sterilization, airlifts and nest moves and sales. It also exposes status checks and callbacks for `operations.zig`, the storm-sensitive illness roll from `scripts/events.gd`, reserve releases and the reserve night clock.
* Ranger sterilization uses the configured 5% of an egg rounded to $50 with the treatment minimum. Moves use the configured $500 and enter the staff ledger. Stock and dinosaur releases share the reserve ceiling of 1,500 living animals and eggs.

* Reserve stocking matches Wildlife.stock_island's 15 groups of dinosaurs and four groups of goats and pigs. `stockIsland` takes optional goat/pig counts per herd and a list of mission cells to avoid. `fillIsland` can fill to a requested head count up to the ceiling.
* A one-second census forms bands, checks social and habitat comfort, and decides breeding from food, health, age, available area, kin, pack leadership and prey availability. Families keep both parents' permanent numbers across growth and row reuse. Opened exhibits send due clutches to the hatchery. Livestock have their own litters, limited by pressure on pasture.
* Herbivores use feeders according to coverage and share the land with goats and pigs. Pasture and leaves regrow on the season clock. Browsing stress can kill a tree and a returning sapling needs grass. The owner's forageable fruit is a separate resource. The model viewer shows the wear and regrowth in the terrain, grass, trees and their shadows.
* Animal control shares the physical animal rows and ordinary movement. Controls include taking and releasing control, steering, drinking from fresh water, feeding and species-specific contact actions. Stock use their permanent numbers, dinosaurs use handles.
* Roving wild livestock can supply exhibits through ranger dispatch. A rescued dinosaur travels with its carrier and the home exhibit must be repaired before it can return.

* Dinosaurs use calls, herds, family bonds, pack hunts, threats, fleeing, nest raids, territorial fights and group defense. Goats and pigs follow their bands and mothers. Escaped animals trigger press, emergency dispatch and visitor injuries through the same park systems as other incidents.
* Spinosaurus and Deinosuchus follow map surveys to connected swimming pools. Shallow wades use head heights measured from the shipped GLBs. Deinosuchus can ambush prey on the bank. Aquatic species share fishing patches with bank-fishing Quetzalcoatlus. Each 8×8 patch holds 10 kg per water cell with a protected 4% breeding stock and logistic recovery. The simulation reports catches in grams.

* Quetzalcoatlus flies long trips with lift, glide and descent. Storms can send it astray. It can hunt away from an exhibit and carry the carcass home. Carcasses age and attract vultures when left alone. Fence challenges use the same durability and damage events as the repair crews.
* A reserve uses the full combined ceiling for livestock feeders. The reserve action and CLI use the same census as the window.

## Measured

The focused wildlife office check confirmed the $300 Edmontosaurus charge and checked a UTF-8 name, a rejected control character, ranger eligibility and reserve restrictions on a generated island.

A 128-cell island supported the shipping start of 94 dinosaurs and 36 goats and pigs. The same test filled the island to 1,500 and verified that another release failed. In an early paid-opening replay at seed 12345, both deaths in the first 86,400 ticks followed untreated illness after exactly 6,301 ticks. With rangers and exhibit gates, those two patients received care before the deadline.

A 256-cell reserve at seed 1002 started with 1,104 dinosaurs and 396 livestock. In 10,800 ticks through dusk and night it saw 170 hunts, 69 kills and 865.26 kg of fish caught across 23 patches. At dawn 1,094 dinosaurs and 336 livestock remained. No living dinosaur had hunger or thirst at 0.99 or higher at that point. The 4,081,595-byte checkpoint loaded, wrote back byte for byte and resumed. This was a targeted headless simulation with flight, before the final scavenging pass. See the reserve handoff for later measurements.

On a crowded island, a fixed scan order could leave the most recent arrivals with no route to a drink or meal for several minutes. Each tick now starts at a different point in the due list, in an order derived solely from the tick. The 16 route searches per group remain capped, and livestock reuse their route conversion buffer. A focused test repeatedly gave 48 thirsty animals 16 searches and verified that every animal received a route.

A second 256-cell reserve at seed 1002 reached day 21 with 957 dinosaurs, 39 livestock and 220 eggs. Replaying the next 10,800 ticks from that checkpoint originally lost 30 animals to hunger, 71 to thirst and 55 to old age. The revised order eliminated both hunger and thirst losses in that run, with the same 55 age deaths. The one-thread trials took 31.2 and 31.5 seconds respectively. This addresses access to food and water. It does not establish long-term species balance.

## Choices made

* The wildlife extension is omitted for rows with no wildlife state. The game owns its own data version and retains no script or scene dependency.
* Family links are permanent animal numbers. Ranger orders use generation-checked handles so a replacement animal cannot inherit an outstanding job.
* No change to Zig, native imports, the native RNG or production dependencies.

## Tests

Focused `zig test -fno-llvm` filters for `hatch.test`, `dino_test.test` and `wildlife office` passed. The first two used a clean copy of the checkout while adjacent modules were changing.

Focused `wildlife` filters exercise a checkpoint between laying and hatching, stock breeding across a checkpoint, and switching control in and out of a dinosaur and pig. Stock persistence and hunting checks also passed. A hungry Spinosaurus entered water, ate fish and saved its progress. The same check drew down and regrew a patch.

The flight check followed a hungry adult from departure, through a saved midair checkpoint, to a catch on dry ground. A brood and a stock litter survived reload. On a real generated island fence pressure lowered durability before breaking the panel. The repair graph revision changed only at the breach. The shared 130-animal opening passed the release and CLI census checks.

## Animal management and rendering

The Dinosaurs window links to nests even when no parents remain. Selecting a dinosaur opens the animal inspector. The upper right panel follows the shipping animal layout, with four status bars in a single row on short screens. It supports renaming, the current order or care required, parent links, clutch timing, exhibit feedback and the cause of a breeding delay. Sales expire after four seconds without a second click. Selecting a rendered clutch on the map opens that nest in the list. All actions use the same handles, prices and ledger entries as the simulation. Every feeder release records its building ID, including through checkpoint restore. Offspring and wild stock have no feeder.

The models use the existing renderer and skin palette. In a glide the airborne Quetzalcoatlus uses the original 10 m flight model. Each wing rotates at a shoulder, mixing the rotated wing with the body according to the second texture coordinates. The stroke increases at liftoff and landing and eases into a glide. Vultures circle and descend during the final ten seconds of the wait at an undisturbed carcass. Moby uses the Tyrannosaurus skeleton with his own pose history, 10.2 m head height, walking speed and pale tint.

Visual checks used a private viewer build with HUD output enabled for screenshots. The reference and captures are under `~/.cache/dinopark-agents/shots/four/standard/` and `~/.cache/dinopark-agents/shots/item-92/`. The park was played to tick 41,200 and the reserve to tick 50,000. The reserve had 220 dinosaurs, 50 livestock, eight nests and 23 eggs. Flight, carrion and the giant were staged temporarily in memory for the close views. The focused feeder check restored the source of a second release after reusing a stock slot. The wing check covers the shoulder pivot, span and upstroke and downstroke heights.

Fishing uses the animated jaw as a prop socket. The brief catch, surface rings and droplets follow simulation time, as do swimming wakes, drinking splashes and dust at sparring contacts. Running stays dust-free as in the shipping game. A rescued sleeper rides in the helicopter sling eight meters below the vehicle or disappears inside a ranger jeep. The animal and sling use the same interpolated position and yaw as the helicopter.

The private viewer caught a wild Quetzalcoatlus at tick 6,193 and rendered it three ticks later (`catch3.png`). The helicopter render (`sling1.png`) staged an airborne dispatch in memory over a paid park. These captures are alongside the inspector checks. The rig and procedural resident tests also passed.

### Grazing and recovery

The viewer follows `scripts/world/graze_marks.gd`. Once per game second, `viewer/wild_cover.zig` reads the shared pasture clock and computes one byte of missing grass per patch. The grass brush also invalidates the reading while paused. An R8 texture supplies the terrain and grass blades, with uploads only when the bytes change. Thin grass turns straw-colored before the dirt shows through. Paths, roads, tracks, stone and sand retain their own materials.

On the same interval, `models.browse` reads the trees using `wild_plants.damage`. The color and shadow passes discard the same clumps from the lower crown first. Stressed leaves yellow. The imported leaf sheets omit much of the trunk behind the foliage, so a dead tree uses a shared bare trunk and branches fitted to its original dimensions. The material pass needs the model pack. These visual changes never republish the terrain.

The daylight comparison under `~/.cache/dinopark-agents/shots/item-92/` uses a private fixture at seed 987, size 128, tick 3,600, camera `126,8.5,104,23,3.05,0.51`. It compares full vegetation (`browse3-leafy.png`), manually depleted plant records around cell (66, 52) (`browse3-eaten.png`) and the same scene after the normal grass brush at (51, 34), 31 by 42 cells (`browse3-reseed.png`). Replanting restored grass while leaving tree damage and shadows intact. The park paid $320 and reloaded with $249,680. All three saves passed the checkpoint check and all three views used 36 draws.

### Fallen trees

A fully strained tree becomes a bare snag. Four growing days later the tree leaves the collision map and the cell is available for other use. A seed of the same tree size waits at least twelve growing days. It returns with 30 percent of its leaves only when grass has recovered to 60 percent and the site is suitable and unoccupied. Replanting, clearing or building there by hand cancels the old record. Felling a dead tree awards timber without counting a second death.

The plant stage in the ecology section records a living tree, standing snag, ordinary seed or giant seed. `wild_trees.zig` puts the physical changes due in one second into a single map draft. Ordinary browsing and growth do not rebuild the terrain. `park wildlife FILE` reports tracked plants, standing snags, fallen trees awaiting return and cumulative losses.

The focused tree check covered manual removal, one batched fall, replanting, a reload, low grass, an owner occupying the cell and the return of a giant tree. A separate run starting from `browse3-eaten` advanced the normal clock and verified checkpoints at ticks 3,600, 39,600 and 172,600. Two snags fell, then both returned, taking the scenery count from 563 to 561 and back to 563.

### Original art conversion

`engine/data/wildlife.dpz` contains the neutral meshes and textures. Only the converted pack is needed for the viewer. It is loaded on first use through the same code as the interior pack. The SHA-256 of the checked file is `d4db1c0010b7928bdb8b5d7128d5e03b47c8521dc1ef01f8fc7d818257d4a3b4`.

To repeat the one-time conversion, make a fresh staging directory with a `wildlife/` subdirectory and use the existing art conversion helpers in `tools/engine-experiment/` from an imported copy of the source game.

1. For each of `pterosaur_flight` and `vulture`, read surface 0 of `assets/environment/NAME.res`. Use `model_catalog.gd`'s `_png` on the surface material's `albedo_tex` image to write `wildlife/NAME.png`.
2. Use `model_glb.gd`'s `add_surface` with the original mesh arrays including UV2, metallic factor 0, roughness 0.9, double-sided faces and URI `NAME.png`. Save to `wildlife/NAME.glb`.
3. From the staging directory, run `park pack "$PWD/wildlife.dp" "$PWD" wildlife/*`. The four original entries produced 741,871 bytes. Compress those bytes with zlib level 9. Prefix the stream with the uncompressed byte length as a four-byte little-endian unsigned integer. Store the result as `engine/data/wildlife.dpz`.

## Limits

The primitive renderer used without model assets shows grass changes but only fixed tree silhouettes. See [the reserve handoff](engine-reserve.md) for population history and long-run balance.

## Played animals

Both mission animals carry input through the fixed-step simulation. The pig uses the owner's barrier checks one axis at a time, takes up to two meters per second in water and returns to land without being removed by the herd. It can graze, scavenge goat or dinosaur remains, forage seasonal fruit and drink from fresh water. Feeding and drinking require standing still. Held movement now keeps steering the Tyrannosaurus beyond its first waypoint.

Ordinary land hunts include played livestock, even when a mission has only one pig. The rare-herd rule still protects the last breeding animals elsewhere. This is an intentional exception to the population threshold so that the 32 carnivores in A Day in the Reeds can pursue their intended prey. In water the pig replaces the hidden owner in the swimming pursuit. A focused check started with the actual mission herd on seed 8 and moved only the pig to a lake, saved during a swim, reloaded, and observed the Deinosuchus close to under eight meters and end the mission. As the generated terrain differs, this used cell 40,32 in place of the shipping test's 83,84.

The animal controls and skeleton share the six hunting cycles. The Tables Turn waits for jaw contact at 34 percent of a 1.12-second cycle. It checks the runner's current position, approach and clear ground at that point. The mission test saved after five ticks, resumed and caught the runner on tick six. A second trial turned away mid-bite and confirmed the miss consumed a full cycle.

## Injuries and interrupted flight

A hit can send the animal and nearby members of its species away from the source. When a herd member raises the alarm, grown defenders stand their ground and the young seek shelter behind them. A grown carnivore can turn toward an exposed owner. A burning campfire still protects the owner from an ordinary hunter. Starving hunters may close in and night packs can approach the perimeter. The existing animal movement code applies the stagger and limp and heals the leg over time. The live model uses the remaining flinch and hit direction for the same pose on screen and on a headless inspection. A sleeping animal can receive a longer sleep without a second wait.

A Quetzalcoatlus in flight retains its momentum. It dives with weak wingbeats while awake and tumbles with wings still after losing consciousness. The optional DIN1 impact records keep the velocity, elapsed descent, alarm and remaining flinch through a checkpoint. Descent runs at the simulation rate even when ordinary carcass work runs once per second. In Stray, the rescue countdown waits for touchdown.

The focused `impact` checks in `wild_impact.zig` cover herd flight, guards, fire, charging the owner, limb recovery, a dart in flight, a checkpoint during the drop, waking after landing and a fatal fall. The collar rescue check covers the six-second onset and two minutes for pickup.

## Returning to shore

A long Edmontosaurus in Red Ink got within 0.02 m of its last wading waypoint. Its next turn swung the tail into a fence and every subsequent attempt to leave the pond failed. The animal died of thirst at tick 4,103. The same fault affected a Triceratops in the exhibit.

As in `Dinosaur.turn_toward` and `WaterHabitat.step`, the body turns at up to 1.6 radians per second, then attempts a separate step from the heading it reached. Both sweeps respect the fence. This leaves space for a backwards step when the animal cannot turn all the way around.

The narrow pond in `behavior_test.zig` failed before the change. It now returns the animal to its own bank in 12 ticks. Replaying the same Red Ink plan through tick 7,200 ended in a win with all eight animals alive. A second check using the management controls' actual price increments also finished with all eight alive.
