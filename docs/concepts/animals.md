# Animals

How dinosaurs, goats and pigs behave, and how the player plays as one. Rules live in [src/game/dinosaurs](../../src/game/dinosaurs), [src/game/wildlife](../../src/game/wildlife) and [src/game/player](../../src/game/player), senses and movement in [src/kernels](../../src/kernels). Models and jaws are in [models](../models.md).

These neighboring notes are still open. They own their figures and current reserve balance:

- [Hunting styles](../handoffs/hunting-styles.md): how each carnivore stalks
- [Keep away](../handoffs/keep-away.md): herbivores and calm carnivores
- [Needs drive](../handoffs/needs-drive.md): when an animal seeks food or water
- [Deinosuchus](../handoffs/deinosuchus-play.md): sinking, lunge, grip and fishing
- [Smooth turning](../handoffs/smooth-turning.md): how dinosaurs turn

## Rules that hold everywhere

- One mechanic serves the AI and the played animal, in parks, reserves and missions. The played animal's keys start the same strike, rest, meal or birth.
- A played row (`DF_CONTROLLED`, `SF_CONTROLLED`) skips the AI's routine.
- Player commands search saved rows, not the spatial index. The index is rebuilt at another moment after a load, so a command that used it could differ. The index can also be a tick old, so check each entry against its row (`strike.fresh`).
- New state goes into an optional save section, so older saves open. The owner's sections follow each other as `ANML`, `GRIP` and `CALL` ([owner.zig](../../src/game/player/owner.zig)). The herd has `has_spent`, `has_crop` and `has_breath` ([dinos.zig](../../src/game/dinosaurs/dinos.zig)). `Manual.action` is saved by index, so add new actions at the end.
- Check a behavior change with the same seed on one thread, on four threads and with a save and reload halfway. All three must end in the same bytes.

## Senses

Item-216 and item-224. [senses.zig](../../src/kernels/senses.zig) (`park.senses`) is the one set of senses. `exposure` says how clearly an animal notices a hunter: from 0.75 (`uneasy`) it lifts its head and looks, at 1 it is alarmed. Sight is weaker behind and blocked by hills and trees. Scent carries only downwind. Sound grows with speed and girth.

`Keen` holds a species' sight, nose and ears beside an ordinary animal's. Sharper ears or a sharper nose only warn earlier. The animal still runs from what an ordinary one would run from, or from what it sees. Figures are in `ecology.Profile.keen` for dinosaurs and in `nature` in [animals.zig](../../src/kernels/animals.zig) for goats and pigs.

| Species | Best sense | Alarmed |
| --- | --- | --- |
| Thescelosaurus | ears, sight | runs, each its own way |
| Goats | ears, sight | bolt each its own way |
| Edmontosaurus | ears | the herd runs one way and calls, mates up to 60 m off look up |
| Triceratops | nose | a guard rouses the others within 28 m, the young get behind them |
| Stegosaurus, Ankylosaurus | nose | the same, and they stand tail first within 18 m of a carnivore |
| Brachiosaurus | sight | healthy adults carry on and call, others within 40 m look up |
| Pigs | nose | bolt together, big ones may stand |

- `stalking.shows` says how much of a creeping hunter shows (low, still, among trees). Dinosaurs and livestock both use it, for the AI's stalkers and the player's.
- The player stalks with **C** as any hunter that stalks (`stalking.prowls`, item-243). A sprint ends it on the same step. Prey that makes out a stalker runs instead of walking off. Each species' stalk is drawn by `motion.prowl`, shared with the AI. See the [handoff](../handoffs/stalk-mode.md).
- An animal that badly needs water or food goes on past a mere hint. Without this, whole Edmontosaurus herds kept running and twice as many died of thirst.
- **Need against danger** ([risk.zig](../../src/game/dinosaurs/risk.zig), item-255). `care` falls from 1 to 0 between 0.5 and 0.9 thirst and says how much danger still counts. Everything that weighs a carnivore against a need uses it: which bank it picks, how near it lets one come, and whether it leaves its herd or nest. Put no other thirst threshold beside it.
- **Memory** ([memory.zig](../../src/game/dinosaurs/memory.zig), item-255). Each band keeps the places where it was attacked, by a hunter or by the player's weapons, drank in peace or killed, in `ecology.places`. Write to it only from serial code. A new way to hurt, drink or kill should call `note`, `attackedDino` or `drankAt`.
- Goats pay for scattering with more deaths. `nature.bunch` is the knob if they become scarce.
- There is no on-screen notice when something hunts the player and no stealth on foot in parks (Matt).

## Attacks and defense

Item-167. Every animal has an attack, herbivores included (Matt, 2026-12-20). [strike.zig](../../src/game/dinosaurs/strike.zig) runs it for the player and the AI. Carnivores bite, Brachiosaurus, Edmontosaurus and Thescelosaurus kick, Triceratops gores, Stegosaurus and Ankylosaurus swing the tail beside and behind, goats rear and pigs use their tusks (`ecology.Weapon`). The blow lands 34% into the move. The rig takes its move and timing from the simulation, so both show contact on the same tick. A herbivore's blow is never predation.

**Bites do the damage** ([bite.zig](../../src/game/dinosaurs/bite.zig), item-241, Matt 2026-12-22). A hunter runs until its jaws reach the nearest part of the body, snaps, and the whole wound lands as the jaws close. A miss costs the prey nothing. The rig aims at the same point. Figures and choices are in the [handoff](../handoffs/bites.md).

**Size decides what a blow does** ([heft.zig](../../src/game/dinosaurs/heft.zig), item-266, Matt 2026-12-23). Past eight times the weight, a bite does less by the cube root of the difference, so a Deinonychus bite counts about half on a grown Edmontosaurus. A kick, horn or tail does more the same way, and throws the small one off for 1.5 s. A hatchling's weight counts only as it grows. Figures and tests: [size matters](../handoffs/size-matters.md).

**Deinonychus rides larger prey** ([riding.zig](../../src/game/dinosaurs/riding.zig), item-281, Matt 2026-12-24). In every mode it leaps onto prey heavier than itself, holds on and bites from its back, where horns, hooves and tail can't reach it. After 4 to 7 s it jumps off if the prey can still run: health 30% or more, not out of stamina, not too sleepy, awake. Otherwise it stays on until the prey dies or recovers. Ridden prey runs and bucks instead of sprinting. Bucking uses its stamina, and holding on uses a third of the hunter's in 4 s, so a hunter needs half its stamina to leap. That is why one alone still can't kill a grown Edmontosaurus. A long back has room for two. A grown Brachiosaurus is too tall. A blow from another giant drives a rider off. Played, attack leaps on and attack again jumps off, and a played animal throws its rider off by striking. Figures and tests: [riding prey](../handoffs/riding-prey.md).

**Wounds last** ([wounds.zig](../../src/game/dinosaurs/wounds.zig), item-254, Matt 2026-12-23). `Dino.health` still falls with hunger, thirst and illness and comes back in 240 s. Every blow and shot also adds to `Plan.wound`, and health can't rise past what the wound leaves. A mortal wound closes in about four days, faster lying down, at half speed when hungry and not at all when starving or sick. A natural blow that takes 6% or more of an animal's health lames it three times in ten, five in ten from a tail. A duel between rivals of one kind leaves only a quarter of its harm as a wound. A wound leaves a trail of blood for 4 minutes. A ranger's visit closes half of the wound and the limp. The AI and the played animal share this, except that a mission's played animal mends in minutes. So do goats and pigs, which a ranger treats only when asked (item-272).

**Hunters think ahead** ([chase.zig](../../src/game/dinosaurs/chase.zig), item-264, Matt 2026-12-23). Over open ground a hunter runs to where moving prey will be, not to where it is. It gives up after about 8 s of falling behind and 16 s of not gaining, and runs on past 32 s while it is about to catch up. One that gave up with breath left hunts again sooner. Figures are in [the handoff](../handoffs/hunters-ahead.md). The player on foot is chased by the same code, and swimmers lead their target too ([handoff](../handoffs/player-chase.md), item-273).

**Herbivores fight back** ([herd.zig](../../src/game/dinosaurs/herd.zig)). One grown past 0.6 and at least 1 t charges a carnivore that is under 1 t and at most a quarter of its mass, within 8 to 12 m if it hunts the animal or its kind. One that only passes is charged from 5 to 7 m, and only in two of three one-minute spells (item-246). It needs 40% health and 20 s since its last defense. A charge never replaces flight from a bigger hunter. Matt accepted that this upsets the balance for now. The small carnivore leaps aside at the last moment and runs (`dodge`), unless it is asleep, down or cornered. From behind it hears the charge only as it arrives.

**Hunters hold ground** in a reserve ([territory.zig](../../src/game/dinosaurs/territory.zig)). A band's ground reaches 1.5 times its `Profile.territory` from its middle. A grown hunter runs at the nearest grown rival of its kind there (`rivalry.driveOff`). The rival gives way before it is caught, and its band looks for other ground (`herd.yield`). Where two bands overlap the bigger one stays, then the older. A band with a clutch stays by it. Two grown males still fight. A female does not lay while such a rival is near her (`contested`), so a crowded island raises fewer hunters.

**Large carnivores eat and scare smaller ones** ([outsized.zig](../../src/game/dinosaurs/outsized.zig), item-247, Matt 2026-12-22). One of another kind up to 55% of the hunter's mass is prey to it from 75% hunger (85% for the heaviest), and keeps away from it, less far the more easily it outruns it. The hunter leaves alone one that is faster unless it is near, asleep or hurt. The same rule holds in exhibits. See the [handoff](../handoffs/carnivore-prey.md).

**The youngest prey comes first** (`hunting_select.tender`, item-258, Matt 2026-12-23). To a hunter, a hatchling of any herbivore, goat or pig counts as 0.35 of its real distance, rising to 0.6 at 70% grown. In a park, livestock still comes before dinosaurs. A hatchling has 16% of a grown one's health (`dino_damage.vigor`), so every carnivore can take a stray one of a big or armored kind, though a lone Deinonychus takes a baby Brachiosaurus only when starving. Horned and armored adults within 24 m still put small hunters off.

**Flyers choose safe food** ([safe_prey.zig](../../src/game/dinosaurs/safe_prey.zig), item-262). A Quetzalcoatlus weighs what a meal could cost it: the prey hitting back, a herd that would charge for it, a bigger carnivore awake within 40 m, and attacks its band remembers there. Above 15% of its health it passes the meal up, less strictly from 60% hunger (`animals.care`). In a reserve it sees food from 320 m, goes 2.5 times as far for it as a walker and flies to it, landing 12 m short of living prey (`wild_flight.swoop`). Charged by a plant eater on the ground it takes wing and drinks or eats elsewhere next (`wild_flight.charged`).

**Flyers nest on crags** ([nest_site.zig](../../src/game/dinosaurs/nest_site.zig), `scout`). When her eggs are due, a female flies to steep, high, open ground within 240 m, away from rivals and bigger carnivores and in reach of the father and of fresh water, and lays there. Where nothing is clearly better, as in a flat exhibit, she lays where she is. For any raider on foot a nest on steep ground counts as up to three times as far away (`climb`).

**Flight** (`herd.fleeFrom`, item-249). A fleeing animal picks the farthest open ground it can run straight to, more or less away from the danger, and runs there in one line. It turns aside at water or a fence instead of rounding it into the hunter's jaws, and runs on while a hunter runs after it within 40 m (`pursuer`). Prey up to a quarter of the hunter's mass, goats and pigs included, jinks aside as the jaws come (`sidestep`, `sidestepStock`), unless it is asleep, dozing or winded. In `animals.walkStep` a running animal that misses a point of its way carries on to the next.

**Refuges** (item-249). Goats and pigs last because there is ground where big hunters can't follow them. A bolting goat bears toward the steepest way ahead of it and a bolting pig toward trees (`animals.takeCover`), never back at the hunter. Their herds also graze and sleep there while they are not hungry (`stock_day.fresh`). By half hungry they leave for food, or goats starve on bare crags. A big dinosaur runs slower among trees and on slopes, up to 70% slower (`animals.footing`). Choosing prey, it counts what stands there as three times as far away (`animals.trouble`) until it is 85% hungry. Deinonychus follows anywhere, though even it is up to 30% slower on a crag. A hungry hunter smells its way to prey up to 150 m off. It used to be the whole island. The dinosaur the player plays keeps its full speed on any ground until Matt decides.

**Parents defend nests** ([brood.zig](../../src/game/dinosaurs/brood.zig)). A grown parent tending its nest rushes a carnivore of another species within 12 m of the clutch, up to 2.5 times its own mass. It only faces a bigger one.

**An animal the player strikes** fights back if it has 40% health, is not swimming and has at least half the attacker's mass. Otherwise it runs. Against a played goat or pig, mass does not count (`strike.answer`).

**Played blows** reach any other animal except a flyer in the air, within 1.75 times the jaws' reach plus 1 m and within 75 degrees of the aim (`strike.vicinity`, `strike.arc`). `strike.marked` names the target for the ring, and the blow uses the same aim. Never aim them separately.

**The health bar** ([attack_bar.zig](../../src/presentation/attack_bar.zig)) sits at the top center. While an animal is played it shows only that animal's own fights, otherwise the selected animal's (Matt, 2026-12-20). A dinosaur hit by the owner also gets one (Matt, 2026-12-21). It only reads the simulation. A loss of health counts as a hit only when it is faster than hunger, thirst and illness can cause.

## Rest and stamina

Items 215, 225, 230 and 271. [rest.zig](../../src/game/dinosaurs/rest.zig) holds two figures that never change each other (Matt, 2026-12-22).

- **Rest** (`Plan.fatigue`) is the need for sleep. At 85% tired an animal cannot run or take off and looks for its bed. Fear and fights carry an AI animal at a run until it is fully spent, or tired herds are run down far too easily. Fully spent, it lies down where it stands.
- **Stamina** (`Plan.spent`) is short effort. A sprint lasts 12.5 s from full. At zero an animal still runs but cannot sprint or take off until 30% is back. Standing refills it in 30 s, walking in 60 s, running in 2 minutes.
- **Sprint** is 1.4 times the run (`animals.SPRINT`). The player holds Shift. The AI sprints when fleeing for its life and in the final chase of an animal. A goat sprints at 1.7 times its run and a pig at 2.4 (`animals.nature`), which makes 8.5 and 10.3 m/s.
- A played animal tires at a third of the normal rate, the AI's at three quarters. B sleeps from 25% tired, and time then runs at 4x. Moving wakes it unless it is still over 85% tired. A wound always does.
- Goats and pigs follow the same two figures, with the shared rates in [breath.zig](../../src/kernels/breath.zig) and [tiredness.zig](../../src/kernels/tiredness.zig) (item-271). They lie down among their herd ([stock_rest.zig](../../src/game/wildlife/stock_rest.zig)) once 85% tired, or at midday from 50%, and then sleep until rested. They put off a sleep only from 90% hunger, not 70%, because they graze for much of the day. The card and the played animal's plate show their rest.
- A mission's animal needs no sleep, and a mission's flyer flaps without using stamina. Ridge Lift has its own limit.

A 30-day test when rest first landed (256-cell reserves, 6 seeds, cloud, `d4b08847` against that change) left 31% fewer dinosaurs, Triceratops 43% fewer. Doubling the stamina drain cost another 14%. Single species swing widely between seeds.

## Grazing

Item-228. A grazer must keep moving (Matt, 2026-12-22). One spot gives 4 seconds of eating to a dinosaur and 8 to a goat or pig ([cropping.zig](../../src/game/wildlife/cropping.zig)). Then it steps on, 1.5 m plus its girth for a dinosaur and 1.5 m for livestock. Left alone for 10 s a spot starts to come back, so an AI animal in a tiny pen can still feed. A played animal always has to move. Leaves, feeders and carcasses are not limited, and `animals.Pasture` still decides how much food the land holds.

Item-252. **Grass grows only in the rainy season** (Matt, 2026-12-23: "Go back to the old rule of grass growing back every 12 days but make only rainy season days count"). A patch takes 12 rainy days from bare to full at an even pace, which is one whole rainy season. Ground eaten bare in the dry season stays bare until the rains. A day is a calendar day, in a reserve with its night. `Pasture.rain` counts them. Leaves, trees, fruit and fish keep the seasonal clock (`Pasture.clock`) and recover all year.

**What goats and hogs weigh** (Matt, 2026-12-24: "All pigs should be considered feral hogs"). Every pig is a feral hog, and player text says so. A grown boar weighs 91 kg and a sow 80, the averages of adults [weighed at the Savannah River Site](https://www.osti.gov/servlets/purl/1776687) from 1968 to 2020. A goat weighs 60. Young ones weigh by the cube of their drawn size, about 8 kg for a newborn piglet. Carnivores eat three quarters of it. `dino_damage.stockMass` and `stockMeat` are the only source, and `Population.init` gives older saves today's figures. Before, a hog counted as 180 kg to a hunter's jaws and as 90 when it drank.

**Appetites** (item-252, Matt, 2026-12-23: "Make grass and appetites more realistic"). A goat eats 5.3 kg and a pig 8 kg of fresh grass a day (`population.zig`), 2.5 to 3% of its weight as dry grass. Goats and sheep eat [2 to 4%](https://uaex.uada.edu/farm-ranch/animals-forages/sheep-goats/nutrition.aspx). Before, they ate 45 and 66 kg. The dinosaurs' daily food stays as it was: 130 kg fresh for Edmontosaurus, 190 for Triceratops, 500 for Brachiosaurus. That is in line with [published estimates](https://pmc.ncbi.nlm.nih.gov/articles/PMC2600911) for a metabolism between a reptile's and a mammal's. A save made earlier takes on the new appetites when it loads.

Item-249. Woodland feeds its animals too. Grass under trees grows back faster, three times as fast where a quarter of the cells have trees (`Pasture.undergrowth`). Once the grass is poor a goat strips the leaves of a tree beside it and a pig roots for the fruit under one (`wild_plants.fodder`). Both come out of the same store that dinosaurs and the player use, so a tree can be stripped bare. Goats last 3 days between drinks and pigs 2. Big grazers leave grass on crags to goats unless they are starving.

**Leaves in a drought** (Matt, 2026-12-23: "yes" to letting Triceratops strip leaves when the grass is gone). Triceratops lives on grass. Once no more than one spot in ten within about 20 m is worth a bite (`wild_plants.grazedOff`), it finds no pasture farther off and no feeder has food for it, it strips the ordinary trees and saplings nearby, from the same leaves as every other browser, so it can thin and kill them. It goes back to grass when there is some. The other herbivores browse all year (`ecology.Profile.browse`). A played Triceratops follows the same rule. Low plants stay decoration.

Young goats and pigs may graze up to 3.5 m from their mother. With less, following her pulls them back onto the cropped spot.

## Meals, drinks and carcasses

Item-245. A drink or a meal lasts long enough to be a risk (Matt, 2026-12-22: "An herbivore should have to take more of a risk to drink"). [needs.zig](../../src/game/dinosaurs/needs.zig) holds the seconds from empty to full, in every mode and for the AI and the player alike: 45 for a drink, 40 for grass or leaves, 12 at a feeder, 50 for a goat or pig and 31 for a dinosaur's carcass. Goats and pigs graze for 120. A typical drink starts a third empty and so takes about 14 s. A played animal drinks on after one press until it is full or walks off.

A goat or pig's carcass spoils after half a day. A dinosaur's lasts three quarters of a day in a park and one to two days in a reserve, longer for a heavier animal ([animal_carrion.zig](../../src/game/dinosaurs/animal_carrion.zig)). Half that time in a reserve left half as many herbivores after 30 days. Company does not slow that (Matt, 2026-12-22: "so carnivores are forced to hunt more often"). Birds still strip a carcass left alone. A played hunter that inspects old meat reads "Meat, soon spoiled".

At one tree an animal feeds for 16 s before it chooses again. With 8 s, Brachiosaurus went hungry and bred less.

## Habitat and water

Item-220. [niche.zig](../../src/game/wildlife/niche.zig) is the only table of what ground each species wants: tree cover, water, level or high ground, giant trees. `suit` reads the map as it is and stores nothing, so it works on every island and follows felled forests and new ponds. It steers home grounds, walks, pasture, beds, the way out from a carnivore and where a new reserve's herds start. It is a preference. Hunger, thirst, danger and the herd come first.

Item-234. In a new reserve Deinosuchus and Spinosaurus start beside a pool of at least 48 cells, and every other herd within about 100 m of walking from fresh water ([wild_seed.zig](../../src/game/wildlife/wild_seed.zig)). A swimmer keeps to water it can reach before it needs a drink ([wild_water.zig](../../src/game/wildlife/wild_water.zig)). Each cell of a lake leads to its nearest bank ([fishery.zig](../../src/game/wildlife/fishery.zig)). Parks keep their own choices and random draws. On 16 Huge islands over 9 days (cloud, before is `b94257a7`) this took swimmers' thirst deaths from 18 to 0.

Item-248. How many fish a pond holds follows from how much water is in it: 2.5 kg for each meter of depth in a cell, up to 10 kg at 4 m (`capacity` in [fishery.zig](../../src/game/wildlife/fishery.zig)). Until then every water cell held 10 kg, even one a few centimeters deep, so a small pond fed carnivores forever (Matt, 2026-12-22: "make fish run out faster in ponds"). A drought that draws a lake down leaves fewer fish. A stock still regrows by up to 35% a day, so an overfished pond recovers in a week or two once it is left alone. Fishers pass over water that holds hardly any (`prospect`). The rule is the same in parks, where a small pool no longer feeds a swimmer by itself.

**Herds follow the seasons** in a reserve ([trek.zig](../../src/game/dinosaurs/trek.zig)). A herd whose ground has no grass left, or no water that will last, walks together to a better place and returns when its home has recovered. Hunters left without prey wait at lakes that last. See the [handoff](../handoffs/seasonal-herds.md). Goats and pigs do the same, go exploring as a herd and take turns at a crowded bank, by the same code ([stock_trek.zig](../../src/game/wildlife/stock_trek.zig), item-274, [handoff](../handoffs/livestock-roam.md)). None of them scouts alone, and a hungry herd stays and eats.

## Illness

Item-249. In a reserve illness spreads ([contagion.zig](../../src/game/wildlife/contagion.zig)). A sick dinosaur, goat or pig gives it to others of its kind within 15 m. It lasts two days, three in ten die, and the rest can't catch it for 20 days. A healthy animal falls ill by itself about once in 1,000 days, and a sick neighbor infects it at a rate of one in two a day. So it sweeps through crowded herds and burns out in thin ones, with no count or cap anywhere. A sick dinosaur moves at 60% speed. The inspector says "Sick" for all of them, and the reserve window counts the dead under "illness or other causes". The played animal never falls ill. Parks keep their own illness, which a ranger treats, and missions have none.

## Nests and eggs

Item-222. Pigs raid nests, played or not (Matt, 2026-12-21). Matt's condition was that eaten eggs must not wipe species out. Until item-249 a hidden rule saw to that by sparing any species with fewer than ten animals. Now the herd does.

- A herd stays round its clutch until the eggs hatch (`territory.refresh`). The mother feeds within 14 m of it and returns when no other of her band is there (`brood.tend`, `brood.clutch`). Any grown one of the band nearby keeps raiders off and strikes one that comes (`brood.keeps`). An unwatched nest of any species can be raided.
- Dinosaurs lay mostly around the start of the rains, in every mode, and as often in a year as they would without a season ([nesting.zig](../../src/game/dinosaurs/nesting.zig), item-261, [handoff](../handoffs/nesting-season.md)).
- A rested female with no male near walks to one up to 200 m away, and in a reserve a male of another herd will do (`Routine.seekMate`, `breeding.sire`). Small bands join others of their kind from 250 m (`bands.join`).
- A reserve pig raids when half grown, with hunger over 0.5, a nest within 12 m and no grown parent watching (`brood.guarded`). One raid is usually one egg. AI animals never raid in parks.
- A played pig, Deinonychus, Quetzalcoatlus or Allosaurus can eat eggs at any age with the eat key (`herd.eatsEggs`). A dinosaur never eats its own species' eggs. A parent beside the nest strikes the thief.

Eggs were not the cause of extinctions. Over 40 days on eight islands (cloud, dev `3bc88239`) 13 species were lost with no egg ever eaten, 13 with dinosaurs raiding and 7 with pigs raiding too. Those differences are noise.

## Turning

Item-229. Goats and pigs turn with inertia like dinosaurs (Matt, 2026-12-22). `Animals.turnStock` is the only way to turn one. Its turn rate is not saved: `stockTurned` works it out from the last two headings as the tick begins. Turn a goat or pig only after that point, or a reload differs.

A ranger's truck and the catch must agree on who is within reach. Both use `vehicle_route.serves`, which also refuses a catch through a fence.

## Playing as an animal

Item-165. Any awake dinosaur, goat or pig can be played in parks and reserves (Matt, 2026-12-19). [played_animal.zig](../../src/game/player/played_animal.zig) owns the role, and the missions call the same code. The owner leaves the map meanwhile.

- Play in the inspector, or the walk key with an animal selected, takes it over. The walk key also leaves it. It starts at a run (Matt, 2026-12-20).
- An animal that dies, is darted, sold or carried off hands the player back. Steering errors must never stop the frontend.
- A played animal runs 1.15 times as fast as the AI's (`PLAYED_RUN`) and aims 10 m ahead, 30 m at a sprint, so braking for the aim point never caps its speed.
- It stops and turns at its own pace before it lowers its head to drink or eat (Matt, 2026-12-21).

**Keys** (item-227). The Animal page in Controls ([controls_table.zig](../../src/ui/management/controls_table.zig)) and the hint cards ([key_hints.zig](../../src/ui/hud/key_hints.zig)) use the player's bindings. A test checks that every key on a card is on the page. K held shows the card again. Left click is the first attack key, G the second (Matt, 2026-12-20).

**Inspecting** (item-217). E tells what the animal itself would know: kin, herd, prey, threats and visible condition. Never show a figure, a price or a name the park gave (Matt, 2026-12-21). [played_sense.zig](../../src/game/player/played_sense.zig) reads and changes nothing. One light blue ring marks whatever can be attacked or inspected. The sniff is drawing only.

**Mating** (item-166). A played grown male can court a ready female within 6 m, 4 m for goats and pigs. E inspects her first, then mates. Courting only makes her ready. The usual census lays the eggs with every usual check ([breeding.zig](../../src/game/dinosaurs/breeding.zig), [stock_birth.zig](../../src/game/wildlife/stock_birth.zig)). She must have rested half her interval, so the player can at most double her rate. For this, a female with no male about now rests up to that half. Missions have no mating.

## Calls

Item-219. F calls or roars with real effects (Matt, 2026-12-21). [calls.zig](../../src/game/dinosaurs/calls.zig) picks the meaning from the caller and what is near: a roar, an alarm, a young animal's distress or a contact call. Listeners answer with the AI's own moves: they come, look up, defend, flee, or give up a carcass. Each listener's moment is drawn from its number and the call's tick, so nothing is queued.

- A call carries 80 to 220 m for a grown dinosaur and 50 m for livestock.
- One call per 3.5 s. A listener's nerve holds for 30 s, so repeating a roar does not wear it down.
- A roar scatters prey within 30% of its reach. Up to 70% they only look up.
- Only the played animal's calls have effects. The AI's are sound and pose, so reserve hunts are unchanged.

## Eggs

Item-178. The player can play as an egg from the Nests window (Matt, 2026-12-20). Move keys and clicks rock it. Once due, the same input hatches the whole clutch through `breeding.hatchClutch`, the one hatching path, and the player becomes the first hatchling ([played_egg.zig](../../src/game/player/played_egg.zig)). The clutch waits for the player. The rocking is drawing only.

## Flying as a Quetzalcoatlus

Items 170, 176 and 190. The keys are the helicopter's, and both use `glide` in [owner_motor.zig](../../src/game/player/owner_motor.zig). The Quetzalcoatlus passes a `Glider`, real glider physics (Matt, 2026-12-20), so it cannot hover. Changes there must leave the helicopter's flight as it is (`drive_test.zig`).

- It glides best near 21 m/s, sinking about 1 m/s, and stalls near 16 m/s. Climb leaps and flaps. Descend folds the wings and drops it at about 16 m/s, with a soft landing.
- Flapping uses stamina (`flap_j`): 37 s at cruise power, 12 s at a full burst. With weak wings it lands even while Climb is held. In still air the longest flight found was 124 s. Matt wanted endless flight to end (2026-12-22), but thermals and ridge lift may keep it up.
- [thermals.zig](../../src/world/thermals.zig) is a pure function of map, hour, weather and clock with no saved state. The HUD shows rising and sinking air.
- A wing flies through tree crowns, meets a building at its drawn roof and slides along walls. It cannot land on water, trees or buildings. There it skims, with its wings spread.
- In the air it is `wild.airborne` like the AI's flyers, marked `Stray.played`. In a park a takeoff from its own exhibit is a foray, not an escape. Handed back in the air, it glides down and the AI flies it home.

**Swoop** ([played_swoop.zig](../../src/game/player/played_swoop.zig)). Within 20 m of the floor, attack dives on a small animal, a carcass or a guest ahead and carries it off. The grab kills (Matt, 2026-12-24). Attack again drops it (Matt, 2026-12-20). An animal in the beak is a load, below. A held guest is `FROZEN`, so every way out must free the guest. Guests leave no body, so a grabbed one counts as dead once it has come down, from any height. A guest with followers is never taken, because they would trail along underneath. AI flyers never take people.

**Carrying prey** (Matt, 2026-12-24, item-279). [flyer_load.zig](../../src/game/wildlife/flyer_load.zig) is the one record of what any flyer, wild or played, carries or lets fall. It holds up to half its own weight, in its beak: azhdarchids had no grasping claws ([Witton and Naish, 2008](https://pmc.ncbi.nlm.nih.gov/articles/PMC2386974)). A carcass weighs what is left on it, so a big one can be carried once enough is eaten. A load slows the climb and the flight. [flyer_hunt.zig](../../src/game/wildlife/flyer_hunt.zig) is how a wild one hunts from the air. It dives on small living prey in the open from 36 m off or more in a reserve, 50 m in a park. Prey awake sees it at 18 m and runs, so it can miss. The grab kills whatever it can lift (Matt, 2026-12-24: "If it's carrying with its mouth, then the swoop and grab should be a one-shot kill against small prey"). It takes the body to its refuge before it eats, and any carcass it finds and can lift. The refuge is its exhibit on a foray, else its own nest, its young, or the best crag within 240 m (`nest_site.crest`). With none of those it eats where it is. AI flyers don't take a player's animal.

## Room between animals

Item-251 (Matt, 2026-12-23). Dinosaurs of a pack or herd keep about a meter apart and go round each other.

- **Width.** A body squeezes through gates at up to 0.75 m a side (`Growth.side_most`). Other animals see its drawn width (`Growth.flank`, `Animals.dino_flank`, worked out each tick and not saved).
- **Where it stops** ([elbow_room.zig](../../src/game/dinosaurs/elbow_room.zig)). Walks, grass, beds and the way back to the herd end at a place nobody has or is on the way to. Drinkers pick banks a body's width apart (`BankAsk.room`). These are preferences. With no room, an animal goes where it wanted to.
- **On the way** (`Animals.touching`, `stoodOn`, [body_spacing.zig](../../src/kernels/body_spacing.zig)). It walks along another's side instead of through it, running or not, and skips points of its route under an animal that stands there. The one it hunts, greets or fights does not count. Held up for 8 seconds, or 2 when hungry, thirsty or on its way to drink, it stops giving way and squeezes past. Without this, thirsty Brachiosaurus died a few meters from the water behind their own herd.

`park run FILE TICKS --stats` prints CROWD: how often a torso, or a head and neck, is over 15 cm inside another of its kind.

## Measuring and testing

Pick realistic figures and check that the behavior works, in its tests and in one short reserve run. Don't tune it to keep species alive or to hold kills or deaths near a baseline (Matt, 2026-12-23). Fix a boom or an extinction only if the behavior behind it looks wrong. When Matt asks for a comparison, use [balance runs](../balance-runs.md). Totals of a few runs are noise.

```sh
tools/run.sh new 1 256 --mode reserve --save before.save
tools/run.sh run before.save 90000 --seed 1 --stats
```

The project files hold `animal-behavior/lab/`. There `build.sh NAME REF` and `run.sh NAME` run 24 paired reserves, and `director.py` and `roll.sh` film one hunt.

`zig build test` has no filter. To run one area:

```sh
zig test --dep content --dep park -Mroot=src/main.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig --test-filter "played" --cache-dir .zig-cache
```

## Waiting on Matt

These are the agents' choices. Matt has not confirmed them.

- **Senses:** how sharp each species' senses are, and that goats scatter even though more of them die.
- **Fighting:** which herbivores charge small hunters, how often, and how hard mothers defend. Raptors in a mixed exhibit get driven off again and again.
- **Carnivores as prey:** the 55% of the mass, that the hunter must be 75% hungry, how far off it leaves faster prey alone, and the sharp eyes of Deinonychus and Quetzalcoatlus.
- **Aiming:** how far and how wide a played attack reaches, and when a struck animal fights instead of running.
- **Rest:** how fast animals tire and recover, and the lower number of Triceratops in reserves.
- **Sprint:** 1.4 times the run for 12.5 seconds.
- **Grazing:** how long a spot lasts, and that eating from trees is not limited.
- **Habitat:** the ground each species prefers, such as Allosaurus at the forest edge and Tyrannosaurus in nearly open country.
- **Room:** about a meter between bodies, and squeezing past after 8 seconds, or 2 when in need.
- **Eggs as food:** which animals can eat them, and that in a reserve the whole band guards a nest, not only the parents.
- **Goats and pigs:** how quickly they turn, how fast they sprint, how long they last without water, that crags and thickets slow big hunters but not the dinosaur the player plays, and how far a hunter smells prey.
- **Leaving an animal:** Tab leaves it. A mission's animal cannot be left.
- **Inspecting:** E inspects before it mates, so mating takes two presses. The card leaves out names.
- **Mating:** the player can at most double a female's rate, and only a short message shows it.
- **Calls:** how far each call carries, and that only your own calls change what others do.
- **Playing an egg:** the whole clutch waits for you with no time limit.
- **Flying:** the speeds and climb, only grown animals fly, and no landing on water.
- **Swooping:** the height limit, half its weight as the most it lifts, that a grabbed guest always dies, and that parties are taken only from the back.

## Left to do

- Play all of this by hand on a real GPU: played animals, flight, swoop, rest, calls with sound (items 165, 170, 176, 178, 190, 215, 219, 225, 227, 228, 229).
- The realism plan Matt approved on 2026-12-21 has one stage left: the player on foot in a reserve, including being stalked (item-216). The longer balance runs planned after it are dropped, since Matt no longer wants them for each change (2026-12-23). Matt wants better animations along the way.
- Rain does not hide sound. A hunter running flat out can be heard farther off than any animal looks for one. Calls use plain distance and could use `park.senses.soundRange` (item-216).
- A herd alarm carries only a position, so a bold herbivore can flee a raptor it would charge (item-167).
- AI dinosaurs still snap round to water, feeders and trees on arrival (`Routine.face`, item-165).
- Water just outside a pen counts as near water for habitat. Goats gain nothing from the habitat rule, since they start on grass (item-220).
- Some species still die out within 40 days for reasons other than eggs, Brachiosaurus and Deinonychus most often (item-222).
- A pig keeps retrying a nest it cannot reach round a fence. A parent fighting a rival at its nest hits the rival, not the pig (item-222).
- On full Huge islands about one Brachiosaurus in twelve dies of thirst beside crowded banks (item-234).
- A mother lying on her clutch hides the played egg in third person (item-178).
- A carried guest has no struggling or dangling pose (item-190).
- AI flyers do not use thermals or ridge lift (item-176).
