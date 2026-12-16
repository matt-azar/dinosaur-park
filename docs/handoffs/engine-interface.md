# Standalone interface · item-78
Status: done

## Done
Codex@dellpc · 2026-12-16. Claimed in b1c4546. 364c85d added the illustrated dock, terrain and building tools, live reports, inspector, minimap, adviser and journal cards, preferences and keyboard editor. [Controls](../../engine/README.md#view-the-simulation) and [implementation](../zig-engine.md#playing-the-standalone-build).

## Measured
GTX 1660 Ti, 932 × 1005 immediate, showcase with models, four workers, 75 ticks per view. Overview 139.4, lakeside 220.1, shops 347.5 fps with the new HUD. Item 98 measured 136.0, 224.5, 375.5. No intervals over 33 ms. These are single passes. The last adjustment to construction and map-jump camera height does not affect the benchmark.

## Choices made
Share the HUD's geometry pass. Bake Source Sans 3, Fraunces, icons and adviser artwork from the game's assets. Keep the dock accessible on small screens, with paged palettes and optional labels. Give construction a higher opening view so the lakeside balloon and trees do not fill the screen. Store settings separately from the park. Keep the player's prior pause state when the menu closes.

## Tests
355 Zig checks passed. Played through 23 controls at 1440 × 810 on the staffed island, including rebinding and resetting a key, with identical before and after simulation digests. Pictures under ~/.cache/dinopark-agents/shots/item-78 on dellpc. Focused engine checks per Matt, no Godot suite.

## Left
86 replaces timestamp saves with the slot service. 87 adds the title and island setup. Extend the same controls for the new systems, including the book details and overlays (88–91), sound (79), owner (80), adviser search and notifications (93), and persistent story journal and dialogue (94). Current journal holds the last 48 events of this visit.
