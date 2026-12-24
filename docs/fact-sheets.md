# Fact sheets and loading tips

The loading screen shows a fact sheet and a tip in turn, 14 s and 7 s, and every other load opens with a sheet (Matt, 2026-12-24: "Better loading screen tips/facts ... Add a fact sheet for each dinosaur which shows its scientific name, time period, size, a physical description, and an interesting fact about it.").

- The **Facts** button in the title bar of the Dinosaurs window opens the same sheets, with all species to pick from, in parks, reserves and on the office computer (Matt, 2026-12-24: "yes" to "Would you like the dinosaur fact sheets in the Dinosaurs window too?"). `facts` in [hatchery.zig](../src/ui/management/hatchery.zig).
- Sheets: [fact_sheets.zig](../src/ui/management/fact_sheets.zig). A new species needs one, and a test says so. One `draw` serves both places, with a `Style` each. Lengths follow the player's height unit.
- Tips: [loading_tips.zig](../src/ui/management/loading_tips.zig). Tips can be added, removed and reordered freely. One that names a key gets a `controls` kind. The number of tips must not be a multiple of 7, and the compiler says so.

## Sources

The figures describe the real animal: the species named on the sheet, at the largest estimate its source treats as reliable. Read 2026-12-24.

| Animal | Sources |
|---|---|
| Edmontosaurus | [Wikipedia text on Wikiwand](https://wikiwand.com/en/articles/Edmontosaurus), [University of Chicago on the 2025 mummies](https://news.uchicago.edu/story/uchicago-paleontologists-unveil-duck-billed-dinosaur-mummies) |
| Deinonychus | [Natural History Museum](https://nhm.ac.uk/discover/dino-directory/deinonychus.html), [Wikipedia](https://en.wikipedia.org/wiki/Deinonychus) |
| Thescelosaurus | [Wikipedia](https://en.wikipedia.org/wiki/Thescelosaurus), [University of Bristol](https://www.bristol.ac.uk/news/2023/november/neglected-dinosaur-had-super-senses.html) |
| Deinosuchus | [Wikipedia](https://en.wikipedia.org/wiki/Deinosuchus), [Smithsonian on the 2025 study](https://www.smithsonianmag.com/smart-news/the-ancient-terror-crocodiles-of-north-america-werent-alligators-after-all-dna-and-fossils-suggest-180986491/) |
| Stegosaurus | [Wikipedia](https://en.wikipedia.org/wiki/Stegosaurus), [Science Focus](https://www.sciencefocus.com/nature/stegosaurus) |
| Allosaurus | [Wikipedia](https://en.wikipedia.org/wiki/Allosaurus), [Live Science](https://www.livescience.com/24815-allosaurus.html) |
| Ankylosaurus | [Wikipedia](https://en.wikipedia.org/wiki/Ankylosaurus) |
| Triceratops | [Wikipedia](https://en.wikipedia.org/wiki/Triceratops), [Live Science](https://livescience.com/24011-triceratops-facts.html) |
| Quetzalcoatlus | [Wikipedia](https://en.wikipedia.org/wiki/Quetzalcoatlus), [University of Texas](https://www.jsg.utexas.edu/news/2021/12/worlds-largest-pterosaur-leaped-aloft-to-fly/) |
| Brachiosaurus | [Wikipedia](https://en.wikipedia.org/wiki/Brachiosaurus) |
| Spinosaurus | [Wikipedia](https://en.wikipedia.org/wiki/Spinosaurus) |
| Tyrannosaurus | [Wikipedia](https://en.wikipedia.org/wiki/Tyrannosaurus) |

## Where the game's animals differ

| Animal | Sheet | Game |
|---|---|---|
| Deinonychus | 3.4 m | 4.4 m |
| Deinosuchus | 10.5 m, 5 t | 12 m, 8.5 t |
| Allosaurus | 9 m, 2.7 t (*A. fragilis*) | 10.5 m, 4.6 t (*A. anax*) |
| Edmontosaurus | 12 m, 6 t | 12 m, 7 t |

The game keeps the top of the published range on purpose ([engine changes](engine-changes.md), dinosaur-sizes). The 12 m Deinosuchus comes from a 2002 estimate that a 2025 study called too high, and its weight at 10.5 m is the top of a 1999 estimate for 8 to 10 m animals.

Two older facts were corrected. The spines of Spinosaurus were about 1.65 m, as tall as a person and not taller. The 2025 study places Deinosuchus outside the alligator family. The species description in `data/source.json` still calls it an alligator relative.
