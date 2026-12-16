# Zig building and construction system

Status: open

## Done

Codex@cloud-6d6f claimed item-70 in `211593e8`. `3e0e5b67` added a stable ID table for buildings, linked lots and hatchery timers. Shared the animal kernel's growth and plan checks with the hatchery. `c82f06e0` integrated placement and rendering. The site agent added rotated footprints, entrances, transport checks and garden paths. The construction_art agent measured landmark shapes and introduced construction frames and venue details for native parks. `d416b622` connected the hatchling data. The hatch agent mapped all 12 species to movement, body shape and growth data and checks habitat and occupancy before release. Added BLD1 storage and consistency checks across foundations, gates, scenery and managed lots. The feeder agent supplied release gates, diet-specific demand, native feeding approaches and timer remapping.

## Measured

The default catalog has 43 visible and 13 hidden types. The standard incubation lasts 450 simulation ticks. Completed and unfinished shapes for all 56 catalog entries fit the SCN1 geometry checks.

## Choices made

Generated parks own the building definitions and records. An imported scene carries silhouettes without original building IDs. Only the generated parks can build. IDs increase and survive demolition. Assembly lasts one to ten simulated seconds according to footprint.

## Tests

The building record root passed 27/27, including malformed, truncated, expired and overlapping-ID cases. The dinosaur root passed 18/18. Focused site and visual tests passed 55/55 and 33/33. The hatch root passed 99/99. A two-species run matched after reloading at tick 120 and advancing another 480 ticks. All 197 headless tests passed after connecting the lot validation and feeder layers. The feeder agent also passed 130 focused tests.

## Left

Connect placement, hatching, access, feeds, services, player controls and the opening example.
