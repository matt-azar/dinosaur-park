# Dust and splashes at eye level (codex-18)
Status: open

## Done

- 6a48ccc claimed dust and splashes.
- Recorded the baseline. Dust and spray show flat diamonds. Water draws over airborne splash particles at the test shore.

## Measured

Codex on dellpc, GTX 1660 Ti. Capture scene, scripts, pictures and logs in `~/.cache/dinopark-agents/shots/codex-18/` (S). With isolated XDG folders per assignments, run `bash "$S/run" shore` and `bash "$S/check" before`, repeat with after, then `bash "$S/sheets" shore after`. GPU runs use pick_gpu and gpu.lock.

Before, Low and Medium respectively, showcase with 1,000 requested guests and `--framecost=1000` averaged 7.20 and 8.09 ms. Effects took 0.01 and 0.10 ms. Walk with `--rendercount --nohud --rcquick --rcshot=walk` used 111 draws and 587k triangles, 207 and 1345k. The original particle mesh used eight triangles.

## Choices made

- Keep one particle draw and the 500 limit. Target two triangles per particle and less than 0.1 ms extra CPU at the cap. Keep the same emitters, counts, random stream and pause behavior.
- Low ships with Effects off. Check that first, then turn on only Effects for its close-ups. Use stock presets for performance.
- Use the preceding Codex commit's Git identity per commit and the GitHub CLI credential helper per push. No configuration edits.

## Tests

- Before changes, `tools/test/run_all.sh -q -j 4` passed 17/17.

## Left

- Check the new shapes through their lifetimes, measure and test.
