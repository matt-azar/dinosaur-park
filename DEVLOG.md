# Devlog

Newest entry first. Each entry is also posted on itch.io with its build.

## Devlog 4: Play as any animal, a Huge island and a new engine

*21 December 2026* · **0.5.0**

This entry covers the work of 14 to 21 December, from 0.3.0 to 0.5.0.

![Playing as a dinosaur in its exhibit](docs/devlog/play-animal.jpg)

### Play as any animal

You can now take control of any dinosaur, goat or pig in a park or a nature reserve at any time.

- Select a living animal and press Play on its card, or press Tab. Tab hands the animal back.
- A played animal gets hungry and thirsty. It eats, drinks, bites, wades and swims.
- A played animal can be seen in first or third person.
- A grown male next to a ready female of his species can mate with E. The clutch or litter follows as usual.
- You can play as an egg in a nest. Rock it until it hatches, and then carry on as the hatchling. Nests and eggs have new models.
- A played Quetzalcoatlus flies. It rides thermals, folds its wings to dive and lands softly.
- A Quetzalcoatlus flying low can grab a goat, a pig or a guest, carry it off and drop it. The fall does damage.
- The Quetzalcoatlus has one model for walking and flying.
- A short list of keys appears when you take over an animal, start walking, drive or fly.

![A played Quetzalcoatlus over the park](docs/devlog/quetzalcoatlus-flying.jpg)

![A nest with eggs](docs/devlog/nest-eggs.jpg)

### Animals

- Every animal has an attack. Dinosaurs bite, kick, gore or swing their tails, and pigs use their tusks. An animal that is struck flees or fights back.
- When a carnivore attacks an animal, or the owner shoots or hits one, the animal's health bar shows at the top of the screen.
- Herbivores of a tonne or more charge small carnivores, and parents defend their nests.
- Every dinosaur is now as large as the biggest published estimates for its species. Brachiosaurus weighs 46.9 tonnes and is 22 meters long. Animals already in a park keep their size.
- Animals live twice as long and breed half as often. Each animal has its own lifespan, so animals released together no longer die together.
- Dinosaurs turn smoothly with momentum. Tails bend around fences.
- Dinosaurs plant their feet on slopes, and their necks and tails trail behind a turn.
- Carnivores have their own animations for stalking, rushing, biting and feeding.
- Animals cross shallow water on their way. Deinosuchus and Spinosaurus swim across deep water.
- Brachiosaurus feeds over the fence line and no longer starves beside it.
- The notice for a dead dinosaur has a button that takes you to the body.

### Guests and staff

- Guests near the owner hold short spoken conversations, mostly within their party.
- Encouraging a worker raises their work rate by 30% for the rest of the day. Greeting a guest shows how much happier it made them.
- Mechanics, security and medics park by the road and walk the last stretch.
- Vehicles keep to their lane, drive around parked vehicles, stop for people and wait at gates. Guests wait for traffic at crossings.
- Roads are four cells wide, with two cells for each lane.
- In a storm, guests wait on benches inside the Storm Shelter. The shelter has a room with storm supplies.
- The guest list can be filtered, and each guest's card explains their rating.
- Bus drivers can let everyone off at the next stop.
- A high ticket price mainly lowers the number of arriving guests. An overpriced ticket costs at most about a third of a star.
- Dave answers questions from the state of the park. He can find a given animal, explain how to build things and list the keys of a played animal.

![Inside the Storm Shelter](docs/devlog/storm-shelter.jpg)

### The owner and vehicles

- Next to any vehicle, F talks to the crew and E takes the wheel. This works for buses, jeeps, trucks, the buggy and the helicopter.
- You can click a helicopter in flight and choose to fly it yourself. H hands it back to the pilot.
- Shift crouches, as C does.
- The axe shows in your hands in first person.
- Vehicle windows are see-through.
- F, E and H show a message when they can't be used.
- The office computer has Solitaire and a pinball table.

### Islands and building

- The new Huge island is 768 cells (about 1.5 km) across, twice the width of the largest island before. The sizes are now Tiny, Small, Medium, Large and Huge. A saved park keeps its size.
- Rain erosion carves valleys over the whole of a new island. Islands have varied ridges, freshwater basins and forested valleys.
- Terrain tools work while people and animals stand on the ground. Animals swim in a pond you flood.
- A new park can borrow up to $250,000 at 1% a day.
- Buildings assemble on site over a few seconds.
- Building upkeep rises with trade. Each building has a smaller fixed cost plus a cost for each sale or room night.

### Missions

- Last Patrol: survive on foot with 60 rounds until every carnivore is dead.
- The Tables Turn: play a Tyrannosaurus and catch the owner.
- A Day in the Reeds: play a wild pig and survive one day.
- Missions played as an animal start in third person.

### Graphics

- The game has a painted look with one color palette. Shadows are teal and violet, and the distance fades into haze.
- The sun sits lower, sunlight scatters through the fog, and clouds have warm tops and violet bases.
- Mountain faces show painted rock layers. Guest paths are paved with broad limestone slabs, and roads have cream lane markings.
- There are six new kinds of ordinary tree, a giant sequoia, and cypresses in the woods.
- Most buildings were repainted or refitted and have new build-menu pictures. The Viewing Tower and Viewing Platform have proper stairs and handrails.
- Walk-in rooms are furnished and lit.
- Dinosaurs have new hide markings, and guests have painted faces.
- Shadows follow the sun smoothly.
- The camera can zoom out much further.
- On a laptop with Intel UHD integrated graphics, the Low preset stays above 30 fps on every shot of the built-in benchmark and averages 41 fps.

### Interface

- The interface takes less room. The dock is a strip of icons, windows fit their contents, and panels are see-through with rounded corners.
- F1 hides the whole interface.
- Esc closes the open window first.
- Rows in Settings and Controls light up under the pointer, and clicking a label works the control beside it.
- The version number shows on the start screen.

### Saves

- Parks saved in 0.3 open in 0.5.0. On the title screen, Load park offers to bring them over.
- Missions do not carry over. Guests, staff and the money history start fresh in a converted park.

### Removed

- The Exercises mode is gone. Missions remain.
- Save backups and the "Last visit" slot are gone. All parks share one autosave.
- The weeping willow tree is gone.

### Technical addendum: the new engine

- Almost all of the game is now written in Zig. This covers the simulation, the terrain and its tools, saves, the interface, key bindings, animation, procedural meshes, sound mixing and asset loading. It is about 196,000 lines.
- The simulation steps on one fixed clock at 15 ticks a second. A park plays the same at any frame rate, and the same seed gives the same result.
- Godot 4.7 is the front end. It draws the game with its Compatibility (OpenGL) renderer through a small native extension, using the shaders, sky, fog, lighting and graphics presets from 0.3.1. The Godot side is about 5,500 lines of GDScript and 2,800 lines of shaders.
- Version 0.4.0, a test build, drew the game with its own renderer on SDL3. It was slower on integrated graphics and lost 0.3.1's lighting, so 0.5.0 went back to Godot for drawing and kept the Zig game.
- Speech, autosaves and shader compiling run off the main thread or ahead of time, so they do not stall frames.
- Desktop builds are made for Linux, Windows and macOS.

## Devlog 3: Survival, missions, breeding and a faster game

*13 December 2026* · Godot **0.3.0** on `master`

The later shipping snapshot is [Godot 0.3.1](docs/versions.md).

This entry covers the work of 11 to 13 December.

![The new showcase park](docs/devlog/showcase-park.jpg)

### Performance

- Most of the simulation now runs in a compiled library on a fixed tick, spread over several processor cores.
- Distant buildings and nearby trees are merged into fewer meshes, so each frame needs far fewer draw calls.
- Parks load behind the loading screen without freezing it, and the autosave no longer stalls the game.
- On the built-in benchmark, a 2019 gaming laptop (GTX 1660 Ti) went from 81 to 169 fps on Medium. A laptop with Intel UHD integrated graphics went from 42 to 73 fps on Low.
- A new Model detail setting in the Graphics tab.

### Survival in the nature reserve

On foot in a nature reserve, the owner now has to stay alive.

- Health, food, water and rest. Nights are dark and the owner needs sleep.
- A bolt-action rifle with iron sights. A head shot kills any animal. Rounds are limited and come from supply crates.
- An axe to fell trees for wood. Make a spear to thrust or throw, and set snares.
- Crouch or lie prone to stay hidden. Animals downwind smell you.
- Build a cabin with a room inside, fences, a gate, a campfire and a lookout tower.
- Cook meat on the fire. Meat spoils, and raw meat can make you sick. Some trees bear fruit.
- Bleeding and sprains, treated with bandages. Getting wet at night chills you.
- Carnivores hunt you on foot and follow you into the water. Deinonychus packs hunt at night.
- Animals leave tracks, and wounded ones leave blood trails.
- Shot animals stagger, limp from leg hits and fall when shot in flight.
- The owner is fully animated in every mode, in first or third person.

![A camp in the nature reserve](docs/devlog/survival-camp.jpg)

### The abandoned outpost

- Each reserve island has the overgrown ruins of an old research outpost.
- Notes left by the researchers are scattered through the buildings. They are kept in the Journal.
- Find the radio parts and call for a rescue from the relay on the highest ground.
- An old garage holds a truck that runs again once you find its battery, fan belt and spark plugs.

![The old garage and its truck](docs/devlog/outpost-garage.jpg)

![The radio relay](docs/devlog/outpost-relay.jpg)

### Missions

A new game mode on the title screen. Each mission is played on foot against the clock, with a best time kept for each.

- **Summit Run:** cross the island to a flag on the far mountain top without dying.
- **Bring Home the Stray:** track a collared Quetzalcoatlus, dart her and keep her safe until the rangers arrive.

### Two new species and fish

- **Thescelosaurus** is a small, fast herbivore and the raptors' natural prey.
- **Quetzalcoatlus** is a giant flying pterosaur. It fishes from the bank and flies back to its own exhibit. In a park, a storm or fished-out water can make it stray.
- Fish live in the water. Deinosuchus, Spinosaurus and Quetzalcoatlus eat them, and a pond can be fished out. Stocks recover over time.
- In a park, Quetzalcoatlus fly out of their exhibits to hunt wild goats and pigs and carry the kill home.
- Research order: Deinosuchus is now fourth and Triceratops eighth.

![Thescelosaurus and Quetzalcoatlus](docs/devlog/thescelosaurus-quetzalcoatlus.jpg)

![A Quetzalcoatlus carrying a goat home](docs/devlog/quetzalcoatlus-hunting.jpg)

### How animals behave

- Carnivores stalk their prey. Herds defend their young. The strongest eats first at a kill.
- Dinosaurs spar, play, bathe, bask, call at dusk and bed down beside the herd.
- Mothers guard their young and nests, and raptors raid nests.
- Some dinosaurs are shy of people and some are curious.
- Goats and pigs raise the alarm, keep a lookout and wallow. A pig's tusks can drive off a raptor.
- Dinosaurs bolt from gunfire nearby and step aside from moving vehicles.
- Animals slow down when very old, hurt or starving.
- Herbivores eat the land in parks and reserves alike. Grazed ground turns to dirt and trees browsed too hard die.

![Overgrazed ground](docs/devlog/overgrazing.jpg)

### Nature reserve

- Starving animals range further, and herbivores are warier of carnivores.
- Carcasses last while animals feed on them, and vultures come to dinosaur carcasses too.
- The Reserve window has an Ecosystem chart.
- A reserve holds up to 1,500 animals.

### Breeding and selling dinosaurs

- Dinosaurs breed in parks and age as they do in the reserve. A species with an incomplete genome lives a shorter life.
- Rangers can spay or neuter a dinosaur.
- Sell a dinosaur for a tenth of its egg's price, from its inspector or the Dinosaurs list. Nests can be moved or sold.
- An exhibit no guest can see is a holding pen. Its animals are not on show.
- Moving a dinosaur needs a Helipad. The Air Rescue development is now called Helicopter.

### Guests

- Guests come for different things: thrill-seekers, nature lovers, families and learners. Each group is drawn to different parts of the park.
- A kill in sight of guests excites thrill-seekers and upsets nature lovers and families.
- Guests come to watch hunts, swimming and fishing, a Brachiosaurus feeding in a giant tree, and newborns.
- Each animal beyond a species' preferred group size draws fewer guests. Only a species' first hatchling draws the full newborn crowd.
- Guests stop at food, drink and restrooms they pass, and sometimes step into a shop on impulse.
- Souvenir Shops sell six items, each with its own price. Not every guest who goes in buys.
- Child and senior tickets are discounted. Hotel rooms are $250 by default.
- Dave points out animals guests can hardly see, and can clear the trees in the way.

### Marketing

- Campaigns aimed at families, thrill-seekers, nature lovers, learners, seniors and the wealthy.
- The park has a reputation, and the press reports what happens there.
- Launch a new species or attraction with an event announced three days ahead.
- Billboards, and a mascot species that sells more souvenirs.

### Staff, buses and gates

- Staff work in two shifts and travel to and from the Employee Lodges. Off duty, some visit the park.
- Staff keep to the paths and ride the park bus.
- Staff with no bed on the island cost $150 a day in transport.
- Each Bus Depot runs its own line with two buses, and guests plan their trips by how long they take.
- Fence gates slide open for vehicles. Vehicles can only cross a fence through a gate, so rangers cannot reach an exhibit with no gate. Buses never cross a fence.
- Employees Only bollards close a path to guests.
- The Maintenance Workshop and the Ranger Station have garages for their trucks and jeeps.

![A fence gate shut and open](docs/devlog/fence-gate.jpg)

![Garages at the Maintenance Workshop and Ranger Station](docs/devlog/garages.jpg)

### Building and seasons

- Parks have the reserve's wet and dry seasons. Grass grows faster in the wet season and browns in the dry, and storms follow the season.
- Buildings on a path or road must face it. The preview shows the front.
- A Grass tool in the Terrain tab replaces the causeway.
- The tree brush plants thinner patches.

![The dry season and the wet season](docs/devlog/seasons.jpg)

### The owner

- The owner has an office in the Park Headquarters. Its computer opens the park's windows.
- Walk straight into the Viewing Tower, the viewing platform and the dome's tunnel, and up their stairs.
- Walking in a park feels like the reserve: slopes slow you down, and trees and rocks are solid.
- Carnivores hunt the owner on foot in parks too.
- The owner sits at the wheel of every vehicle.
- Walk mode starts where you click. Press Tab and click a spot, or press Tab again to start in the middle of the view.
- At the parked helicopter, F talks to the pilot and E flies it.

![The owner's office](docs/devlog/owner-office.jpg)

### Islands

- Mountains are three times as high, about 55 m, with a tree line. Rain erosion carves valleys, and the coast has headlands and bays.
- Browse new islands by seed with a preview: Previous, Next, Random, or type a seed.
- New islands no longer have a flat square at the landing.
- Each new park gets its own run of weather and events.

![Mountains on a new island](docs/devlog/mountains.jpg)

### Interface

- The park's windows were redesigned as tables, bars and charts.
- The Paleontology window has tabs for species, studies, dig sites and advice. Surveys are started from their dig site.
- Inspectors open with key figures and bars.
- Every item in the build menu has a picture and a hover card.
- Every key can be changed in the Controls tab, which lists the keys for each way of playing.
- The Manager is right under Park in the dock.
- Buttons no longer flicker under the pointer.
- Drag the dinosaur on the title screen to turn it.

![The Paleontology window](docs/devlog/paleontology-window.jpg)

### Showcase park

- A new showcase park on a Medium island. A road runs round half the island, with four exhibits of mixed species and the attractions inside it and a staff village outside.
- The desktop and browser versions have the same showcase.

### Browser version

- The browser version offers Small and Medium islands. Large and Huge are in the desktop version only.
- The browser version has no voices. The dialog text is unchanged.
- Saves exported from one version can be imported into the other.

### Story

- Moby's story was rewritten in plainer speech, and the journal is now a short log of facts and decisions.

### Next

A pass over the park's economy.

## Devlog 2: Measure tool, Employee Lodge, movement and crowds

*10 December 2026*

This entry covers the later work of 10 December.

![The Measure tool](docs/devlog/measure-tool.jpg)

### Measure tool and units

- Press B, or the ruler button by the map, to measure. Right-click two places on the ground to get the distance and compass bearing between them.
- The tool also shows the height above sea level at each end of the line and at the pointer.
- Distances can be shown in meters, yards or feet, and elevations in meters or feet. Both are set in the menu's Interface tab.
- A small compass by the map shows north. Click it to turn the view north.

### Employee Lodge

- Staff now need somewhere to live. The Employee Lodge is a three-floor apartment building with 12 beds.
- Staff in a lodge pay a small daily rent.
- Staff without a bed take free rooms at the Resort Hotel, two to a room. Guests cannot book those rooms.
- Dave advises building a lodge when staff are holding hotel rooms.

![The Employee Lodge](docs/devlog/employee-lodge.jpg)

### Movement

- Dinosaurs have weight. Large ones gather speed and stop more slowly than small ones.
- Idle dinosaurs turn their heads to look at guests, vehicles and the helicopter.
- Guests stand in different poses, such as arms folded, pointing or holding up a camera.
- Guests watching a dinosaur turn to face it and follow it with their heads.
- Each guest has his own way of walking.

### Crowds

- Guests watching a dinosaur line up along the edge of the path nearest to it.
- On wide paths guests keep to the right.
- Queues for the tour, the balloon and the bus stand in a line.
- Couples walk side by side, and some children run ahead of their parents.
- Resting guests sit at the Picnic Area's tables and the Grand Garden's benches.
- Panic spreads. A guest near one who runs from a loose carnivore runs too.
- Guests walk faster in a storm.

![Guests sitting at a Picnic Area](docs/devlog/picnic-sitting.jpg)

### Buildings

- The Helipad and the Picnic Area have new models.
- The Fountain Garden has a new model.

![The new Helipad](docs/devlog/helipad.jpg)

### Story and staff

- A ranger named Starbuck now has a larger part in the story.
- The Goals window has two tabs, Park objectives and Story.
- Restrooms no longer have an attendant.

### Other changes

- All text in the game now uses American spelling.

### Next

Frame rate on laptops with integrated graphics, and more story.

## Devlog 1: Story, staff characters and two new species

*10 December 2026*

This entry covers the work of 9 and 10 December.

![Moby in the park](docs/devlog/moby.jpg)

### Story

The game now has a storyline about Moby, a giant white tyrannosaur that lives in the wild part of the island.

- It starts with night incidents: flattened fences and missing herbivores. They become more frequent as the park grows.
- Later you choose between making peace with Moby and hunting him. Each choice has consequences.
- A new Journal window records events as the owner's notes.
- The Goals window has a new Story section.

### Staff characters

- The employee in each building is now a named character with a voice and a backstory.
- There are more than 60 characters.
- Talk to one in walk mode and pick questions to hear the story.
- Characters remember earlier conversations.

![Talking to a ranger](docs/devlog/staff-conversation.jpg)

### Two new species

- **Ankylosaurus** is a 7.5 m herbivore with the highest defense in the game.
- **Deinosuchus** is a 12 m crocodile. It needs a pool in its exhibit. When hungry it floats there and ambushes prey that comes to the bank.
- Both come from a new dig site, Cypress Bend.

![Deinosuchus and Ankylosaurus](docs/devlog/deinosuchus-ankylosaurus.jpg)

![Deinosuchus waiting in its pool](docs/devlog/deinosuchus-in-wait.jpg)

### Park security

The new Security Post employs three guards, one of them with a cart. Guards:

- patrol the paths, which makes guests feel safer
- calm guests who make a scene at restaurants and the hotel
- prevent theft from the Souvenir Shop and the Fossil Museum
- protect nearby guests when a carnivore is loose

![The security cart beside the medical buggy](docs/devlog/security-cart.jpg)

### Scenery and amenities

- **Giant trees** grow 16 to 19 m tall. Only a grown Brachiosaurus can feed from them, and guests enjoy watching it.
- **Decorations:** Flower Garden, Topiary Garden, Bronze Statue, Fossil Display, Egg Sculpture, Gazebo and a 9 x 9 Grand Garden with footpaths round a fountain. Each different kind a guest sees improves his visit.
- **Play areas:** the Fossil Dig Pit and the Dinosaur Playground, for parties with children.

![The Grand Garden](docs/devlog/grand-garden.jpg)

![Giant trees](docs/devlog/giant-trees.jpg)

![Fossil Dig Pit and Dinosaur Playground](docs/devlog/dig-pit-playground.jpg)

### Nature reserve

A new park can be a nature reserve. It has no guests, money or fences. You release dinosaurs, goats and pigs and watch them. Animals form herds, graze, hunt, fight rivals, lay eggs and die of old age. Hatchlings inherit size and speed from their parents.

![A herd in the nature reserve](docs/devlog/nature-reserve.jpg)

### Livestock

- Livestock Feeders release live goats and wild pigs.
- They form herds, graze, drink and breed.
- Livestock outside an exhibit runs wild and multiplies. Rangers can catch it.
- The helicopter has a gun for shooting wild livestock. Each animal shot lowers the restaurants' upkeep that day.

![Wild pigs](docs/devlog/wild-pigs.jpg)

### Other changes

- Buildings can be moved for a quarter of their price.
- Achievements are kept across all parks. One is secret.
- The game autosaves at the end of each day.
- Saves can be exported to a file and imported, in the browser and on the desktop.
- Roads curve at turns.
- Dinosaurs can be renamed.
- Every dinosaur has its own weight, build and pace.
- Parks draw fewer guests and the fair ticket price is $300.
- Fixed: a dinosaur could pass through an intact fence at high game speed.

### Next

Frame rate on laptops with integrated graphics, and more story.
