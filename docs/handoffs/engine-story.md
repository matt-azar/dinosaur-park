# Employee conversations, journal and the white rex

2026-12-16 · Codex@dellpc · Item 94

## Integration

The park loads the five staff files from `assets/staff` or `PARK_STAFF`. The 61 cast members keep their shipping roles, personal branches, voice IDs and story conditions. A building retains its assigned person through relocation. The cast allocates employees in building order and gives priority to the story roles. An employee's heard replies follow them across jobs. Missing local staff assets leave ordinary park simulation available.

The owner can talk at counters and in rooms. The interview shows the speaker, progress, live workplace information, numbered options and a dimmed style for familiar questions. The voice key is `c_<employee>` and the speech clip is `st_<employee>_<line>`. The owner can find Elijah at the gate from day two until the log phase. The Journal lists the newest entry first. Objectives has separate Park objectives and Story tabs. Story goals locate relevant employees without showing the hidden tooth. Choosing the chase in the viewer takes two clicks.

`park story FILE` reports the current stage, active cast, selectable replies, quest flags, line status, encounter state and journal. The `story` command accepts `talk` with a lot ID, `reply` with a listed index, `leave`, `tooth`, `read`, `decide` with `peace` or `chase`, and `confront`. A talk ID of zero addresses Elijah. A conversation requires proximity. An interview can be resumed from a save and does not retain any pointers to the external text library.

## Progression

- Rupert's seaside goal uses a ten-cell shore margin. Completing it adds 10% to that hotel's earnings without charging the visiting party.
- Look for the tooth away from buildings and animals. The hint gives a compass direction and approximate distance. Show it to Ansel, hear Silas and Horatio, and ask Starbuck about Moby. Overnight losses begin only after his warning. A quiet construction day halves their chance. Animal losses protect the last of each species. Flattened fences enter the regular repair system.
- Three incidents unlock Rupert's log. Take the evidence to Starbuck for the decision. Peace requires an unoccupied nonpublic region with at least a quarter of the island's land, served by a working Livestock Feeder. A damaged fence can temporarily merge the wild side with park buildings. A private flood with the damaged sections mended checks whether that explains the gap. Deliberate breaches allow repair until dawn.
- The chase has three dawns. After the first, Rachel's missing child forces a decision between staying on the chase and turning back to search. The gate stays closed until a resolution. Breaking an established peace removes that opportunity to turn back.
- The standalone encounter uses a sustained helicopter pursuit. Choose Pursue within 50 m and keep pace. The first two encounters stop at two thirds and one third of the original health. The third day starts near the headquarters route. A completed pursuit sends Moby back through headquarters toward the wilds. Busy or occupied facilities retain the ordinary occupancy guards. Other damaged buildings are repaired by mechanics. The game stores Moby's position, target, motion, health, arrival clock and current damage counts through saves.
- This encounter follows the shipping timing, target preferences and damage limits. The aerial pursuit is an adaptation of the shipping interaction. It has no separate aiming controls. The same visitor panic, emergency response and wildlife loss records handle the effects. An ordinary visit remains a one-in-a-thousand daily chance before the clue arc begins.

## Checks

Three focused Zig scenarios run against a generated 128-cell park. The first exercises the real employee JSON, locked topics, tooth pickup, multiple employee visits, save and restore of a live interview, and Starbuck's decision. The second follows all three dawns, both Rachel options, and saves during the pursuit. The third builds a physical shore-to-shore line, a headquarters and a livestock feeder. It breaks and repairs an edge, verifies the exemption for damage, then removes the feeder and verifies the forced chase on the following morning. These checks passed in the isolated Zig cache. The Objectives layout was checked against the shipping 1280 × 720 view.

This work does not change native RNG code, the Zig version, or the engine's native import graph.
