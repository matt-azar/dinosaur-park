# Room entry performance (codex-17)
Status: open

## Done

- 8964459 claimed room entry and staged loading.
- f5d9f27 measured the separate costs.
- Staged model reads now include cabin and park furniture. ParkArt retains the meshes after the workers join.

## Measured

Codex on dellpc, GTX 1660 Ti. Local harness and logs in `~/.cache/dinopark-agents/shots/codex-17/`. After the loading screen has faded, `rooms.tscn` visits 25 layouts including themes twice in one process. The first lap starts cold in the game’s resource cache. Layouts share furniture, and the second lap has it all. Each ROOM line records lap, layout, microseconds in Player.enter, time from return to frame_pre_draw, pre_draw to post_draw, entry through post_draw, following frame, settled calls, triangles and window size. The draw interval measures submission on the main thread, not GPU completion.

In a separate run (`PRIME=1 bash "$D/run" prime`, D is the cache above), loading the 19 resources in isolation took 288/292 ms total Low/Medium plus 1.9/2.0 ms to register them in ParkArt. With those loads out of the way the resort still took 40 ms to construct on both presets. Medium shop took 25 ms, restaurants 18–19 ms, museum 15 ms, cleaning hut 14 ms and hall 13 ms. Median first draw interval was 0.62/0.65 ms. The hall and first food stand cost about 4–5 ms to draw on first sight.

## Choices made

- Target entry through first draw below 16.7 ms in the paused test, no change to settled drawing, and less than 300 ms extra staged loading on the reference machine. Keep all art. No fal spend.
- Used the previous Codex commit’s identity per commit and the signed-in GitHub CLI credential helper per push because plain Git lacked both. No configuration changes.

## Tests

- Before changes, `tools/test/run_all.sh -q -j 4` passed 17/17.
- Furniture stage imported cleanly and passed the quick tier 17/17 and `tools/test/run_all.sh -j 4 -k "interiortest|officetest|loadtest|loadclose"` 4/4. Recorded the 28 building variants with the staged headless capture scene `layout.tscn`.

## Left

1. Address the cost of constructing the heaviest rooms.
2. Compare pictures, timing and checksums, then complete testing.
