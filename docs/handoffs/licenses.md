# item-48 · Credits and build notices
Status: open

Codex@dellpc · 2026-12-15

## Done

- 9946234 claimed item-48. 591721a added the packaging fixture to the claim.
- 0a07bae added Credits to the title and a selectable Licenses reader. The assets subagent audited the game data and tools and wrote the attribution file and README section. I integrated them with the running engine's notices and added title and menu checks.
- 536b4f6 generates LICENSES.txt with the exporting Godot and packages it beside the program, the signed app or index.html. The Linux launcher fixture checks for the file.

## Measured

Godot 4.7 reports 102 components with 106 parts and 19 license texts. Together with Godot's own MIT notice and ten project sections, the picker has 31 entries. The tab reads nothing until opened. The title has one more button. Compare the before, after and Credits shots in `~/.cache/dinopark-agents/shots/item-48/sheet.jpg` on dellpc.

## Choices made

- Open Licenses directly on the title's Credits tab. Show one section at a time and allow copying plain text. Keep Credits out of the pause menu.
- Keep the same credits in all builds and identify the voices as desktop audio. Reuse Godot's Apache-2.0, CC0-1.0 and CC-BY-4.0 texts. Keep the fonts' own complete OFL alongside their notices because the engine's version ends early. Other Creative Commons texts come from the local SPDX collection. Zig and math notices come from the pinned Zig distribution.
- Distinguish the [wordfreq data and package licenses](https://github.com/rspeer/wordfreq/blob/master/NOTICE.md). Credit the filtered word list separately from Mixedbread's embeddings. Include Quaternius, the seven source illustrations, Census figures and Kokoro training credits. List development tools in README.

## Tests

- Clean `godot --headless --path . --import`. All four passed with `tools/test/run_all.sh -j 3 -k '^(menutest|titletest|titleweb|playgputest) '`.
- Baseline and changed quick tiers both passed 18/18 with `tools/test/run_all.sh -q -j 3`.
- Captured the title with and without `--titlepanel=credits` on the GTX 1660 Ti.

## Left

Finish the local export comparison and full suite. No publishing.
