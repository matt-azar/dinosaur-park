# Carnivores favor hatchlings of every herbivore

Status: open

item-258. Matt (2026-12-23): "Are carnivores currently more likely to go after young herbivores and hatchlings like they should be? Are young and hatchlings of big and armored herbivores being hunted by all carnivores like they should be?"

## Done

- **A hatchling's health fits its body** (`dino_damage.vigor`). It is 16% of a grown one's, by the cross-section of its body. It was 40%, by its length, with 6% of the weight. That made a baby Triceratops or Stegosaurus too strong for a lone Deinonychus until it was starving, and a baby Brachiosaurus too strong even then. `hunting_select.hp` uses the same figure, so a young carnivore is weaker too.
- **The youngest prey comes first** (`hunting_select.tender`). A hatchling counts as 0.35 of its real distance, rising to 0.6 at 70% grown. It was a flat 0.6 up to 70%, in reserves only. It now also holds among the dinosaurs of a park exhibit, at any hunger, for kids and piglets, for prey found by scent and for a lurking Deinosuchus.
- Only herbivores, goats and pigs get this. A young carnivore had the flat 0.6 in reserves and now has none.
- Unchanged: in a park, livestock still comes before any dinosaur, and a carnivore with a stocked feeder leaves dinosaurs alone until 85% hunger.
- A half-grown carnivore is weaker too. One blow from a pig drives off a Deinonychus up to about 67% grown, where it was 40%.
- Unchanged: a hunter still weighs the horned or armored adults within 24 m of a young one (`hunting_select.guards`). Small hunters mostly need a stray, a pack or a badly hurt guard.

## Measured

24 reserves of 256 cells for 90,000 ticks (12.5 days), one run each, the same islands before (c5538835) and after.

Young killed (hatchlings and up to 70% grown), before to after:

| Hunter | Ankylosaurus | Triceratops | Stegosaurus | Brachiosaurus |
| --- | --- | --- | --- | --- |
| Tyrannosaurus | 1 to 4 | 13 to 11 | 2 to 5 | 2 to 2 |
| Spinosaurus | 1 to 1 | 7 to 20 | 4 to 14 | 1 to 1 |
| Allosaurus | 3 to 4 | 12 to 13 | 6 to 1 | 0 to 1 |
| Deinosuchus | 1 to 2 | 6 to 7 | 1 to 1 | 0 to 0 |
| Deinonychus | 0 to 0 | 3 to 6 | 0 to 2 | 0 to 0 |
| Quetzalcoatlus | 0 to 2 | 4 to 4 | 0 to 0 | 0 to 0 |
| Together | 6 to 13 | 45 to 61 | 13 to 23 | 3 to 4 |

Single cells are small counts and move by chance. Per head, hatchlings of all herbivores died 5.4 times as often as grown animals before and 6.7 times after. The mean number of each species alive hardly moved.

## Choices made

Not confirmed by Matt: 16% health for a hatchling, 0.35 and 0.6 for the preference, and that it holds in park exhibits.

## Tests

```sh
tests/unit.py "young prey"
tests/changed.py
```

The full suite passed. A reserve gave the same bytes on one thread and on three with a restart halfway. Not filmed, and not run on `dellpc`.

## Left

Matt's look at the figures above.
