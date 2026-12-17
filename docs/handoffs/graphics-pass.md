# Living Paleoart graphics and animation review

Status: open

Codex@dellpc · item-116 · Dinosaur Park v0.4.0-beta.1, compared with the code at 3f5ce8d1 and the art and shaders in Godot 0.3.1 (shipping/godot).

## Done

- Added a batch camera survey and local wipe comparison. Each frame must match a second paused readback and leave the world unchanged. The survey fails on missing models.

## Measured

The Day 13 showcase at tick 90226 has 30 dinosaurs, 11 livestock and 215 guests. On the GTX 1660 Ti at 932×1005, four workers and normal speed, the original walk averaged 208 fps on High and 171 on Ultra. Overview averaged 119 and 94 respectively. Offscreen comparison images are 1440×810.

## Choices made

Keep the same saved park, eye, lens, light and preset for each pair. Reuse uploaded assets but reset the pose and detail history for each new camera. Keep the photos and the offline report outside the repository.

## Tests

Run from the root with the isolated profile, GPU lock and model pack described in [testing flags](../testing-flags.md). Choose new output paths for each build.

```sh
python3 -B tools/standalone/art/review.py views.json
./play --shot-list "$PARK_SHOWCASE" --views views.json --threads 4 --size 1440x810 --frames 2 --output after --mute
python3 -B tools/standalone/art/review.py compare.html --compare before after
```

## Left

Finish the rendering and limb pass and repeat the survey and benchmarks.
