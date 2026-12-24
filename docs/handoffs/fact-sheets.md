# Dinosaur fact sheets and loading tips (item-277)

Status: open

## Done

- `fa658d1b`: the tips no longer depend on their order. Matt's edit of the list (`2af3bc4d`) had stopped the build.
- A fact sheet for all 12 species, taking turns with the tips. Four new tips and two corrected facts. Guide: [fact sheets](../fact-sheets.md).

## Choices made

Not confirmed by Matt: the sheets appear only on the loading screen, 14 s each, and give real sizes where the game's differ.

## Tests

`tests/unit.py "loading tips" "fact sheet"`, `tests/changed.py`, `tests/run_all.sh -q`. Seen in the Godot frontend under software rendering at 1600 by 900, Low.

## Left

Matt's look.
