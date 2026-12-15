# Dinosaur Park boot screen

Status: done

Codex@dellpc · item-35 · 2026-12-15

## Done

- 3ed975d and c013fc2 claimed the splash and web loader.
- 031a49a replaced the engine logo with [the plate](../../assets/boot.png), matched the clear color to the menu, and showed the same plate before the web engine script loads.
- 0c2c6d0 recorded the export checks and screenshots.

## Measured

- Codex@dellpc on dellpc, Godot 4.7 stable. One 1600×1100 PNG (1,668,667 bytes). Switching from Keep File to Skip File for ordinary imports removed a second raw copy from the pack. Verified one byte-identical PNG in each Linux, Windows, macOS and Web pack, plus the same image as Web’s index.png.
- Web zip 148,063,963 bytes, 11 files, 216,010,465 bytes extracted, largest 165,308,608 bytes (index.pck). No extra scene, delay or gameplay drawing.
- Shots in `~/.cache/dinopark-agents/shots/item-35/` on dellpc. `transition.jpg` shows the old logo, the Linux export and menu, then a direct park launch through the staged loader. `web.jpg` shows Chromium at 1366×768, 1920×810, 720×960 and 800×600. The bar clears the lettering. `canvas-5.png` shows the browser title.

## Choices made

- Use the park mascot with a calf, the tower and a distant herd. One fal google/nano-banana-3 painting (01a27c09-68ea-7c71-bc7a-cab42c526c8f, estimated $0.05). Original painting.png and Godot layout script bake.gd are with the shots. Use the title’s fallback font, spacing scaled with size, in one centered line like the staged loader.
- Filtered Keep for the whole plate. Leave the browser’s native progress indicator in place, tinted gold.

## Tests
- Full suite on 0c2c6d0 passed 127/127 in 9 min 24 s with `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4`. Repeated `godot --headless --path . --import` after pulling the later Dave changes. No script errors.

- Clean headless import, 18/18 quick before and after, 2/2 with `tools/test/run_all.sh -j 2 -k '^(titletest|titleweb) '`. Used NO_BUILD=1 for the second quick and focused runs while the export scripts built native libraries.
- `tools/desktop/build.sh` and `tools/web/build.sh` passed with the official 4.7 templates in the agent data cache. Ran DinosaurPark.sh on the GTX 1660 Ti to the title and with `-- --demo --cells=128` through loading. Served export/web locally in Chromium with software WebGL, delaying the pack to check the loader. No uploads.

## Left

- Hyprland can stretch the initial 1600×900 surface into a 621×670 tile until the first scene processes the resize (both X11 and Wayland, menu.jpg). Launching with `--resolution 621x670` in that tile preserves the proportions (transition.jpg). Left window sizing to the player. Windows and macOS checked as packs only.
