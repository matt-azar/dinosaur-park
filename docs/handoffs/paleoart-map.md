# Living Paleoart compass and minimap (codex-10)
Status: open

## Done
- `712f3dd` claimed the compass and minimap.
- Recorded the baseline with eight headings, four UI sizes, both map sizes and five overlays.

## Measured
- Budget on every preset, before editing scripts. Keep the existing texture and row limits. Allow 0.1 ms extra per frame for the map, up to four extra canvas draws and 300 triangles for the dial and camera together. No new world geometry or tick work.
- Local files on dellpc in `~/.cache/dinopark-agents/shots/codex-10/`. The `run` script uses isolated user folders, headless timing and offscreen software OpenGL at 1440×900 for pictures and draw counts.

## Choices made
- Codex, 2026-12-14, pending Matt's review. Keep the legend hues, use the world swatches for the terrain and give the compass its own paper face so the pressed button stays legible. No fal spend.

## Tests
- Ran `tools/setup.sh` after pulling the native changes.
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. The initial offscreen probe captured an empty crowd. A direct reference to ParkSim in the external script compiled before the autoloads and crashed Godot. Loading it after startup and waiting for guests gave 33 crowd blocks and four sample need marks.

## Left
- Compare the drawing changes and run the required suites.
