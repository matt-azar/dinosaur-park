# Water at walking distance (codex-21)
Status: open

## Done

- ea04788 claimed the water material and art notes.
- Captured the original pond and showcase. In 1.2 m of water the original surface already masks 68% of the bottom before reflections and foam. Pinpoints of sun stand out even over nearby fish.

## Measured

Codex on dellpc, GTX 1660 Ti. Use the isolated Codex XDG folders from assignments and set `S=~/.cache/dinopark-agents/shots/codex-21`. Run `bash "$S/run" before` and `bash "$S/store" before` on the original revision. The first uses the demo flylook pond. The second uses the five showcase cameras at 10:48 and golden hour on Medium. Each locks the GPU.

Pond frames 0–5 show the 2.8 m basin. For frames 6–11 the capture script raises the floor to 1.2 m below the surface in memory. Frames 12–17 repeat that view in evening light. Each set has two 1.65 m bank views and a strategy view, then the same three with direct sunlight disabled to isolate shade on both presets.

## Choices made

- Budget zero added draws, triangles, texture reads or simulation work. Reuse the scrolling normal map and tune how it catches light. No fal spend.
- Compare the fish with the same water three frames later with fish hidden. The ripples keep moving, so these are approximate contrast measurements.

## Tests

- Original `tools/test/run_all.sh -q -j 4` passed 17/17.

## Left

- Compare the revised shader, run the performance and simulation checks and complete the test suite.
