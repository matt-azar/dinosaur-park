# Brief key hints (item-171)

Status: open

Matt (2026-12-20): "The keys for eating/drinking/attacking/etc should display on the screen momentarily whenever you take over an animal. In general I think the game needs more key hints. I just dont want them to be on permanent display."

## Done

- `1ad62b67`: one mechanic, `src/ui/hud/key_hints.zig`. Each frame `Scene.events` asks `key_hints.role(world)` which role the player has (animal, park walk, reserve or survival on foot, driving, flying). A new role shows its card for 8 s at the right edge, vertically centered, then it slides out (0.45 s). Time runs only while no menu, welcome or conversation is open. `hud.render` draws it whenever no window, menu or modal is up. Keys always come from the player's bindings (`bindings.Set.label`), four single letters join as "WASD".
- Cards: animal (Attack, Eat, Drink, Run, Change view, Leave the animal; a mission animal has no leave row), park walk (Run, Jump, Crouch, Change view, Map; the existing walk welcome lines already name use, drive and walk), reserve on foot (Use or pick up, Inventory, Eat, Drink, Reload, Torch, Sleep, Crouch), driving (WASD Drive, Vehicle's job, Get out, Change view), helicopter (WASD Fly, Climb, Descend, Gun, Get out). Missions on foot show none (they keep their own quiet hints).

## Choices made (not confirmed by Matt)

- The card slides away instead of fading: the HUD's glyph path has no per-vertex alpha in the SDL, Godot or web renderers, so text cannot fade without renderer changes.
- 8 seconds, right edge, every time the role is taken (no "only the first time").
- "Attack" for every animal, since item-167 gives herbivores and livestock their own strike.
- The played Quetzalcoatlus keeps the flight prompt that item-170 added beside its plate (contextual, shown only while it can fly).

## Measured

Picture (Godot frontend, llvmpipe, 1280x720, T. rex Ember in the Showcase, 20 frames after the takeover): project files `agent-shots/2026-12-20-key-hints/animal_hints.png`. Made with `park commands SAVE take.json 30 --save OUT` (take at the save's tick + 1), then `tools/godot.sh --xvfb --mute --save OUT --shots DIR --views VIEWS.json -- --hud`.

## Tests

- `zig build test` (the unit binary runs all 1,269 tests, including three in `key_hints.zig`; the build step reports a failure only because tests write to stderr). Input diff: 0 unexplained. Interface diff: diff=0.
- `tests/run_all.sh -q`: ENGINE PASS.

## Left

- Not seen on a GPU or played by hand. Walk, reserve, drive and fly cards are covered by tests, not pictured.
- More places that lack hints (park build tools: R rotate, the brush shape key) are proposals for Matt.
