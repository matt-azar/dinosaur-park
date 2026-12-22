# Animal controls page and held key hints (item-227)

Status: done

Matt (2026-12-22): "Make sure the controls page of the menu shows the controls for playing as an animal" and "Add a key that when held, shows the key hints that are shown when you first take over an animal".

## Done

- **Animal page** (`src/ui/management/controls_table.zig`, `bindings.Section.animal`). Actions first, then movement, Deinosuchus, Quetzalcoatlus, egg and game keys. A row can now carry its own words (`Row.key.what`), since a key such as F means something else as an animal. The Missions page points to it.
- **Hints key** (`.hints`, K). Free in every role on foot, driving, flying or as an animal. In the park view K stays the tour track. `key_hints.State.hold` slides the card in while the key is held. The card's last row names the key.
- **Cards**: a Quetzalcoatlus has its own role with take off and descend. A Deinosuchus lists Drink. The walking card lists use, drive and leave too. A mission on foot has a card that only the key shows.
- A test checks that every key on an animal card is on the Animal page.

## Choices made (not confirmed by Matt)

- K, and the key works in every role that has a card.
- No card inside buildings or on viewing decks, as before.

## Measured

Godot frontend, software OpenGL, Low, Showcase: page, card after takeover, card gone after 8 s, back while K is held, gone after release. Pictures: project files `agent-shots/2026-12-22-animal-controls/`.

## Tests

- `tests/run_all.sh`: unit tests 1,396 of 1,397, input diff 0 unexplained. The one failure was the interface diff, which saw the new Animal button. After accepting it (`tests/fixtures/uidiff/accepted.tsv`) `zig build test-uidiff` gives diff=0. The remaining scenario scripts of `tests/engine.sh` all pass.

## Left

- Not played on a GPU. Only the ordinary dinosaur card was pictured.
