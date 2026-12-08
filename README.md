# Dinosaur Park

An original dinosaur park. Shape an island, fence the animals in, hatch them from eggs brought back from dig sites, and run the park the guests walk through: paths, shops, exhibits, staff and the ticket price.

## Running

Use Godot 4.7. On a fresh checkout or after switching branches or pulling asset changes, import the assets from the project directory before launching:

```sh
godot --headless --path . --import && godot --path .
```

For subsequent launches, use `godot --path .`.

A new park has no entrance. The Park Entrance tool starts selected: place the gate, then build from the bar along the bottom of the screen. Esc opens the menu (game, graphics, sound, controls).

## Controls

Left-click inspects a dinosaur, guest, vehicle or building, with any tool. Double-click follows it. Right-click uses the current build tool; hold or drag for paths, fences and terrain.

Left-drag, or WASD and the arrow keys, pans the view. The mouse wheel, or + and -, zooms. With a terrain, tree or bulldoze tool the wheel sets the brush size, and Ctrl with the wheel still zooms. Ctrl and left-drag, or a middle-drag, turns and tilts the camera. Q and E turn it, Z and C tilt it. V looks straight down, Home resets the view. While you are placing a building, R rotates it; otherwise R picks the Road tool.

Space pauses. 1, 2 and 3 set the game speed. F5 and F9 quick-save and quick-load. M toggles the minimap, N the park manager's advice. Esc returns to inspecting, then closes the inspector, then the menu.

Build tools: I inspect, P path, R road, F fence, H high-security fence, B footbridge, K tour track, T trees, U raise ground, J lower ground, L level ground, O dig pond, X or Delete bulldoze.

Tab walks the park: third person, then first person, then back. While walking, WASD moves, the mouse looks, R switches between walking and running (hold Shift to run), E talks to someone or uses what is in front of you, and the wheel sets the camera distance. Guests, staff and the park manager speak a short line aloud; the Sound tab of the menu has a volume for the voices and switches for the manager's spoken advice and for guests' remarks as you walk past.

## Watching the dinosaurs

Click an animal to see its temperament, current activity, and the companion it recognizes. Double-click to follow it through the day. Early and late in the day, Edmontosaurus browse the trees. Around midday, tired animals return to familiar resting spots. Watchful individuals can alert a feeding or dozing herd, and juveniles try to stay close to adults.

## Credits

Voices generated with Kokoro-82M (Apache 2.0), whose training data includes Koniwa (CC BY 3.0) and SIWIS (CC BY 4.0). The clips are made once by `tools/speech/` and shipped as sound files; the game does not generate speech while it runs. See `tools/speech/README.md`.
