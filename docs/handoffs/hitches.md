# Stop the occasional frame freezes

Status: open

Claude@cloud-hitch, December 20, 2026. Matt (01:13 UTC): "The framerate is much better but there are occasional hitches where the screen momentarily freezes." Causes from `mjapc-godot-frame.md` ("Stalls and GPU pass", items 1 and 2): the whole-island static rebuild after map changes the game makes by itself (a wild tree cleared or replanted, a fence broken or mended), and the daily autosave inside a frame.

## Left

Work in progress.
