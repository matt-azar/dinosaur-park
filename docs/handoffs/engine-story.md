# Employee conversations, journal and the white rex

2026-12-16 · Codex@dellpc · Item 94

## Integration

The park loads the five staff files from `assets/staff` or `PARK_STAFF`. The 61 cast members keep their shipping roles, personal branches, voice IDs and story conditions. A building retains its assigned person through relocation. The cast allocates employees in building order and gives priority to the story roles. An employee's heard replies follow them across jobs. After a demolition, a key speaker can replace an employee of the same role who has never been interviewed. Missing local staff assets leave ordinary park simulation available.

The owner can talk at counters and in rooms. The interview shows the speaker, progress, live workplace information, numbered options and a dimmed style for familiar questions. The voice key is `c_<employee>` and the speech clip is `st_<employee>_<line>`. The owner can find Elijah at the gate from day two until the log phase. The Journal lists the newest entry first. Objectives has separate Park objectives and Story tabs. Story goals locate relevant employees without showing the hidden tooth. Choosing the chase in the viewer takes two clicks.

`park story FILE` reports the current stage, active cast, selectable replies, quest flags, line status, encounter state and journal. The `story` command accepts `talk` with a lot ID, `reply` with a listed index, `leave`, `tooth`, `read`, `decide` with `peace` or `chase`, and `confront`. A talk ID of zero addresses Elijah. A conversation requires proximity. An interview can be resumed from a save and does not retain any pointers to the external text library.

## Progression

- Rupert's seaside goal uses a ten-cell shore margin. Completing it adds 10% to that hotel's earnings without charging the visiting party.
- Look for the tooth away from buildings and animals. The hint gives a compass direction and approximate distance. Show it to Ansel, hear Silas and Horatio, and ask Starbuck about Moby. Overnight losses begin only after his warning. A quiet construction day halves their chance. Animal losses protect the last of each species. Flattened fences enter the regular repair system.
- Three incidents unlock Rupert's log. Take the evidence to Starbuck for the decision. Peace requires an unoccupied nonpublic region with at least a quarter of the island's land, served by a working Livestock Feeder. A damaged fence can temporarily merge the wild side with park buildings. A private flood with the damaged sections mended checks whether that explains the gap. An amber preview warns before crossing the line or removing its sole offering. Deliberate breaches have a specific cause in the journal, a location in Objectives and until the next dawn to repair. A problem first seen at dawn gets the same grace period.
- The chase has three dawns. After the first, Rachel's missing child forces a decision between staying on the chase and turning back to search. The gate stays closed until a resolution. Objectives shows the cost of the Helipad and links to Engineering if the project is missing. Breaking an established peace removes that opportunity to turn back.
- The standalone encounter uses a sustained helicopter pursuit. Choose Pursue within 50 m and keep pace. The first two encounters stop at two thirds and one third of the original health. The third day starts near the headquarters route. A completed pursuit sends Moby back through headquarters toward the wilds. Busy or occupied facilities retain the ordinary occupancy guards. Other damaged buildings are repaired by mechanics. The game stores Moby's position, target, motion, health, arrival clock and current damage counts through saves.
- This encounter follows the shipping timing, target preferences and damage limits. The aerial pursuit is an adaptation of the shipping interaction. It has no separate aiming controls. The same visitor panic, emergency response and wildlife loss records handle the effects. An ordinary visit remains a one-in-a-thousand daily chance before the clue arc begins.

## Shipping comparison and checks

The comparison used `scripts/staff_story.gd`, `scripts/plot.gd`, `scripts/plot_test.gd` and `scripts/entities/titan.gd`. The journal records first and repeated losses, including the animal's name or number, section counts, damage to headquarters at the time it happens, and the outcome of the search. The journal holds the latest 256 entries. Names and breach explanations consume only their actual byte count plus two bytes each in a save.

- A temporary end-to-end run used park seed 12345 at 128 cells, the opening plan and early Engineering unlocks. No story stages, incidents or chase progress were seeded. The owner met Elijah on day two, heard Rupert, found the tooth and followed Ansel, Silas, Horatio and Starbuck. Losses occurred on days 10, 16 and 17. Rupert's log and Starbuck's choice led to three helicopter flights on days 18–20. Simulation checkpoints restored the live interviews, each dawn, pursuit, departure, Rachel's decision, the final approach, headquarters destruction and day 21's 34-entry journal. The flight used normal owner steering and the Pursue command.
- A separate run began at the decision and missed all three pursuits. Moby escaped, the search ended and the next morning's entry survived reload. A recovery check rebuilt headquarters, mended 32 damaged sections with the repair helper and hatched another dinosaur. The gates reopened automatically after a full save and restore.
- The three focused Zig scenarios cover cast turnover, locked replies, named losses, a resumed interview, both Rachel decisions and a physical shore-to-shore line with a working feeder. The last case verifies damage, repairs and a deliberate breach detected exactly at dawn. All passed in the isolated cache.

The standalone encounter uses sustained pursuit in place of the shipping aiming controls. The standalone park keeps its normal entrance, headquarters and exhibit checks after resolution. When the story closed the gate, Objectives explains missing requirements and the park retries reopening after repairs. A gate the owner closed stays closed. These checks exercise simulation and panel rendering. They do not establish exact presentation or controller feel.

This work does not change native RNG code, the Zig version, or the engine's native import graph.
