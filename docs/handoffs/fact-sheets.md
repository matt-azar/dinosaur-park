# Dinosaur fact sheets and loading tips (item-277)

Status: open

## Done

- `fa658d1b`: the tips no longer depend on their order. Matt's edit of the list (`2af3bc4d`) had stopped the build.
- A fact sheet for all 12 species, taking turns with the tips. Four new tips and two corrected facts. Guide: [fact sheets](../fact-sheets.md).
- The same sheets behind a Facts button in the Dinosaurs window (Matt's yes, 2026-12-24).

## Choices made

Not confirmed by Matt: the sheets stay 14 s each on the loading screen, sit behind a Facts button in the Dinosaurs window's title bar, show every species whether or not it can be hatched yet, and give real sizes where the game's differ.

## Tests

`tests/unit.py "loading tips" "fact sheet" "text fits"`, `tests/changed.py`, `tests/run_all.sh -q`. Seen in the Godot frontend under software rendering at 1600 by 900, Low.

## Left

Matt's look.
