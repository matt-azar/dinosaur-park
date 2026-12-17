# Wildlife in the standalone engine · item 92

Status: implemented for milestone 2

## Done

* The animal kernel keeps its existing movement, body dimensions, needs, aging and population handles. Each animal also has a saved species, identity, name, family, fertility, health and social record. The DIN1 wildlife section saves these fields and nests without copying pointers or struct padding.
* Founders enter a reserve fully grown. Hatchlings use the genome available when they hatch. Natural births use a normal mutation around the parent means. Species ecology follows `scripts/wildlife.gd` and the catalog.
* `wildlife.zig` has the park commands for naming, sterilization, airlifts and nest moves and sales. It also exposes status checks and callbacks for `operations.zig`, the storm-sensitive illness roll from `scripts/events.gd`, reserve releases and the reserve night clock.
* Ranger sterilization uses the configured 5% of an egg rounded to $50 with the treatment minimum. Moves use the configured $500 and enter the staff ledger. Stock and dinosaur releases share the reserve ceiling of 1,500 living animals and eggs.

* Reserve stocking matches Wildlife.stock_island's 15 groups of dinosaurs and four groups of goats and pigs. `stockIsland` takes optional goat/pig counts per herd and a list of mission cells to avoid. `fillIsland` can fill to a requested head count up to the ceiling.
* A one-second census forms bands, checks social and habitat comfort, and decides breeding from food, health, age, available area, kin, pack leadership and prey availability. Families keep both parents' permanent numbers across growth and row reuse. Opened exhibits send due clutches to the hatchery. Livestock have their own litters, limited by pressure on pasture.
* Herbivores use feeders according to coverage and share the land with goats and pigs. Pasture and leaves regrow on the season clock. Browsing stress can kill a tree and a returning sapling needs grass. The owner's forageable fruit is a separate resource. Tree condition is currently ecological only.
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

## Choices made

* The wildlife extension is omitted for rows with no wildlife state. The game owns its own data version and retains no script or scene dependency.
* Family links are permanent animal numbers. Ranger orders use generation-checked handles so a replacement animal cannot inherit an outstanding job.
* No change to Zig, native imports, the native RNG or production dependencies.

## Tests

Focused `zig test -fno-llvm` filters for `hatch.test`, `dino_test.test` and `wildlife office` passed. The first two used a clean copy of the checkout while adjacent modules were changing.

Focused `wildlife` filters exercise a checkpoint between laying and hatching, stock breeding across a checkpoint, and switching control in and out of a dinosaur and pig. Stock persistence and hunting checks also passed. A hungry Spinosaurus entered water, ate fish and saved its progress. The same check drew down and regrew a patch.

The flight check followed a hungry adult from departure, through a saved midair checkpoint, to a catch on dry ground. A brood and a stock litter survived reload. On a real generated island fence pressure lowered durability before breaking the panel. The repair graph revision changed only at the breach. The shared 130-animal opening passed the release and CLI census checks.

## Limits

The physical rows include airborne positions, feeding sites and family links. The animation and scenery work to show airborne poses, nests, scavenger birds and individual bare branches belongs to rendering. The simulation keeps those resources independently. Reserve history, island-scale balance and the stocking panel continue in item 83.
