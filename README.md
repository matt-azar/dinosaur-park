# Dinosaur Park

An original dinosaur park management game in full 3D. Shape an island, send dig teams for fossils, hatch the animals in your own hatchery, fence them in, and run the park the guests walk through: paths, roads and buses, shops, exhibits, staff and the ticket price.

![A park with its exhibits, guests on the path and the management windows](docs/park.jpg)

![Eight of the species, from Edmontosaurus to Tyrannosaurus](docs/species.jpg)

We wrote the species profiles, designed the dig sites and buildings, and composed the music. The game is built for a mid-range PC, and its Low preset keeps it playable on a laptop with integrated graphics.

## Running the standalone game on dev

Run `engine/view.sh` for the game or `engine/run.sh --help` for the simulator. The [standalone guide](engine/README.md) covers prerequisites, controls and [where the code lives](docs/zig-engine.md#standalone-source-layout).

Run `engine/standalone.sh version` to identify a committed **DP-Zig** build. The [version guide](docs/versions.md) distinguishes game builds, Geonomos candidates and save formats.

## Running the shipping game

[DP-Godot v2026.12.17+g0ac406c5](https://github.com/matt-azar/dinosaur-park/tree/shipping/godot) preserves the shipping game. Its launch instructions follow.

Use Godot 4.7. The game needs its native library (Zig, in `native/`): on a new machine run `tools/setup.sh` once, which installs Godot, the pinned Zig and the library and imports the project. Then the quickest way is the launcher in the project directory, which rebuilds the library and imports new or changed assets when needed and then starts the game:

```sh
./play
```

To have it on your PATH as `dinopark`:

```sh
ln -s "$PWD/play" ~/.local/bin/dinopark
```

Without the launcher, build the library (`native/build.sh`) and import the assets on a fresh checkout or after pulling, then start the game:

```sh
godot --headless --path . --import && godot --path .
```

Game flags go after the launcher's name (`./play --demo`, `./play --load=slot2`) or after `--` with Godot (`godot --path . -- --demo`). `--demo` starts in a ready-built showcase park. `CLAUDE.md` and `docs/testing-flags.md` list the rest, including the tests.

## Starting a park

The game opens on the main menu: Continue, New park, Load park, Exercises, Missions, Settings, Credits and Quit. New park offers a park or a nature reserve, four island sizes from 128 to 384 cells a side, and a choice of island seeds.

A new park is a bare island and is not open yet. Dave, the park manager, and Paula, the head paleontologist, are with you from the first day and give one step at a time:

1. Place the Park Headquarters. The investors have paid for it, so it is free.
2. Fence the first enclosure.
3. Build a Hatchery and hatch the first dinosaur. Paula offers the first egg.
4. Release the animal into its enclosure.
5. Place the entrance, a Welcome Center. The first one is free too, and it can only be placed once a living dinosaur is in an exhibit.

After that, lay a path from the gate and the guests start to arrive.

## Running the park

- **Building.** The bar along the bottom has the build categories: Terrain (with trees and rocks), Paths, Roads (with the bus buildings), Amenities (with the shops), Attractions, Operations and Staff.
- **Food and lodging.** Choose Brassclaw Grill, Tidewater Café or Orchard Kitchen when placing a food stand or restaurant. In walk mode, F orders at a stand and E steps inside. The resort’s Terrace Room serves day guests and overnight guests. You can see the guests who are eating, visiting an exhibit or using a room. [See the buildings and interiors in-game](docs/park-venues.jpg).
- **Dinosaurs.** Twelve species, from Edmontosaurus and Thescelosaurus to Spinosaurus and Tyrannosaurus, with Deinosuchus in the water and Quetzalcoatlus in the air. Dig teams bring fossils from the dig sites, Fossil Labs decode them, and Paula's studies open new sites and new species. The top predators need high-security fence. This is the long climb of the game.
- **Guests.** They come in parties of families, couples and friends, each with needs, money and opinions. They walk only so far in a day, so keep food, drink, restrooms and benches close, and give a big park a bus network. The Feedback window says what they think and what to do about it.
- **Staff.** Rangers, mechanics, cleaners, landscapers, security guards, paramedics and guest services. The Staff window sets how many of each you employ, and an Employee Lodge houses them.
- **Advice.** Dave reviews the whole park and Paula the research. Their advice comes with a one-click button and a "Show me". You can also type a question to Dave in the Manager window ("Ask Dave"), and he answers from the park's own figures.
- **Park development.** The Engineering window unlocks new buildings and tools, one project at a time, or two with an R&D Workshop.
- **Attractions.** Viewing buildings, a Viewing Dome, safari tours on a tour track and a Balloon Ride.
- **Trouble.** Storms, illness, breakouts and guest emergencies. A First Aid Clinic sends a paramedic, and a Helipad's helicopter reaches anywhere, darts loose dinosaurs and carries them home.
- **Exercises.** Six short scenarios with a goal and a deadline: Red Ink, Fence Down, The Long Walk, Storm Season, Critics' Week and Apex Exhibit. They start from the main menu.
- **Missions.** Played on foot in first person, with a clock and a best time: Summit Run and Bring Home the Stray. They start from the main menu.
- **Nature reserve.** An island left to the animals: no guests and no money. You shape the land and release dinosaurs, and the herds graze, hunt and breed on their own. On foot you carry a rifle and an axe, and you need food, water and sleep to last.

A game day lasts eight minutes at normal speed. Esc opens the menu: Game (saving and loading), Graphics, Interface, Sound, Controls, Sandbox and Achievements.

## Controls

These are the default keys. Every key can be changed in the Controls tab of the menu.

Left-click inspects a dinosaur, guest, vehicle, building or fence, with any tool. Double-click follows it. Right-click uses the current build tool; hold or drag for paths, roads, fences and terrain.

Left-drag, or WASD and the arrow keys, pans the view. The mouse wheel, or + and -, zooms. Ctrl and left-drag, or a middle-drag, turns and tilts the camera. Q and E turn it, Z and C tilt it. V looks straight down, Home resets the view.

With a build tool the wheel sets its size instead, and Ctrl with the wheel still zooms: the brush for terrain, trees and the bulldozer, the width of a path (one to four cells) and the size of a rock. While you are placing a building, R rotates it, and with the rock tool it changes the rock's shape; otherwise R picks the Road tool.

Space pauses. 1, 2 and 3 set the game speed. F5 and F9 quick-save and quick-load. M toggles the minimap, N the park manager's advice, F3 the frame-rate figures. Esc returns to inspecting, then closes the inspector, then opens the menu.

Build tools: I inspect, P path, R road, F fence, H high-security fence, K tour track, T trees, G rocks, U raise ground, J lower ground, L level ground, O dig pond, X or Delete bulldoze, B measure. Paths, roads and tour track dragged straight across water build their own bridge, and a path dragged across a road builds a footbridge over it.

### Walking the park

Tab walks the park, and Tab again goes back to the park view. V switches between third and first person, and the game remembers which you used last. While walking, WASD moves, the mouse looks, you run unless Ctrl or Caps Lock switches to walking, Space jumps, Shift held or C crouches, Z lies down, F talks to someone or uses what is in front of you, E takes the wheel of a vehicle you stand by (and in it does its job: dart, treat, mend), and the wheel sets the camera distance.

Guests, staff and the advisers speak a short line aloud. Talking to a guest cheers their party up, and talking to staff makes them work faster for a while. The Sound tab of the menu has a volume for the voices and switches for the advisers' spoken advice and for guests' remarks as you walk past.

### Flying the helicopter

Press E beside a helicopter standing on its Helipad (F talks to the pilot), or choose "Fly it yourself" in its inspector. W and S fly forward and back, A and D turn, Space climbs, and C or Ctrl descends. G arms its gun (the left mouse button fires). E does the helicopter's job: it darts a dinosaur, slings a sleeping one and sets it down, and takes aboard a guest who is down once you land beside him. F gets out once it has landed on open dry ground. Calls are yours while you fly: the pilot points each one out, and H lets the pilot fly it with you aboard and then hand back.

## Watching the dinosaurs

Click an animal to see its temperament, current activity, and the companion it recognizes. Double-click to follow it through the day. Early and late in the day, Edmontosaurus browse the trees. Around midday, tired animals return to familiar resting spots. Watchful individuals can alert a feeding or dozing herd, and juveniles try to stay close to adults.

## For developers

`scenes/main.tscn` is a bare node, and `scripts/main.gd` builds the whole world in code. `CLAUDE.md` describes the rules, the layout and the main commands, and indexes the notes in `docs/` on each part of the game, the tools that make the models, sounds and voices, and every test flag.

After changing scripts, catch parse errors with an import, then run a headless simulation:

```sh
godot --headless --path . --import
godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --simtest=20000
```

## Credits

Open **Credits** on the title screen for the artists, data sources and licenses. Each desktop build and the web zip also include `LICENSES.txt`. The [game credits](assets/licenses/credits.txt) and Godot's built-in notices supply both copies.

## Tools for making the game

These tools run during development. Players get the finished assets.

- **Models and art.** We generate images and meshes through fal, then use Blender, NumPy, SciPy, Pillow and [meshoptimizer](https://github.com/zeux/meshoptimizer) to prepare them for Godot. See the [environment pipeline](tools/environment/README.md), [rigging notes](docs/models.md) and [people tools](tools/people/README.md).
- **Music and effects.** Riff and FFmpeg render the menu theme. NumPy, SciPy and SoundFile synthesize and save the [sound effects](docs/sound.md).
- **Speech.** Kokoro-82M runs through kokoro-onnx and ONNX Runtime with phonemizer and eSpeak NG. FFmpeg and Rubber Band adjust the children's voices. Whisper checks the results. The [speech guide](tools/speech/README.md) lists versions and licenses.
- **Dave.** We build [Dave's word table and classifier](docs/dave.md) with llama-cpp-python, Mixedbread's mxbai-embed-large-v1, wordfreq, NumPy and scikit-learn. The [wordfreq code](https://github.com/rspeer/wordfreq/blob/master/NOTICE.md) uses Apache 2.0. Its data uses CC BY-SA 4.0.
