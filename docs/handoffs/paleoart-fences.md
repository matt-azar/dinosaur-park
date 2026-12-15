# Exhibit fences and sliding gates (codex-22)
Status: open

## Done

- eb19f86 claimed the fence kits, gates, textures and art notes.
- Recorded the original bank views and inspected both kits. The ordinary gate has a field of torn triangles between the braces. The high gate has interrupted bars. Both have bright yellow paint over the sliding leaves and a darker orange lintel.

## Measured

Codex on dellpc, GTX 1660 Ti. Use the isolated Codex XDG folders from assignments and set `S=~/.cache/dinopark-agents/shots/codex-22`. Run `bash "$S/run" before`, then repeat with `beforepath` for the dry version. The capture scene places twelve sections across the flylook pond in memory. Frames 0–5 show ordinary fence, 6–11 high security. Each set shows two sides, closed gates, strategy view, 75% damage and 53% open gates. The water crossing is a visual stress test. Players place hand gates on land.

Original post and panel triangle sums from the eight MultiMeshes were 2,860 ordinary and 2,432 high up close, 288 and 268 distant.

## Choices made

- Target no new draws, no increase in triangles and no new per-frame work. Keep the four parts at two levels, merged distant chunks and one batch per sliding leaf kind. No fal spend.
- Keep the design of the original models and rebuild the broken spans with straight members. Leave selection, inspection, gate calls, movement, health and collision alone.

## Tests

- Original `tools/test/run_all.sh -q -j 4` passed 17/17.

## Left

- Implement the fitted parts, compare the same shots, check costs and run the fence and full suites.
