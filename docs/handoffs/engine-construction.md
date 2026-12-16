# Zig building and construction system

Status: open

## Done

Codex@cloud-6d6f claimed item-70 in `211593e8`. `3e0e5b67` added a stable ID table for buildings, linked lots and hatchery timers. Shared the animal kernel's growth and plan checks with the hatchery. `c82f06e0` integrated placement and rendering. The site agent added rotated footprints, entrances, transport checks and garden paths. The construction_art agent measured landmark shapes and introduced construction frames and venue details for native parks. `d416b622` connected the hatchling data. The hatch agent mapped all 12 species to movement, body shape and growth data and checks habitat and occupancy before release. `e80cfdd9` added BLD1 storage and consistency checks across foundations, gates, scenery and managed lots. The feeder agent supplied release gates, diet-specific demand, native feeding approaches and timer remapping. `bc01dddd` connected building, relocation, demolition, open and hatch commands and the building inspector. Added an example park and construction regression script. `ebe977de` added interactive control. The build_ui agent connected construction, hatching, moving, closing and demolition controls to the SDL3 viewer and extended the road and tour track brushes. Documented the example, control scheme, model assumptions and saved lot invariants.

## Measured

The default catalog has 43 visible and 13 hidden types. The standard incubation lasts 450 simulation ticks. Completed and unfinished shapes for all 56 catalog entries fit the SCN1 geometry checks. The example opens at tick 615, connects six guest facilities and two viewing platforms, and has two dinosaurs at tick 1000.

## Choices made

Generated parks own the building definitions and records. An imported scene carries silhouettes without original building IDs. Only the generated parks can build. IDs increase and survive demolition. Assembly lasts one to ten simulated seconds according to footprint.

## Tests

The building record root passed 27/27, including malformed, truncated, expired and overlapping-ID cases. The dinosaur root passed 18/18. Focused site and visual tests passed 55/55 and 33/33. The hatch root passed 99/99. A two-species run matched after reloading at tick 120 and advancing another 480 ticks. All 197 headless tests passed after connecting the lot validation and feeder layers. The feeder agent also passed 130 focused tests. The combined suite passed 205/205. The optimized CLI passed construction.sh with byte-identical state and events across restart at tick 55 and varying thread counts. The viewer agent passed all 194 CPU tests. Offscreen Mesa readback found 2,384 changed pixels on rotation and 55,436 on completion. Viewer and CLI built the same headquarters and wrote identical saves. Rechecked editing, commands and generation with software rendering. Both older demo and showcase parks passed check.sh with the viewer and 12,500-tick continuation checks.

## Left

The park has full genomes and the ordinary common land controller for all species. Research unlocks, sustained flight, fishing and breeding remain separate. Pricing, guests and staff follow in the next items.
